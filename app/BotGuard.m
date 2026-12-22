#import "BotGuard.h"
#import "Log.h"
#import <UIKit/UIKit.h>

// The web client's key and request key for the attestation API (from TubeReplacer / BgUtils).
static NSString *const kJnnKey = @"AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw";
static NSString *const kRequestKey = @"O43z0dpjhgX20SCx4KAo";
static const NSTimeInterval kStepTimeout = 30;
// A desktop browser for the page and the webview alike. With this app's own user agent YouTube serves the mobile
// page (MWEB), and GenerateIT gives no integrity token for that challenge (tested 2026-12-07, here and in Chrome);
// for the desktop page (WEB) it does. The two must match. Safari's, as TubeReplacer's web client names it.
static NSString *const kDesktopUA = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.5 Safari/605.1.15";

// The challenge opens www.youtube.com/ytscframe (or /_/bscframe) in a frame; YouTube's own needs a newer browser
// than iOS 8's, so a copy with polyfills (botguard_frame.html, from TubeReplacer) is served in its place.
@interface BotGuardFrame : NSURLProtocol
@end

@implementation BotGuardFrame
+ (BOOL)canInitWithRequest:(NSURLRequest *)request
{
	NSString *path = request.URL.path;
	return [request.URL.host hasSuffix:@"youtube.com"] && ([path isEqualToString:@"/ytscframe"] || [path isEqualToString:@"/_/bscframe"]);
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading
{
	NSData *data = [NSData dataWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"botguard_frame" ofType:@"html"]];
	if(!data) { [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorFileDoesNotExist userInfo:nil]]; return; }
	NSURLResponse *r = [[NSURLResponse alloc] initWithURL:self.request.URL MIMEType:@"text/html" expectedContentLength:data.length textEncodingName:@"utf-8"];
	[self.client URLProtocol:self didReceiveResponse:r cacheStoragePolicy:NSURLCacheStorageNotAllowed];
	[self.client URLProtocol:self didLoadData:data];
	[self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

@interface BotGuard () <UIWebViewDelegate>
@property (nonatomic, strong) UIWebView *webView;
@property (nonatomic, assign) int run;               // the sequence's number; answers of an older run are dropped
@property (nonatomic, assign) BOOL starting, ready;  // ready: tokens can be minted
@property (nonatomic, strong) NSDate *expires;        // when the integrity token runs out
@property (nonatomic, strong) NSMutableArray *waiting; // blocks waiting for ready (or failure)
@property (nonatomic, copy) void (^onStatus)(NSString *status);     // status:// from the page
@property (nonatomic, copy) void (^onResponse)(NSString *response); // botguard-response:// from the page
@property (nonatomic, strong, readwrite) NSDictionary *webClient;
@property (nonatomic, strong, readwrite) NSNumber *webClientID;
@end

@implementation BotGuard

+ (instancetype)shared
{
	static BotGuard *s;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		s = [[BotGuard alloc] init];
		s.waiting = [NSMutableArray array];
		[NSURLProtocol registerClass:[BotGuardFrame class]];
		// UIWebView takes its user agent from this default, read when the first webview is made (YTAuth's nsig
		// webview gets it too, which it does not mind).
		[[NSUserDefaults standardUserDefaults] registerDefaults:@{@"UserAgent": kDesktopUA}];
	});
	return s;
}

- (void)fail:(NSString *)why run:(int)run
{
	if(run != self.run) return;
	LogLine(@"botguard: %@", why);
	self.starting = NO;
	self.ready = NO;
	[self flush];
}

// Wakes everyone waiting, whatever the outcome.
- (void)flush
{
	NSArray *w = [self.waiting copy];
	[self.waiting removeAllObjects];
	for(void (^b)(void) in w) b();
}

- (NSString *)js:(NSString *)script { return [self.webView stringByEvaluatingJavaScriptFromString:script]; }

// A JS literal of any JSON value (strings escaped for the page).
static NSString *literal(id value)
{
	NSData *d = [NSJSONSerialization dataWithJSONObject:@[value] options:0 error:nil];
	NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
	return [s substringWithRange:NSMakeRange(1, s.length - 2)];
}

