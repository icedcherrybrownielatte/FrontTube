#import "YTData.h"
#import "Log.h"
#import "Account.h"
#import "SabrStream.h"
#import "SabrServer.h"
#import "BotGuard.h"
#import "TRAdaptiveFormat.h"
#import "YTAuth.h"
#import "Config.h"

// YouTube refuses the 2018 client's version (400 "Precondition check failed"); a current TV client's is accepted.
#define kClientVersion ConfigString(@"tv_client_version")
// The version youtube.com/tv names now (INNERTUBE_CLIENT_VERSION), read with the player script: a signed-in play
// request with an older version is answered "The page needs to be reloaded".
static NSString *gClientVersion;
// The User-Agent of a TV running the YouTube TV client (Cobalt); youtube.com/tv answers it with the TV client page.
#define kTVUserAgent ConfigString(@"tv_user_agent")

@implementation YTVideo
- (NSString *)thumbnailURL
{
	// Plain HTTP: i.ytimg.com serves it, and it spares the A5 a TLS handshake per picture.
	return [NSString stringWithFormat:@"http://i.ytimg.com/vi/%@/mqdefault.jpg", self.videoID];
}
@end

@implementation YTShelf
@end

NSArray *YTHomeShelves(void)
{
	return @[@[@"Trending", @"viral videos this week"], @[@"Music", @"music"], @[@"Gaming", @"gaming"],
		@[@"News", @"news"], @[@"Sports", @"sports highlights"], @[@"Comedy", @"comedy"],
		@[@"Science & Technology", @"technology"]];
}

static id dig(id o, NSArray *keys)
{
	for(NSString *k in keys)
	{
		if(![o isKindOfClass:[NSDictionary class]]) return nil;
		o = o[k];
	}
	return o;
}

static NSString *str(id o) { return [o isKindOfClass:[NSString class]] ? o : @""; }

// A watched share (a number, or a string of one) as 0-100.
static NSInteger percentOf(id o)
{
	if(![o isKindOfClass:[NSNumber class]] && ![o isKindOfClass:[NSString class]]) return 0;
	return MAX(0, MIN(100, [o integerValue]));
}

// The seconds in a length badge ("3:50", "1:02:03"); 0 for none.
static double secondsOf(NSString *length)
{
	double s = 0;
	for(NSString *p in [length componentsSeparatedByString:@":"]) s = s * 60 + [p doubleValue];
	return s;
}

// Where the video starts: the watch endpoint's startTimeSeconds when YouTube gives one (signed in, partly watched),
// else the share watched of its length; from the start when it is nearly all watched (95 % or more), as YouTube does.
static void fillStart(YTVideo *v, id startTime)
{
	double t = [startTime isKindOfClass:[NSNumber class]] || [startTime isKindOfClass:[NSString class]] ? [startTime doubleValue] : 0;
	if(t <= 0 && v.watched > 0 && v.watched < 95) t = secondsOf(v.length) * v.watched / 100.0;
	v.startSeconds = t > 0 ? t : 0;
}

// The token of a continuations array (nextContinuationData, or reloadContinuationData); nil when none.
static NSString *tokenIn(id continuations)
{
	for(id c in [continuations isKindOfClass:[NSArray class]] ? continuations : @[])
		for(NSString *k in @[@"nextContinuationData", @"reloadContinuationData"])
		{
			NSString *t = str(dig(c, @[k, @"continuation"]));
			if(t.length) return t;
		}
	return nil;
}

// The first dictionary held under key, anywhere in o (depth first); nil when none.
static NSDictionary *firstUnder(id o, NSString *key)
{
	if([o isKindOfClass:[NSArray class]])
	{
		for(id v in o) { NSDictionary *d = firstUnder(v, key); if(d) return d; }
		return nil;
	}
	if(![o isKindOfClass:[NSDictionary class]]) return nil;
	if([o[key] isKindOfClass:[NSDictionary class]]) return o[key];
	for(id v in [o allValues]) { NSDictionary *d = firstUnder(v, key); if(d) return d; }
	return nil;
}