- (void)prepare
{
	if(self.starting) return;
	self.starting = YES;
	self.ready = NO;
	int run = ++self.run;
	LogLine(@"botguard: starting");
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * kStepTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if(run == self.run && self.starting) [self fail:@"timed out" run:run];
	});

	[self.webView removeFromSuperview];
	UIWebView *wv = [[UIWebView alloc] initWithFrame:CGRectMake(-500, -500, 100, 100)];   // off screen, never shown
	wv.delegate = self;
	[[UIApplication sharedApplication].keyWindow addSubview:wv];
	self.webView = wv;
	__weak BotGuard *weakSelf = self;
	self.onStatus = ^(NSString *status) {
		if([status isEqualToString:@"scriptsLoaded"]) [weakSelf fetchPage:run];
	};
	NSString *html = [NSString stringWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"botguard" ofType:@"html"]
		encoding:NSUTF8StringEncoding error:nil];
	if(!html.length) { [self fail:@"botguard.html missing" run:run]; return; }
	[wv loadHTMLString:html baseURL:[NSURL URLWithString:@"https://www.youtube.com"]];
}

// 1. The page: ytcfg and the challenge. Both are JS object literals; the webview turns them into JSON.
- (void)fetchPage:(int)run
{
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.youtube.com/"]];
	[r setValue:@"hideBrowserUpgradeBox=true" forHTTPHeaderField:@"Cookie"];
	[r setValue:kDesktopUA forHTTPHeaderField:@"User-Agent"];
	[r setValue:@"Mozilla/5.0 (X11; Linux x86_64; rv:153.0) Gecko/20100101 Firefox/153.0" forHTTPHeaderField:@"OV-User-Agent"];
	r.timeoutInterval = kStepTimeout;
	[NSURLConnection sendAsynchronousRequest:r queue:[NSOperationQueue mainQueue]
		completionHandler:^(NSURLResponse *resp, NSData *data, NSError *error) {
			if(run != self.run) return;
			NSString *page = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
			if(!page) { [self fail:[NSString stringWithFormat:@"page: %@", error.localizedDescription] run:run]; return; }
			NSString *cfg = [self match:@"ytcfg\\.set\\((\\{.+?\\})\\);" in:page];
			NSString *atn = [self match:@"window\\.ytAtN\\(\\s*(\\{[\\s\\S]*?\\})\\s*\\)" in:page];
			if(!cfg || !atn) { [self fail:@"page has no ytcfg or challenge" run:run]; return; }
			NSString *cfgJSON = [self js:[NSString stringWithFormat:@"JSON.stringify(%@)", cfg]];
			NSDictionary *ytcfg = cfgJSON.length ? [NSJSONSerialization JSONObjectWithData:[cfgJSON dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
			NSString *atnJSON = [self js:[NSString stringWithFormat:@"(%@).R", atn]];
			NSDictionary *at = atnJSON.length ? [NSJSONSerialization JSONObjectWithData:[atnJSON dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
			NSDictionary *bg = [at isKindOfClass:[NSDictionary class]] ? at[@"bgChallenge"] : nil;
			NSString *vmURL = bg[@"interpreterUrl"][@"privateDoNotAccessOrElseTrustedResourceUrlWrappedValue"];
			NSDictionary *client = ytcfg[@"INNERTUBE_CONTEXT"][@"client"];
			if(![client isKindOfClass:[NSDictionary class]] || !vmURL || !bg[@"program"] || !bg[@"globalName"] || !at[@"challenge"])
			{
				[self fail:@"could not read ytcfg or the challenge" run:run];
				return;
			}
			self.webClient = client;
			self.webClientID = ytcfg[@"INNERTUBE_CONTEXT_CLIENT_NAME"];
			LogLine(@"botguard: page as %@ %@", client[@"clientName"], client[@"clientVersion"]);
			[self js:[NSString stringWithFormat:@"window.yt = { config_: %@ };", cfgJSON]];
			[self fetchVM:[vmURL hasPrefix:@"//"] ? [@"https:" stringByAppendingString:vmURL] : vmURL
				program:bg[@"program"] globalName:bg[@"globalName"] challenge:at[@"challenge"] run:run];
		}];
}

- (NSString *)match:(NSString *)pattern in:(NSString *)text
{
	NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionDotMatchesLineSeparators error:nil];
	NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
	return m ? [text substringWithRange:[m rangeAtIndex:1]] : nil;
}

// 2. The interpreter, then the challenge program in it.
- (void)fetchVM:(NSString *)url program:(NSString *)program globalName:(NSString *)globalName challenge:(NSString *)challenge run:(int)run
{
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
	r.timeoutInterval = kStepTimeout;
	[NSURLConnection sendAsynchronousRequest:r queue:[NSOperationQueue mainQueue]
		completionHandler:^(NSURLResponse *resp, NSData *data, NSError *error) {
			if(run != self.run) return;
			NSString *script = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
			if(!script.length) { [self fail:[NSString stringWithFormat:@"interpreter: %@", error.localizedDescription] run:run]; return; }
			__weak BotGuard *weakSelf = self;
			self.onStatus = ^(NSString *status) {
				if([status isEqualToString:@"vmReady"]) [weakSelf snapshot:run];
			};
			[self js:script];
			[self js:[NSString stringWithFormat:@"runBotguardChallenge(%@, %@, %@)", literal(program), literal(globalName), literal(challenge)]];
		}];
}

// 3. The snapshot, traded for an integrity token.
- (void)snapshot:(int)run
{
	__weak BotGuard *weakSelf = self;
	self.onResponse = ^(NSString *response) { [weakSelf integrity:response run:run]; };
	[self js:@"createPOSignalOutput();"];
}

- (void)integrity:(NSString *)botguardResponse run:(int)run
{
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.youtube.com/api/jnn/v1/GenerateIT?noauth=1"]];
	r.HTTPMethod = @"POST";
	r.timeoutInterval = kStepTimeout;
	r.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"request_key": kRequestKey, @"botguard_response": botguardResponse} options:0 error:nil];
	[r setValue:@"application/json" forHTTPHeaderField:@"content-type"];
	[r setValue:kJnnKey forHTTPHeaderField:@"x-goog-api-key"];
	[r setValue:@"grpc-web-javascript/0.1" forHTTPHeaderField:@"x-user-agent"];
	[r setValue:[self js:@"navigator.userAgent"] forHTTPHeaderField:@"OV-User-Agent"];
	[NSURLConnection sendAsynchronousRequest:r queue:[NSOperationQueue mainQueue]
		completionHandler:^(NSURLResponse *resp, NSData *data, NSError *error) {
			if(run != self.run) return;
			id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
			// Either {integrityToken, estimatedTtlSecs, ...} or [token, ttl, refreshThreshold, fallback].
			NSString *token = nil; NSNumber *ttl = nil;
			if([json isKindOfClass:[NSDictionary class]]) { token = json[@"integrityToken"]; ttl = json[@"estimatedTtlSecs"]; }
			else if([json isKindOfClass:[NSArray class]] && [json count] > 1) { token = json[0]; ttl = json[1]; }
			if(![token isKindOfClass:[NSString class]] || !token.length)
			{
				NSString *body = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : error.localizedDescription;
				[self fail:[NSString stringWithFormat:@"no integrity token: %@", [body substringToIndex:MIN(body.length, 200)]] run:run];
				return;
			}
			double secs = [ttl isKindOfClass:[NSNumber class]] || [ttl isKindOfClass:[NSString class]] ? [(id)ttl doubleValue] : 0;
			self.expires = [NSDate dateWithTimeIntervalSinceNow:secs > 0 ? secs * 0.8 : 3600];
			__weak BotGuard *weakSelf = self;
			self.onStatus = ^(NSString *status) {
				if(![status isEqualToString:@"poReady"] || run != weakSelf.run) return;
				weakSelf.starting = NO;
				weakSelf.ready = YES;
				LogLine(@"botguard: ready (integrity token for %.0f s)", secs);
				[weakSelf flush];
			};
			[self js:[NSString stringWithFormat:@"processIntegrityToken(%@);", literal(token)]];
		}];
}

- (void)poTokenFor:(NSString *)videoID wait:(NSTimeInterval)wait done:(void (^)(NSString *token))done
{
	if(self.ready && [self.expires timeIntervalSinceNow] < 0) [self prepare];   // the integrity token ran out
	if(self.ready)
	{
		NSString *t = [self js:[NSString stringWithFormat:@"mintPOToken(%@)", literal(videoID)]];
		done(t.length ? t : nil);
		return;
	}
	if(!self.starting) [self prepare];
	__block BOOL answered = NO;
	void (^answer)(void) = ^{
		if(answered) return;
		answered = YES;
		if(!self.ready) { done(nil); return; }
		NSString *t = [self js:[NSString stringWithFormat:@"mintPOToken(%@)", literal(videoID)]];
		done(t.length ? t : nil);
	};
	[self.waiting addObject:answer];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), answer);
}

- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request navigationType:(UIWebViewNavigationType)type
{
	NSString *url = request.URL.absoluteString;
	if([url hasPrefix:@"status://"])
	{
		NSString *status = [[url substringFromIndex:9] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
		if(self.onStatus) self.onStatus(status);
		return NO;
	}
	if([url hasPrefix:@"botguard-response://"])
	{
		NSString *response = [[url substringFromIndex:20] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
		if(self.onResponse) self.onResponse(response);
		return NO;
	}
	if([url hasPrefix:@"jslog://"])
	{
		LogLine(@"botguard js: %@", [[url substringFromIndex:8] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding]);
		return NO;
	}
	return YES;
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error
{
	if(error.code != NSURLErrorCancelled) LogLine(@"botguard: page error %@", error.localizedDescription);
}

@end