// A lockupViewModel of a video (today's item) as a YTVideo; nil for other kinds (shorts, playlists, channels).
static YTVideo *videoFromLockup(NSDictionary *lockup)
{
	NSString *vid = str(lockup[@"contentId"]);
	NSString *type = lockup[@"contentType"];
	if(!vid.length || (type && ![type isEqual:@"LOCKUP_CONTENT_TYPE_VIDEO"] && ![type isEqual:@"LOCKUP_CONTENT_TYPE_MUSIC"])) return nil;
	NSDictionary *meta = dig(lockup, @[@"metadata", @"lockupMetadataViewModel"]);
	NSArray *rows = dig(meta, @[@"metadata", @"contentMetadataViewModel", @"metadataRows"]);
	NSMutableArray *parts = [NSMutableArray array];   // per row, the texts of its parts
	for(NSDictionary *row in [rows isKindOfClass:[NSArray class]] ? rows : @[])
	{
		NSMutableArray *texts = [NSMutableArray array];
		NSArray *ps = dig(row, @[@"metadataParts"]);
		for(NSDictionary *p in [ps isKindOfClass:[NSArray class]] ? ps : @[]) [texts addObject:str(dig(p, @[@"text", @"content"]))];
		[parts addObject:texts];
	}
	YTVideo *v = [YTVideo new];
	v.videoID = vid;
	v.title = str(dig(meta, @[@"title", @"content"]));
	v.channel = parts.count && [parts[0] count] ? parts[0][0] : @"";
	NSArray *second = parts.count > 1 ? parts[1] : @[];
	v.views = @"";
	for(NSString *p in second) if([p rangeOfString:@"view"].location != NSNotFound || [p rangeOfString:@"watching"].location != NSNotFound) { v.views = p; break; }
	v.age = @"";
	for(NSString *p in second) if(![p isEqualToString:v.views]) { v.age = p; break; }
	v.length = @"";
	NSArray *overlays = dig(lockup, @[@"contentImage", @"thumbnailViewModel", @"overlays"]);
	for(NSDictionary *o in [overlays isKindOfClass:[NSArray class]] ? overlays : @[])
	{
		v.watched = MAX(v.watched, percentOf(dig(o, @[@"thumbnailBottomOverlayViewModel", @"progressBar", @"thumbnailOverlayProgressBarViewModel", @"startPercent"])));
		NSArray *badges = dig(o, @[@"thumbnailBottomOverlayViewModel", @"badges"]);
		for(NSDictionary *b in [badges isKindOfClass:[NSArray class]] ? badges : @[])
		{
			NSString *t = str(dig(b, @[@"thumbnailBadgeViewModel", @"text"]));
			if(t.length) v.length = t;
		}
	}
	// Live videos carry "LIVE" where the length goes; the 2018 tile shows no badge for them.
	if([v.length rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location == NSNotFound) v.length = @"";
	fillStart(v, dig(lockup, @[@"rendererContext", @"commandContext", @"onTap", @"innertubeCommand", @"watchEndpoint", @"startTimeSeconds"]));
	return v;
}

static void collectVideos(id o, NSMutableArray *out)
{
	if([o isKindOfClass:[NSArray class]])
		for(id v in o) collectVideos(v, out);
	else if([o isKindOfClass:[NSDictionary class]])
	{
		NSDictionary *lockup = o[@"lockupViewModel"];
		if([lockup isKindOfClass:[NSDictionary class]])
		{
			YTVideo *v = videoFromLockup(lockup);
			if(v) [out addObject:v];
			return;
		}
		for(id v in [o allValues]) collectVideos(v, out);
	}
}

// A tileRenderer (today's signed-in TV pages) as a YTVideo; nil when it opens no video (channels).
static NSString *textOf(id t)
{
	if(![t isKindOfClass:[NSDictionary class]]) return @"";
	if([t[@"simpleText"] isKindOfClass:[NSString class]]) return t[@"simpleText"];
	NSMutableString *s = [NSMutableString string];
	for(NSDictionary *r in [t[@"runs"] isKindOfClass:[NSArray class]] ? t[@"runs"] : @[]) [s appendString:str(r[@"text"])];
	return s;
}

static YTVideo *videoFromTile(NSDictionary *tile)
{
	NSString *vid = str(dig(tile, @[@"onSelectCommand", @"watchEndpoint", @"videoId"]));
	if(!vid.length || [tile[@"contentType"] isEqual:@"TILE_CONTENT_TYPE_CHANNEL"]) return nil;
	NSDictionary *meta = dig(tile, @[@"metadata", @"tileMetadataRenderer"]);
	NSMutableArray *lines = [NSMutableArray array];   // per line, its texts without the "•" separators
	NSArray *ls = dig(meta, @[@"lines"]);
	for(NSDictionary *l in [ls isKindOfClass:[NSArray class]] ? ls : @[])
	{
		NSMutableArray *texts = [NSMutableArray array];
		NSArray *items = dig(l, @[@"lineRenderer", @"items"]);
		for(NSDictionary *i in [items isKindOfClass:[NSArray class]] ? items : @[])
		{
			NSString *t = [textOf(dig(i, @[@"lineItemRenderer", @"text"])) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
			if(t.length && ![t isEqualToString:@"•"]) [texts addObject:t];
		}
		[lines addObject:texts];
	}
	YTVideo *v = [YTVideo new];
	v.videoID = vid;
	v.title = textOf(meta[@"title"]);
	v.channel = lines.count && [lines[0] count] ? lines[0][0] : @"";
	NSArray *second = lines.count > 1 ? lines[1] : @[];
	v.views = @"";
	for(NSString *p in second) if([p rangeOfString:@"view"].location != NSNotFound || [p rangeOfString:@"watching"].location != NSNotFound) { v.views = p; break; }
	v.age = @"";
	for(NSString *p in second) if(![p isEqualToString:v.views]) { v.age = p; break; }
	v.length = @"";
	NSArray *overlays = dig(tile, @[@"header", @"tileHeaderRenderer", @"thumbnailOverlays"]);
	for(NSDictionary *o in [overlays isKindOfClass:[NSArray class]] ? overlays : @[])
	{
		NSString *t = textOf(dig(o, @[@"thumbnailOverlayTimeStatusRenderer", @"text"]));
		if(t.length) v.length = t;
		// The same field the 2018 client reads (thumbnailOverlays.0.thumbnailOverlayResumePlaybackRenderer).
		v.watched = MAX(v.watched, percentOf(dig(o, @[@"thumbnailOverlayResumePlaybackRenderer", @"percentDurationWatched"])));
	}
	// "Mix", "LIVE" and the like where the length goes: the 2018 tile shows no badge for them.
	if([v.length rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location == NSNotFound) v.length = @"";
	fillStart(v, dig(tile, @[@"onSelectCommand", @"watchEndpoint", @"startTimeSeconds"]));
	return v;
}

// Every video tile under o; Shorts (TILE_CONTENT_TYPE_SHORTS) too unless noShorts.
static void collectTiles(id o, NSMutableArray *out, BOOL noShorts)
{
	if([o isKindOfClass:[NSArray class]])
		for(id v in o) collectTiles(v, out, noShorts);
	else if([o isKindOfClass:[NSDictionary class]])
	{
		if([o[@"tileRenderer"] isKindOfClass:[NSDictionary class]])
		{
			if(noShorts && [o[@"tileRenderer"][@"contentType"] isEqual:@"TILE_CONTENT_TYPE_SHORTS"]) return;
			YTVideo *v = videoFromTile(o[@"tileRenderer"]);
			if(v) [out addObject:v];
			return;
		}
		for(id v in [o allValues]) collectTiles(v, out, noShorts);
	}
}

// Every shelfRenderer in a browse answer, with its videos; titled as today's header gives it.
static void collectShelves(id o, NSMutableArray *out)
{
	if([o isKindOfClass:[NSArray class]])
		for(id v in o) collectShelves(v, out);
	else if([o isKindOfClass:[NSDictionary class]])
	{
		NSDictionary *shelf = o[@"shelfRenderer"];
		if([shelf isKindOfClass:[NSDictionary class]])
		{
			NSMutableArray *videos = [NSMutableArray array];
			collectTiles(shelf[@"content"], videos, NO);
			collectVideos(shelf[@"content"], videos);
			if(!videos.count) return;
			NSDictionary *h = dig(shelf, @[@"headerRenderer", @"shelfHeaderRenderer"]);
			NSString *title = textOf(dig(h, @[@"avatarLockup", @"avatarLockupRenderer", @"title"]));
			if(!title.length) title = textOf(h[@"title"]);
			if(!title.length) title = textOf(shelf[@"title"]);
			YTShelf *s = [YTShelf new];
			s.title = title;
			s.videos = videos;
			s.continuation = tokenIn(dig(shelf, @[@"content", @"horizontalListRenderer", @"continuations"]));
			s.endpoint = @"browse";
			[out addObject:s];
			return;
		}
		// A page that is one grid of tiles (today's FEhistory): one shelf, titled from the page's header.
		NSDictionary *surface = o[@"tvSurfaceContentRenderer"];
		NSDictionary *grid = dig(surface, @[@"content", @"gridRenderer"]);
		if([grid isKindOfClass:[NSDictionary class]])
		{
			NSMutableArray *videos = [NSMutableArray array];
			collectTiles(grid[@"items"], videos, NO);
			if(!videos.count) return;
			YTShelf *s = [YTShelf new];
			s.title = textOf(dig(surface, @[@"header", @"tvSurfaceHeaderRenderer", @"title"]));
			s.videos = videos;
			s.continuation = tokenIn(grid[@"continuations"]);
			s.endpoint = @"browse";
			[out addObject:s];
			return;
		}
		for(id v in [o allValues]) collectShelves(v, out);
	}
}

static NSURLSession *session(void)
{
	static NSURLSession *s;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
		c.timeoutIntervalForRequest = 30;
		c.HTTPMaximumConnectionsPerHost = 4;
		s = [NSURLSession sessionWithConfiguration:c];
	});
	return s;
}

// The TV client: what the 2018 client's data calls are sent as.
static NSDictionary *tvClient(void)
{
	return @{@"clientName": @"TVHTML5", @"clientVersion": gClientVersion ?: kClientVersion, @"hl": @"en", @"gl": @"US"};
}

// One innertube call as the given client (with the User-Agent that client sends, or none); done on the main thread
// with the parsed answer.
static void innertubeAs(NSString *endpoint, NSDictionary *body, NSDictionary *client, NSString *userAgent,
	NSString *token, void (^done)(NSDictionary *answer, NSError *error))
{
	NSMutableDictionary *b = [body mutableCopy];
	b[@"context"] = @{@"client": client};
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:
		[NSString stringWithFormat:@"https://www.youtube.com/youtubei/v1/%@?prettyPrint=false", endpoint]]];
	r.HTTPMethod = @"POST";
	[r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
	if(userAgent) [r setValue:userAgent forHTTPHeaderField:@"User-Agent"];
	if(token) [r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
	// What the TV client sends with every call (its client number is 7).
	if([client[@"clientName"] isEqual:@"TVHTML5"])
	{
		[r setValue:@"7" forHTTPHeaderField:@"X-YouTube-Client-Name"];
		[r setValue:client[@"clientVersion"] forHTTPHeaderField:@"X-YouTube-Client-Version"];
		[r setValue:@"https://www.youtube.com" forHTTPHeaderField:@"Origin"];
		[r setValue:@"https://www.youtube.com/tv" forHTTPHeaderField:@"Referer"];
	}
	r.HTTPBody = [NSJSONSerialization dataWithJSONObject:b options:0 error:nil];
	[[session() dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0;
		NSDictionary *answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
		if(!error && (status != 200 || ![answer isKindOfClass:[NSDictionary class]]))
			error = [NSError errorWithDomain:@"YTData" code:status userInfo:@{NSLocalizedDescriptionKey:
				[NSString stringWithFormat:@"%@: HTTP %ld", endpoint, (long)status]}];
		if(error) LogLine(@"innertube %@: %@", endpoint, error);
		dispatch_async(dispatch_get_main_queue(), ^{ done(error ? nil : answer, error); });
	}] resume];
}

// A call as the TV client, signed in when the TV has an account (the token belongs to the TV client's sign-in, so it
// goes with this client only).
static void innertube(NSString *endpoint, NSDictionary *body, void (^done)(NSDictionary *answer, NSError *error))
{
	AccountAccessToken(^(NSString *token) { innertubeAs(endpoint, body, tvClient(), kTVUserAgent, token, done); });
}

void YTSearch(NSString *query, void (^done)(YTShelf *results, NSError *error))
{
	// params "EgIQAQ==" is YouTube's "Type: Video" search filter. Without it today's answers are mostly Shorts (tested
	// 2026-12-06: "gaming" gave 115 items, 94 of them Shorts), which the 2018 client never had and videoFromLockup skips.
	// With it the answer is one row of 20 and a token for the next 20 (its horizontalListRenderer continuations, tested
	// 2026-12-20); the 2018 client's search row loaded the next page the same way at its end.
	innertube(@"search", @{@"query": query, @"params": @"EgIQAQ=="}, ^(NSDictionary *answer, NSError *error) {
		NSMutableArray *videos = [NSMutableArray array];
		collectVideos(answer, videos);
		YTShelf *results = [YTShelf new];
		results.videos = videos;
		results.continuation = tokenIn(firstUnder(answer, @"horizontalListRenderer")[@"continuations"]);
		results.endpoint = @"search";
		YTVideo *first = videos.firstObject;
		LogLine(@"search \"%@\": %lu videos%@; first: %@ | %@ | %@ | %@", query, (unsigned long)videos.count,
			results.continuation ? @", more to come" : @"", first.channel, first.views, first.age, first.length);
		done(results, error);
	});
}

void YTMoreVideos(NSString *endpoint, NSString *token, void (^done)(NSArray *videos, NSString *next))
{
	innertube(endpoint, @{@"continuation": token}, ^(NSDictionary *answer, NSError *error) {
		// The page: continuationContents.horizontalListContinuation (a browse row), .gridContinuation (a grid page),
		// or .sectionListContinuation with one shelf (search); newer answers append items with an action instead.
		id page = answer[@"continuationContents"] ?: answer[@"onResponseReceivedActions"];
		NSMutableArray *videos = [NSMutableArray array];
		collectTiles(page, videos, YES);
		collectVideos(page, videos);
		NSDictionary *row = firstUnder(page, @"horizontalListContinuation") ?: firstUnder(page, @"gridContinuation")
			?: firstUnder(page, @"horizontalListRenderer");
		NSString *next = tokenIn(row[@"continuations"]);
		if(!next) next = str(dig(firstUnder(page, @"continuationItemRenderer"), @[@"continuationEndpoint", @"continuationCommand", @"token"]));
		if(!next.length) next = nil;
		LogLine(@"more %@: %lu videos%@%@", endpoint, (unsigned long)videos.count, next ? @", more to come" : @", the end",
			error ? [@"; " stringByAppendingString:error.localizedDescription] : @"");
		done(videos, next);
	});
}

NSArray *YTTopics(void)
{
	return @[@[@"Recommended", @"FEwhat_to_watch"], @[@"Subscriptions", @"FEsubscriptions"], @[@"Music", @"FEtopics_music"],
		@[@"Gaming", @"FEtopics_gaming"], @[@"News", @"FEtopics_news"], @[@"Sports", @"FEtopics_sports"],
		@[@"Live", @"FEtopics_live"]];
}

void YTSuggestions(NSString *query, void (^done)(NSArray *suggestions))
{
	NSURLComponents *u = [NSURLComponents componentsWithString:@"https://clients1.google.com/complete/search"];
	u.queryItems = @[[NSURLQueryItem queryItemWithName:@"client" value:@"youtube-lr"], [NSURLQueryItem queryItemWithName:@"ds" value:@"yt"],
		[NSURLQueryItem queryItemWithName:@"hl" value:@"en"], [NSURLQueryItem queryItemWithName:@"gl" value:@"us"],
		[NSURLQueryItem queryItemWithName:@"xhr" value:@"t"], [NSURLQueryItem queryItemWithName:@"oe" value:@"utf-8"],
		[NSURLQueryItem queryItemWithName:@"q" value:query]];
	[[session() dataTaskWithURL:u.URL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		// ["mil", [["milan parma", 0, [512, 433]], ...], {...}]
		NSArray *answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
		NSMutableArray *out = [NSMutableArray array];
		if([answer isKindOfClass:[NSArray class]] && answer.count > 1 && [answer[1] isKindOfClass:[NSArray class]])
			for(id item in answer[1])
				if([item isKindOfClass:[NSArray class]] && [item count] && [item[0] isKindOfClass:[NSString class]] && out.count < 10)
					[out addObject:item[0]];
		if(error) LogLine(@"suggestions: %@", error.localizedDescription);
		dispatch_async(dispatch_get_main_queue(), ^{ done(out); });
	}] resume];
}

void YTAccount(void (^done)(NSString *name, NSString *photoURL))
{
	innertube(@"account/accounts_list", @{}, ^(NSDictionary *answer, NSError *error) {
		NSDictionary *chosen = nil;
		for(id list in dig(answer, @[@"contents"]))
			for(id section in dig(list, @[@"accountSectionListRenderer", @"contents"]))
				for(id item in dig(section, @[@"accountItemSectionRenderer", @"contents"]))
				{
					NSDictionary *account = dig(item, @[@"accountItem"]);
					if(![account isKindOfClass:[NSDictionary class]]) continue;
					if(!chosen || [account[@"isSelected"] boolValue]) chosen = account;
				}
		NSArray *photos = dig(chosen, @[@"accountPhoto", @"thumbnails"]);
		NSString *photo = [photos isKindOfClass:[NSArray class]] && photos.count ? dig(photos.lastObject, @[@"url"]) : nil;
		if(![photo isKindOfClass:[NSString class]]) photo = nil;
		if([photo hasPrefix:@"//"]) photo = [@"https:" stringByAppendingString:photo];
		NSString *name = textOf(chosen[@"accountName"]);
		LogLine(@"account: %@, picture %@", chosen ? @"found" : @"none", photo ? @"yes" : @"no");
		done(name.length ? name : nil, photo);
	});
}

static void logShelves(NSString *what, NSArray *shelves, NSString *more)
{
	NSUInteger videos = 0, watched = 0, resume = 0, rows = 0;
	for(YTShelf *s in shelves)
	{
		if(s.continuation) rows++;
		for(YTVideo *v in s.videos) { videos++; if(v.watched) watched++; if(v.startSeconds > 0) resume++; }
	}
	LogLine(@"%@: %lu shelves (%lu with more to the right), %lu videos, %lu partly or fully watched, %lu to resume%@", what,
		(unsigned long)shelves.count, (unsigned long)rows, (unsigned long)videos, (unsigned long)watched, (unsigned long)resume,
		more ? @", more shelves to come" : @"");
}

void YTLoadBrowse(NSString *browseId, void (^done)(NSArray *shelves, NSString *more, NSError *error))
{
	innertube(@"browse", @{@"browseId": browseId}, ^(NSDictionary *answer, NSError *error) {
		NSMutableArray *shelves = [NSMutableArray array];
		collectShelves(dig(answer, @[@"contents"]), shelves);
		NSString *more = tokenIn(firstUnder(dig(answer, @[@"contents"]), @"sectionListRenderer")[@"continuations"]);
		logShelves([@"browse " stringByAppendingString:browseId], shelves, more);
		done(shelves, more, error);
	});
}

void YTMoreShelves(NSString *token, void (^done)(NSArray *shelves, NSString *more))
{
	innertube(@"browse", @{@"continuation": token}, ^(NSDictionary *answer, NSError *error) {
		NSDictionary *page = firstUnder(answer[@"continuationContents"], @"sectionListContinuation");
		NSMutableArray *shelves = [NSMutableArray array];
		collectShelves(page[@"contents"], shelves);
		NSString *more = tokenIn(page[@"continuations"]);
		logShelves(@"more shelves", shelves, more);
		done(shelves, more);
	});
}

void YTLoadHome(void (^done)(NSArray *shelves, NSError *error))
{
	NSArray *list = YTHomeShelves();
	NSMutableArray *results = [NSMutableArray array];
	for(NSUInteger i = 0; i < list.count; i++) [results addObject:[NSNull null]];
	__block NSUInteger pending = list.count;
	__block NSError *firstError;
	for(NSUInteger i = 0; i < list.count; i++)
		YTSearch(list[i][1], ^(YTShelf *s, NSError *error) {
			if(s.videos.count)
			{
				s.title = list[i][0];
				results[i] = s;
			}
			if(error && !firstError) firstError = error;
			if(--pending) return;
			NSMutableArray *shelves = [NSMutableArray array];
			for(id s in results) if(s != [NSNull null]) [shelves addObject:s];
			done(shelves, shelves.count ? nil : firstError);
		});
}

void YTImage(NSString *url, void (^done)(UIImage *image))
{
	static NSCache *cache;
	static NSMutableDictionary *waiting;   // url -> blocks waiting for it
	if(!cache) { cache = [NSCache new]; cache.countLimit = 80; waiting = [NSMutableDictionary dictionary]; }
	UIImage *have = [cache objectForKey:url];
	if(have) { done(have); return; }
	if(waiting[url]) { [waiting[url] addObject:[done copy]]; return; }
	waiting[url] = [NSMutableArray arrayWithObject:[done copy]];
	[[session() dataTaskWithURL:[NSURL URLWithString:url] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		// Decoded here, off the main thread: drawn once into a bitmap, so showing it does not decode the JPEG.
		UIImage *img = data ? [UIImage imageWithData:data] : nil;
		if(img)
		{
			UIGraphicsBeginImageContextWithOptions(img.size, YES, 1);
			[img drawAtPoint:CGPointZero];
			img = UIGraphicsGetImageFromCurrentImageContext();
			UIGraphicsEndImageContext();
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			if(img) [cache setObject:img forKey:url];
			NSArray *blocks = waiting[url];
			[waiting removeObjectForKey:url];
			for(void (^b)(UIImage *) in blocks) b(img);
		});
	}] resume];
}

// The stream: asked as YouTube's iOS app, whose answer carries an HLS playlist (hlsManifestUrl). Tested 2026-12-06
// from the PC: the TV client's answer is "UNPLAYABLE" ("The page needs to be reloaded") without the current web
// player's tokens; the iOS client's is "OK" with an HLS master playlist of H.264 (avc1, 144p to 1080p) and VP9
// variants, MPEG-TS segments (playable by iOS 8's AVPlayer, which has no fragmented MP4) and the sound as a separate
// AAC rendition. The URLs are tied to the IP address that asked, so the TV asks itself.
// The TV client's current player script, as youtube.com/tv names it (tested 2026-12-07: "/s/player/05692067/
// tv-player-es6.vflset/tv-player-es6.js", 2.4 MB). A signed-in TV client's play request is answered
// "UNPLAYABLE: The page needs to be reloaded" unless it carries the script's signatureTimestamp (20788 in that
// script), the way the real client sends it. The script is kept on the TV per player id, so it is fetched only when
// YouTube changes it.
static NSString *gPlayerJS;    // the script's text
static NSInteger gSTS;

static NSString *firstMatch(NSString *text, NSString *pattern, NSUInteger group)
{
	NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
	NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
	return m ? [text substringWithRange:[m rangeAtIndex:group]] : nil;
}

static void get(NSString *url, NSString *ua, void (^done)(NSData *data))
{
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
	if(ua) [r setValue:ua forHTTPHeaderField:@"User-Agent"];
	[[session() dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0;
		if(status != 200) { LogLine(@"get %@: %@ HTTP %ld", url, error.localizedDescription, (long)status); data = nil; }
		dispatch_async(dispatch_get_main_queue(), ^{ done(data); });
	}] resume];
}

void YTPlayerScript(void (^done)(NSString *script, NSInteger sts))
{
	if(gPlayerJS) { done(gPlayerJS, gSTS); return; }
	get(@"https://www.youtube.com/tv", kTVUserAgent, ^(NSData *page) {
		NSString *html = page ? [[NSString alloc] initWithData:page encoding:NSUTF8StringEncoding] : nil;
		NSString *path = html ? firstMatch(html, @"/s/player/([\\w-]+)/[\\w/.-]*?\\.js", 0) : nil;
		NSString *pid = path ? firstMatch(path, @"/s/player/([\\w-]+)/", 1) : nil;
		NSString *version = html ? firstMatch(html, @"INNERTUBE_CLIENT_VERSION.{0,4}?(7\\.[0-9.]+)", 1) : nil;
		if(version) { gClientVersion = version; LogLine(@"TV client version %@", version); }
		if(!pid) { LogLine(@"player script: not named on youtube.com/tv"); done(nil, 0); return; }
		NSString *file = [NSString stringWithFormat:@"/var/mobile/Library/FrontTube/player-%@.js", pid];
		void (^use)(NSString *) = ^(NSString *js) {
			gPlayerJS = js;
			gSTS = [firstMatch(js ?: @"", @"signatureTimestamp:?\\s*(\\d+)", 1) integerValue];
			LogLine(@"player script %@: %lu bytes, signatureTimestamp %ld", pid, (unsigned long)js.length, (long)gSTS);
			done(gPlayerJS, gSTS);
		};
		NSString *have = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil];
		if(have.length) { use(have); return; }
		get([@"https://www.youtube.com" stringByAppendingString:path], nil, ^(NSData *data) {
			NSString *js = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
			if(!js.length) { done(nil, 0); return; }
			// Older scripts of other ids are dropped.
			for(NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/var/mobile/Library/FrontTube" error:nil])
				if([f hasPrefix:@"player-"]) [[NSFileManager defaultManager] removeItemAtPath:[@"/var/mobile/Library/FrontTube/" stringByAppendingString:f] error:nil];
			[js writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
			use(js);
		});
	});
}

// The fallback when the visionOS client has no HLS (see YTStream): SABR (server-ABR), ported from TubeReplacer (see SabrStream). A plain
// range GET of a googlevideo url now 403s past the first chunk, so there is no "just fetch the MP4" path left. The
// /player answer carries serverAbrStreamingUrl and the ustreamer config SABR needs; SabrStream then POSTs the SABR
// protobuf, transmuxes the fMP4 it streams back to MPEG-TS (iOS 8 has no fragmented-MP4 HLS), and serves local HLS
// that AVPlayer can play. avc1 + mp4a only (no VP9/Opus decoder); SABR is told a small viewport so it serves a low
// resolution the single-core A5 can keep up with.
static void sabrStreamFor(NSString *videoID, void (^done)(id sabrStream, NSURL *url, double seconds, NSString *problem));

// The client: with a BotGuard poToken (BotGuard.m) the web client www.youtube.com served the token's page as (MWEB),
// with the token in /player and in SABR, as TubeReplacer does; YouTube then streams the whole video. Without one, the
// ANDROID client, whose /player answers without a token but whose stream stops about a minute in
// (StreamProtectionStatus 3). The SABR StreamerContext must name the /player client.
// `done` hands back the live SabrStream (keep it alive for the whole of playback) and its local URL.
static void streamFrom(NSString *videoID, NSDictionary *answer, NSError *error, NSDictionary *sabrClient, NSString *poToken,
	void (^done)(id sabrStream, NSURL *url, double seconds, NSString *problem))
{
	NSString *status = str(dig(answer, @[@"playabilityStatus", @"status"]));
	NSString *sabrURL = str(dig(answer, @[@"streamingData", @"serverAbrStreamingUrl"]));
	NSString *ustream = str(dig(answer, @[@"playerConfig", @"mediaCommonConfig", @"mediaUstreamerRequestConfig", @"videoPlaybackUstreamerConfig"]));
	NSArray *fmts = dig(answer, @[@"streamingData", @"adaptiveFormats"]);

	// Keep only the formats SABR can feed this device: H.264 video and AAC audio. VP9/AV1/Opus are dropped.
	NSMutableArray *formats = [NSMutableArray array];
	BOOL haveVideo = NO, haveAudio = NO; double vms = 0;
	for(NSDictionary *f in [fmts isKindOfClass:[NSArray class]] ? fmts : @[])
	{
		NSString *mt = str(f[@"mimeType"]);
		BOOL isVideo = [mt hasPrefix:@"video/mp4"] && [mt rangeOfString:@"avc1"].location != NSNotFound;
		BOOL isAudio = [mt hasPrefix:@"audio/mp4"] && [mt rangeOfString:@"mp4a"].location != NSNotFound;
		if(!isVideo && !isAudio) continue;
		if(isVideo && [f[@"height"] integerValue] > 720) continue;   // 720p ceiling for the A5
		TRAdaptiveFormat *af = [[TRAdaptiveFormat alloc] init];
		af.itag = [f[@"itag"] unsignedIntValue];
		af.mimeType = mt;
		af.bitrate = [f[@"bitrate"] unsignedIntValue];
		af.width = [f[@"width"] intValue];
		af.height = [f[@"height"] intValue];
		af.lastModified = str(f[@"lastModified"]);
		af.xtags = str(f[@"xtags"]);
		[formats addObject:af];
		if(isVideo) { haveVideo = YES; if(!vms) vms = [f[@"approxDurationMs"] doubleValue]; }
		else haveAudio = YES;
	}

	double seconds = [str(dig(answer, @[@"videoDetails", @"lengthSeconds"])) doubleValue];
	if(seconds <= 0) seconds = vms / 1000.0;
	LogLine(@"player %@ (%@%@): %@ sabr=%@ ustream=%@ formats=%lu %.0fs", videoID, sabrClient[@"version"],
		poToken ? @", poToken" : @"", status.length ? status : error.localizedDescription, sabrURL.length ? @"yes" : @"no",
		ustream.length ? @"yes" : @"no", (unsigned long)formats.count, seconds);

	if(sabrURL.length && ustream.length && haveVideo && haveAudio)
	{
		SabrStream *s = [[SabrStream alloc] initWithStreamURL:sabrURL ustreamConfig:ustream formats:formats
		                                             videoID:videoID client:sabrClient poToken:poToken];
		[s start];
		done(s, [s localURL], seconds, nil);
		return;
	}
	NSString *reason = str(dig(answer, @[@"playabilityStatus", @"reason"]));
	done(nil, nil, 0, reason.length ? reason : error ? error.localizedDescription : @"This video can't be played.");
}

static void androidStream(NSString *videoID, void (^done)(id sabrStream, NSURL *url, double seconds, NSString *problem))
{
	NSDictionary *client = @{@"clientName": @"ANDROID", @"clientVersion": ConfigString(@"android_version"), @"androidSdkVersion": @34,
		@"hl": @"en", @"gl": @"US"};
	NSString *ua = ConfigString(@"android_user_agent");
	NSDictionary *sabr = @{@"id": @3, @"version": ConfigString(@"android_version"), @"osName": @"Android", @"osVersion": @"11", @"sdk": @34};
	innertubeAs(@"player", @{@"videoId": videoID, @"contentCheckOk": @YES, @"racyCheckOk": @YES}, client, ua, nil,
		^(NSDictionary *answer, NSError *error) { streamFrom(videoID, answer, error, sabr, nil, done); });
}

// The visionOS client, as TubeReplacerPlus (github.com/memeguyonyt/TubeReplacerPlus, googleapp/playerservice.x,
// after TubeX) asks for it: with an anonymous visitor id its /player answer carries an hlsManifestUrl whose renditions
// are MPEG-TS that iOS 8's AVPlayer plays as they are, to the end, with no poToken (tested 2026-12-07: segments at 0,
// 50 and 90 % served). No SABR, no transmuxing. Its master needs trimming for iOS 8 (see trimMaster); the trimmed one
// is served from a local SabrServer, the renditions come straight from googlevideo.
static NSString *gVisitor;
static void visionCall(NSString *endpoint, NSDictionary *body, int clientID, NSDictionary *client, NSString *ua,
	void (^done)(NSDictionary *answer))
{
	NSMutableDictionary *cl = [client mutableCopy];
	cl[@"hl"] = @"en";
	cl[@"gl"] = [[NSLocale currentLocale] objectForKey:NSLocaleCountryCode] ?: @"US";
	if(gVisitor) cl[@"visitorData"] = gVisitor;
	NSMutableDictionary *b = [body mutableCopy];
	b[@"context"] = @{@"client": cl};
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:
		[NSString stringWithFormat:@"https://www.youtube.com/youtubei/v1/%@?prettyPrint=false", endpoint]]];
	r.HTTPMethod = @"POST";
	r.timeoutInterval = 20;
	r.HTTPBody = [NSJSONSerialization dataWithJSONObject:b options:0 error:nil];
	[r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
	[r setValue:ua forHTTPHeaderField:@"User-Agent"];
	[r setValue:[NSString stringWithFormat:@"%d", clientID] forHTTPHeaderField:@"X-YouTube-Client-Name"];
	[r setValue:cl[@"clientVersion"] forHTTPHeaderField:@"X-YouTube-Client-Version"];
	[r setValue:@"https://www.youtube.com" forHTTPHeaderField:@"Origin"];
	[r setValue:@"en" forHTTPHeaderField:@"Accept-Language"];
	if(gVisitor) [r setValue:gVisitor forHTTPHeaderField:@"X-Goog-Visitor-Id"];
	[[session() dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		NSDictionary *answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
		if(![answer isKindOfClass:[NSDictionary class]]) answer = nil;
		if(!answer) LogLine(@"%@: HTTP %ld, %lu bytes, %@", endpoint, [response isKindOfClass:[NSHTTPURLResponse class]] ? (long)[(NSHTTPURLResponse *)response statusCode] : 0L,
			(unsigned long)data.length, error.localizedDescription);
		dispatch_async(dispatch_get_main_queue(), ^{
			NSString *v = str(dig(answer, @[@"responseContext", @"visitorData"]));
			if(v.length) gVisitor = v;
			done(answer);
		});
	}] resume];
}

// YouTube's master, cut down to what iOS 8 plays: the H.264 variants, 144p to 1080p (the A5 decodes them in
// hardware, 1080p30 High 4.0 included; VP9 is dropped) and the audio renditions they name. Their video variants carry no sound: the audio is a
// separate AUDIO group, so playing one variant's playlist alone is silent. Subtitles (WebVTT) are left out.
static NSString *trimMaster(NSString *master, int *maxHeight)
{
	NSArray *lines = [master componentsSeparatedByString:@"\n"];
	NSMutableArray *variants = [NSMutableArray array];
	NSMutableSet *groups = [NSMutableSet set];
	*maxHeight = 0;
	for(NSUInteger i = 0; i + 1 < lines.count; i++)
	{
		NSString *l = [lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if(![l hasPrefix:@"#EXT-X-STREAM-INF"] || [l rangeOfString:@"avc1"].location == NSNotFound) continue;
		int h = [firstMatch(l, @"RESOLUTION=\\d+x(\\d+)", 1) intValue];
		NSString *group = firstMatch(l, @"AUDIO=\"([^\"]+)\"", 1);
		if(group) [groups addObject:group];
		l = [l stringByReplacingOccurrencesOfString:@",SUBTITLES=\"vtt\"" withString:@""];
		[variants addObject:[NSString stringWithFormat:@"%@\n%@", l,
			[lines[i + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]]];
		*maxHeight = MAX(*maxHeight, h);
	}
	if(!variants.count) return nil;
	NSMutableArray *out = [NSMutableArray arrayWithObject:@"#EXTM3U"];
	for(NSString *line in lines)
	{
		NSString *l = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		NSString *group = firstMatch(l, @"GROUP-ID=\"([^\"]+)\"", 1);
		if([l hasPrefix:@"#EXT-X-MEDIA"] && [l rangeOfString:@"TYPE=AUDIO"].location != NSNotFound && group && [groups containsObject:group])
			[out addObject:l];
	}
	[out addObjectsFromArray:variants];
	return [[out componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
}

// `tries`: how often to ask again, a second later, when there was no answer at all (seen once right after the start): the
// SABR fallback is slow, 360p, and can stop about a minute in.
static void visionStream(NSString *videoID, int tries, void (^done)(id server, NSURL *playlist, double seconds, NSString *problem))
{
	NSString *ua = ConfigString(@"vision_user_agent");
	NSDictionary *client = @{@"clientName": @"VISIONOS", @"clientVersion": ConfigString(@"vision_version"), @"deviceMake": @"Apple",
		@"deviceModel": @"RealityDevice14,1", @"osName": @"visionOS", @"osVersion": @"1.0.21N305"};
	void (^player)(void) = ^{
		visionCall(@"player", @{@"videoId": videoID, @"contentCheckOk": @YES, @"racyCheckOk": @YES}, 101, client, ua, ^(NSDictionary *answer) {
			NSString *hls = str(dig(answer, @[@"streamingData", @"hlsManifestUrl"]));
			double seconds = [str(dig(answer, @[@"videoDetails", @"lengthSeconds"])) doubleValue];
			id live = dig(answer, @[@"videoDetails", @"isLive"]), upcoming = dig(answer, @[@"videoDetails", @"isUpcoming"]);
			if(([live respondsToSelector:@selector(boolValue)] && [live boolValue]) || ([upcoming respondsToSelector:@selector(boolValue)] && [upcoming boolValue])
				|| [str(dig(answer, @[@"playabilityStatus", @"status"])) isEqualToString:@"LIVE_STREAM_OFFLINE"])
			{
				LogLine(@"player %@: a live stream, not supported", videoID);
				done(nil, nil, 0, @"Live streams aren't supported yet. Press Menu to go back.");
				return;
			}
			if(!answer && tries > 0)
			{
				LogLine(@"player %@ (visionOS): no answer, asking again", videoID);
				dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ visionStream(videoID, tries - 1, done); });
				return;
			}
			if(!hls.length)
			{
				LogLine(@"player %@ (visionOS): %@ %@, no HLS", videoID, str(dig(answer, @[@"playabilityStatus", @"status"])),
					str(dig(answer, @[@"playabilityStatus", @"reason"])));
				done(nil, nil, 0, nil);
				return;
			}
			get(hls, ua, ^(NSData *data) {
				int height = 0;
				NSString *master = data ? trimMaster([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding], &height) : nil;
				LogLine(@"player %@ (visionOS): HLS up to %dp %.0fs", videoID, height, seconds);
				if(!master) { done(nil, nil, 0, nil); return; }
				SabrServer *server = [[SabrServer alloc] initWithMaster:master];
				[server start];
				done(server, [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/master.m3u8", server.port]], seconds, nil);
			});
		});
	};
	if(gVisitor) player();
	else visionCall(@"visitor_id", @{}, 1, @{@"clientName": @"WEB", @"clientVersion": @"2.20250312.04.00"},
		@"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36",
		^(NSDictionary *answer) { player(); });
}

// The master's variants as (EXT-X-STREAM-INF line, uri) pairs, and its other lines (the audio renditions).
static NSArray *masterVariants(NSString *master, NSMutableArray *other)
{
	NSArray *lines = [master componentsSeparatedByString:@"\n"];
	NSMutableArray *variants = [NSMutableArray array];
	for(NSUInteger i = 0; i < lines.count; i++)
	{
		NSString *l = lines[i];
		if([l hasPrefix:@"#EXT-X-STREAM-INF"] && i + 1 < lines.count) { [variants addObject:@[l, lines[i + 1]]]; i++; }
		else if(l.length && ![l isEqualToString:@"#EXTM3U"]) [other addObject:l];
	}
	return variants;
}

static int variantHeight(NSArray *v) { return [firstMatch(v[0], @"RESOLUTION=\\d+x(\\d+)", 1) intValue]; }
static double variantBandwidth(NSArray *v) { return [firstMatch(v[0], @"BANDWIDTH=(\\d+)", 1) doubleValue]; }

NSArray *YTMasterHeights(NSString *master)
{
	NSMutableSet *set = [NSMutableSet set];
	for(NSArray *v in masterVariants(master, [NSMutableArray array])) if(variantHeight(v) > 0) [set addObject:@(variantHeight(v))];
	return [set.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) { return [b compare:a]; }];
}

NSString *YTMasterFor(NSString *master, int height, double bitsPerSecond)
{
	NSMutableArray *out = [NSMutableArray arrayWithObject:@"#EXTM3U"];
	NSArray *variants = [masterVariants(master, out) sortedArrayUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
		return [@(variantBandwidth(a)) compare:@(variantBandwidth(b))];
	}];
	NSMutableArray *chosen = [NSMutableArray array];
	if(height > 0)
	{
		for(NSArray *v in variants) if(variantHeight(v) == height) [chosen addObject:v];
	}
	else
	{
		// AVPlayer starts on the first variant: the best one that fits in 3/4 of the estimate (the lowest if none),
		// then the others for its own switching.
		NSArray *start = variants.firstObject;
		for(NSArray *v in variants) if(variantBandwidth(v) <= bitsPerSecond * 0.75) start = v;
		if(start) [chosen addObject:start];
		for(NSArray *v in variants) if(v != start) [chosen addObject:v];
	}
	if(!chosen.count) return master;
	for(NSArray *v in chosen) [out addObjectsFromArray:v];
	return [[out componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
}

int YTMasterVariantHeight(NSString *master, NSString *uri, double *bandwidth)
{
	if(bandwidth) *bandwidth = 0;
	if(!uri) return 0;
	for(NSArray *v in masterVariants(master, [NSMutableArray array]))
		if([v[1] isEqualToString:uri]) { if(bandwidth) *bandwidth = variantBandwidth(v); return variantHeight(v); }
	return 0;
}

void YTStream(NSString *videoID, void (^done)(id sabrStream, NSURL *url, double seconds, NSString *problem))
{
	if(!ConfigOn(@"route_vision")) { sabrStreamFor(videoID, done); return; }
	visionStream(videoID, 2, ^(id server, NSURL *playlist, double seconds, NSString *problem) {
		if(playlist || problem) { done(server, playlist, seconds, problem); return; }
		if(!ConfigOn(@"route_sabr")) { done(nil, nil, 0, @"This video can't be played."); return; }
		sabrStreamFor(videoID, done);
	});
}

// SABR, when the visionOS client has no stream: with a BotGuard poToken (the whole video) or without (the first minute).
// BotGuard and the nsig webview start here, on first use (a few seconds).
static void sabrStreamFor(NSString *videoID, void (^done)(id sabrStream, NSURL *url, double seconds, NSString *problem))
{
	[[YTAuth shared] prepare];   // warm the nsig webview; harmless if already done
	[[BotGuard shared] poTokenFor:videoID wait:20 done:^(NSString *poToken) {
		if(!poToken)
		{
			LogLine(@"stream %@: no poToken, ANDROID client (stops about a minute in)", videoID);
			androidStream(videoID, done);
			return;
		}
		YTPlayerScript(^(NSString *script, NSInteger sts) {
			// TubeReplacer's web client and /player body (YoutubeClientType webClient, TRRequestBuilder).
			NSDictionary *web = @{@"hl": @"en", @"gl": [[NSLocale currentLocale] objectForKey:NSLocaleCountryCode] ?: @"US",
				@"clientName": @"web", @"clientVersion": ConfigString(@"web_version"), @"platform": @"DESKTOP",
				@"userAgent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.5 Safari/605.1.15,gzip(gfe)"};
			NSDictionary *body = @{@"videoId": videoID, @"racyCheckOk": @YES, @"contentCheckOk": @YES,
				@"serviceIntegrityDimensions": @{@"poToken": poToken},
				@"playbackContext": @{@"contentPlaybackContext": @{@"signatureTimestamp": @(sts), @"vis": @0, @"splay": @NO},
					@"devicePlaybackCapabilities": @{@"supportsVp9Encoding": @NO}}};
			NSDictionary *sabr = @{@"id": @1, @"version": ConfigString(@"web_version")};
			innertubeAs(@"player", body, web, nil, nil, ^(NSDictionary *answer, NSError *error) {
				if(str(dig(answer, @[@"streamingData", @"serverAbrStreamingUrl"])).length)
					streamFrom(videoID, answer, error, sabr, poToken, done);
				else
				{
					LogLine(@"player %@ as %@: %@ %@; ANDROID client instead", videoID, web[@"clientName"],
						str(dig(answer, @[@"playabilityStatus", @"status"])), str(dig(answer, @[@"playabilityStatus", @"reason"])));
					androidStream(videoID, done);
				}
			});
		});
	}];
}

// The owner's picture for the player's title card (/next's videoOwnerRenderer; search items carry none) and the
// suggestions: today's TV /next has them as untitled rows of video tiles, plus a row of Shorts, at
// contents.singleColumnWatchNextResults.pivot (the 2017/2018 client read pivot.pivot, see Pivot.m).
// The autoplay video and countdown: today's TV /next has contents.singleColumnWatchNextResults.autoplay.autoplay with
// countDownSecs (5, tested 2026-12-20) and sets[0].autoplayVideoRenderer's watch endpoint (the first suggestion), as
// the 2018 client's autoplayRenderer had them (it built its end screen's autoplay tile from these).
void YTWatchNext(NSString *videoID, void (^done)(NSString *avatarURL, NSArray *related, YTVideo *autoplay, NSInteger countDown))
{
	innertube(@"next", @{@"videoId": videoID}, ^(NSDictionary *answer, NSError *error) {
		NSMutableArray *related = [NSMutableArray array];
		collectTiles(dig(answer, @[@"contents", @"singleColumnWatchNextResults", @"pivot"]), related, YES);
		collectVideos(dig(answer, @[@"contents", @"singleColumnWatchNextResults", @"pivot"]), related);
		NSDictionary *auto_ = dig(answer, @[@"contents", @"singleColumnWatchNextResults", @"autoplay", @"autoplay"]);
		NSInteger countDown = [dig(auto_, @[@"countDownSecs"]) respondsToSelector:@selector(integerValue)] ? [dig(auto_, @[@"countDownSecs"]) integerValue] : 0;
		NSString *nextID = nil;
		for(id set in [auto_[@"sets"] isKindOfClass:[NSArray class]] ? auto_[@"sets"] : @[])
		{
			NSDictionary *r = dig(set, @[@"autoplayVideoRenderer"]);
			nextID = str(dig(firstUnder(r, @"watchEndpoint"), @[@"videoId"]));
			if(nextID.length) break;
		}
		YTVideo *autoplay = nil;
		for(YTVideo *v in related) if([v.videoID isEqualToString:nextID]) { autoplay = v; break; }
		if(nextID.length && !autoplay) LogLine(@"next %@: autoplay %@ is not among the suggestions", videoID, nextID);
		__block NSString *found = nil;
		__block void (^walk)(id);
		__block __weak void (^weakWalk)(id);
		weakWalk = walk = ^(id o) {
			if(found) return;
			if([o isKindOfClass:[NSArray class]]) { for(id v in o) weakWalk(v); return; }
			if(![o isKindOfClass:[NSDictionary class]]) return;
			NSArray *thumbs = dig(o, @[@"videoOwnerRenderer", @"thumbnail", @"thumbnails"]);
			if([thumbs isKindOfClass:[NSArray class]] && thumbs.count) { found = str([thumbs.lastObject objectForKey:@"url"]); return; }
			for(id v in [o allValues]) weakWalk(v);
		};
		walk(answer);
		if([found hasPrefix:@"//"]) found = [@"https:" stringByAppendingString:found];
		done(found.length ? found : nil, related, autoplay, countDown);
	});
}

// ---------------------------------------------------------------- storyboard

@implementation YTStoryboard {
	NSString *_base, *_name, *_sigh;
	NSInteger _level;
	CGFloat _w, _h;
	NSUInteger _cols, _rows;
	double _interval;   // ms between frames; 0: spread over the length
}

// spec: "<base url with $L and $N>|<level 0>|<level 1>|..." with each level "w#h#count#cols#rows#intervalMs#name#sigh"
// (name "M$M": $M is the sheet number). The last level has the largest frames (160x90).
- (instancetype)initWithSpec:(NSString *)spec
{
	NSArray *parts = [spec componentsSeparatedByString:@"|"];
	if(parts.count < 2) return nil;
	NSArray *f = [parts.lastObject componentsSeparatedByString:@"#"];
	if(f.count < 8 || ![parts[0] hasPrefix:@"http"] || !(self = [super init])) return nil;
	_base = parts[0];
	_level = parts.count - 2;
	_w = [f[0] doubleValue]; _h = [f[1] doubleValue];
	_count = [f[2] integerValue];
	_cols = MAX(1, [f[3] integerValue]); _rows = MAX(1, [f[4] integerValue]);
	_interval = [f[5] doubleValue];
	_name = f[6]; _sigh = f[7];
	return _count && _w > 0 ? self : nil;
}

- (NSUInteger)frameAt:(double)seconds length:(double)length
{
	double interval = _interval > 0 ? _interval / 1000 : length > 0 ? length / _count : 0;
	if(interval <= 0 || !isfinite(seconds)) return 0;
	return (NSUInteger)MIN((double)_count - 1, MAX(0, floor(seconds / interval)));
}

- (NSString *)sheetURLFor:(NSUInteger)frame rect:(CGRect *)rect
{
	NSUInteger perSheet = _cols * _rows, sheet = frame / perSheet, k = frame % perSheet;
	if(rect) *rect = CGRectMake((k % _cols) * _w, (k / _cols) * _h, _w, _h);
	NSString *name = [_name stringByReplacingOccurrencesOfString:@"$M" withString:[NSString stringWithFormat:@"%lu", (unsigned long)sheet]];
	NSString *url = [[_base stringByReplacingOccurrencesOfString:@"$L" withString:[NSString stringWithFormat:@"%ld", (long)_level]]
		stringByReplacingOccurrencesOfString:@"$N" withString:name];
	// Plain HTTP: i.ytimg.com serves the sheets on it too (tested), which spares the A5 a TLS handshake.
	if([url hasPrefix:@"https://"]) url = [@"http://" stringByAppendingString:[url substringFromIndex:8]];
	return [url stringByAppendingFormat:@"%@sigh=%@", [url rangeOfString:@"?"].location == NSNotFound ? @"?" : @"&", _sigh];
}
@end

void YTLoadStoryboard(NSString *videoID, void (^done)(YTStoryboard *storyboard))
{
	NSDictionary *client = @{@"clientName": @"IOS", @"clientVersion": ConfigString(@"ios_version"), @"deviceMake": @"Apple", @"deviceModel": @"iPhone16,2",
		@"osName": @"iPhone", @"osVersion": @"18.3.2.22D82", @"hl": @"en", @"gl": @"US"};
	NSString *ua = ConfigString(@"ios_user_agent");
	innertubeAs(@"player", @{@"videoId": videoID, @"contentCheckOk": @YES, @"racyCheckOk": @YES}, client, ua, nil, ^(NSDictionary *answer, NSError *error) {
		NSString *spec = str(dig(answer, @[@"storyboards", @"playerStoryboardSpecRenderer", @"spec"]));
		YTStoryboard *s = spec.length ? [[YTStoryboard alloc] initWithSpec:spec] : nil;
		LogLine(@"storyboard %@: %@", videoID, s ? [NSString stringWithFormat:@"%lu frames", (unsigned long)s.count] : @"none");
		done(s);
	});
}

// ---------------------------------------------------------------- kept on the TV

static NSString *const kAutoplayKey = @"Autoplay", *const kRecentKey = @"RecentSearches";

BOOL YTAutoplay(void)
{
	id v = [[NSUserDefaults standardUserDefaults] objectForKey:kAutoplayKey];
	return v ? [v boolValue] : YES;
}

void YTSetAutoplay(BOOL on) { [[NSUserDefaults standardUserDefaults] setBool:on forKey:kAutoplayKey]; }

NSArray *YTRecentSearches(void)
{
	NSArray *a = [[NSUserDefaults standardUserDefaults] arrayForKey:kRecentKey];
	return a ?: @[];
}

void YTAddRecentSearch(NSString *query)
{
	query = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	if(!query.length) return;
	if(query.length > 100) query = [query substringToIndex:100];
	NSMutableArray *a = [YTRecentSearches() mutableCopy];
	[a removeObject:query];
	[a insertObject:query atIndex:0];
	while(a.count > 10) [a removeLastObject];
	[[NSUserDefaults standardUserDefaults] setObject:a forKey:kRecentKey];
}

void YTClearRecentSearches(void) { [[NSUserDefaults standardUserDefaults] removeObjectForKey:kRecentKey]; }
