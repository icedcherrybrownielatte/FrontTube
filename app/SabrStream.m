#import "SabrStream.h"
#import "SabrServer.h"
#import "YTAuth.h"
#import "Protobuf.h"
#import "TRUmpReader.h"
#import "TRUmpPart.h"
#import "Log.h"
#import <UIKit/UIKit.h>

// ---- UMP part ids (video_streaming/ump_part_id.proto) ----
enum { UMP_MEDIA_HEADER = 20, UMP_MEDIA = 21, UMP_MEDIA_END = 22,
       UMP_NEXT_REQUEST_POLICY = 35, UMP_SABR_REDIRECT = 43, UMP_SABR_ERROR = 44,
       UMP_STREAM_PROTECTION_STATUS = 58 };

// ---- minimal protobuf reader (LEB128) ----
static uint64_t pbVarint(const uint8_t *b, size_t n, size_t *o)
{
	uint64_t v = 0; int shift = 0;
	while(*o < n && shift < 64)
	{
		uint8_t c = b[(*o)++];
		v |= (uint64_t)(c & 0x7F) << shift;
		if(!(c & 0x80)) return v;
		shift += 7;
	}
	return v;
}
// Parse one message into field# -> last value (NSNumber for varint, NSData for length-delimited). Enough for the
// single-valued response fields SABR sends us; repeated/packed fields are not needed here.
static NSDictionary *pbParse(NSData *data)
{
	const uint8_t *b = data.bytes; size_t n = data.length, o = 0;
	NSMutableDictionary *m = [NSMutableDictionary dictionary];
	while(o < n)
	{
		uint64_t key = pbVarint(b, n, &o);
		uint32_t f = (uint32_t)(key >> 3), wt = key & 7;
		if(wt == 0) { uint64_t v = pbVarint(b, n, &o); m[@(f)] = @(v); }
		else if(wt == 2) { uint64_t l = pbVarint(b, n, &o); if(o + l > n) break; m[@(f)] = [data subdataWithRange:NSMakeRange(o, (NSUInteger)l)]; o += (size_t)l; }
		else if(wt == 1) { if(o + 8 > n) break; o += 8; }
		else if(wt == 5) { if(o + 4 > n) break; o += 4; }
		else break;
	}
	return m;
}

@interface SabrStream ()
@property (nonatomic, strong) NSString *decipheredStreamURL;
@property (nonatomic, strong) NSData *ustreamConfig;
@property (nonatomic, strong) NSString *videoID;
@property (nonatomic, strong) NSData *coldstart;
@property (nonatomic, strong) NSData *playbackCookie;   // raw bytes, echoed back
@property (nonatomic, strong) NSDictionary *formats;    // @(itag) -> TRAdaptiveFormat
@property (nonatomic, assign) BOOL requestingNormal;
@property (nonatomic, assign) BOOL requestingFastTrack;
@property (nonatomic, assign) int requestNumber;
@property (nonatomic, assign) int bandwidthEstimate;
@property (nonatomic, strong) NSDate *playbackStartAt;
@property (nonatomic, strong) SabrServer *server;
@property (nonatomic, strong) NSDictionary *client;
@property (nonatomic, strong) NSData *poToken;
@property (nonatomic, assign) int protection;   // the last StreamProtectionStatus, to log each change
@end

// ustreamerConfig arrives base64url in the player response.
static NSData *decodeUstream(NSString *config)
{
	NSString *b64 = [[config stringByReplacingOccurrencesOfString:@"-" withString:@"+"]
	                         stringByReplacingOccurrencesOfString:@"_" withString:@"/"];
	return b64 ? [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters] : nil;
}

@implementation SabrStream

- (instancetype)initWithStreamURL:(NSString *)streamURL ustreamConfig:(NSString *)ustreamConfig
                          formats:(NSArray *)formats videoID:(NSString *)videoID
                           client:(NSDictionary *)client poToken:(NSString *)poToken
{
	if(!(self = [super init])) return nil;
	NSString *deciphered = [[YTAuth shared] decipherURL:streamURL];
	self.decipheredStreamURL = deciphered ?: streamURL;

	self.ustreamConfig = decodeUstream(ustreamConfig);
	self.client = client;
	if(poToken.length) self.poToken = decodeUstream(poToken);   // base64url too

	NSMutableDictionary *fd = [NSMutableDictionary dictionary];
	for(TRAdaptiveFormat *f in formats) fd[@(f.itag)] = f;
	self.formats = fd;
	self.videoID = videoID;
	return self;
}

- (void)start
{
	self.playbackStartAt = [NSDate date];
	self.videoStream = [[TRSabrMedia alloc] init];
	self.audioStream = [[TRSabrMedia alloc] init];
	self.coldstart = [[NSData alloc] initWithBase64EncodedString:
		[[[YTAuth coldStartTokenForVideo:self.videoID] stringByReplacingOccurrencesOfString:@"-" withString:@"+"]
		                                               stringByReplacingOccurrencesOfString:@"_" withString:@"/"]
		options:NSDataBase64DecodingIgnoreUnknownCharacters];
	self.isStreamReady = YES;

	self.server = [[SabrServer alloc] initWithStream:self];
	[self.server start];

	[self requestAdditionalData:0 state:SabrBufferingFastTrack];
}

- (NSURL *)localURL
{
	return [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/master.m3u8", self.server.port]];
}

- (void)declareStreamBad
{
	if(self.isStreamBad) return;
	self.isStreamBad = YES;
	self.isStreamReady = NO;
	LogLine(@"sabr: stream unhealthy, giving up");
	[self.server stop];
	if(self.onFailure) dispatch_async(dispatch_get_main_queue(), self.onFailure);
}

#pragma mark - request

- (void)requestAdditionalData:(int)currentStreamTimeMS state:(SabrBufferingType)bufferingState
{
	// One thread for the request state (the local server asks from its connection threads).
	if(![NSThread isMainThread])
	{
		dispatch_async(dispatch_get_main_queue(), ^{ [self requestAdditionalData:currentStreamTimeMS state:bufferingState]; });
		return;
	}
	if(!self.isStreamReady) return;
	if(bufferingState == SabrBufferingNormal) { if(self.requestingNormal) return; self.requestingNormal = YES; }
	else { if(self.requestingFastTrack) return; self.requestingFastTrack = YES; }

	NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@&rn=%i", self.decipheredStreamURL, self.requestNumber]];
	NSData *body = [self buildRequestBody:currentStreamTimeMS];
	self.requestNumber += 1;

	// Per-request reassembly state: header id -> MediaHeader dict / accumulating NSMutableData.
	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	NSMutableDictionary *datas = [NSMutableDictionary dictionary];

	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
	req.HTTPMethod = @"POST";
	req.HTTPBody = body;
	[req setValue:@"application/x-protobuf" forHTTPHeaderField:@"content-type"];
	[req setValue:@"identity" forHTTPHeaderField:@"accept-encoding"];
	[req setValue:@"application/vnd.yt-ump" forHTTPHeaderField:@"accept"];
	req.timeoutInterval = 15.0;

	NSDate *started = [NSDate date];
	NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
	cfg.URLCache = nil;
	NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg delegate:nil delegateQueue:[NSOperationQueue mainQueue]];
	__weak SabrStream *weakSelf = self;
	[[session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
		SabrStream *s = weakSelf;
		if(!s || !s.isStreamReady) return;
		NSInteger code = [resp isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
		if(error || code < 200 || code >= 400 || !data.length)
		{
			LogLine(@"sabr: request %i -> HTTP %ld %@", s.requestNumber - 1, (long)code, error ?: @"");
			[s finishRequest:bufferingState]; return;
		}
		// Whole body is in hand (iOS 8 has no incremental streaming body here); UMP framing is self-delimiting.
		[TRUmpReader read:data handlePartWith:^(TRUmpPart *part) {
			[s handlePart:part headers:headers datas:datas];
		}];
		NSTimeInterval dt = -[started timeIntervalSinceNow];
		if(dt > 0) s.bandwidthEstimate = (int)floor((double)data.length / dt);
		[s finishRequest:bufferingState];
	}] resume];
}

- (void)finishRequest:(SabrBufferingType)bufferingState
{
	if(bufferingState == SabrBufferingFastTrack) self.requestingFastTrack = NO;
	else self.requestingNormal = NO;
	if(!self.isStreamReady) return;

	BOOL ready = self.videoStream.isReadyForPlayback && self.audioStream.isReadyForPlayback;
	if(!ready)
	{
		if(self.requestNumber > 10) { LogLine(@"sabr: >10 requests, no init (v=%d a=%d, vtag=%d atag=%d)", self.videoStream.isReadyForPlayback, self.audioStream.isReadyForPlayback, self.videoStream.itag, self.audioStream.itag); [self declareStreamBad]; }
		else
		{
			LogLine(@"sabr: not ready v=%d a=%d (rn=%i)", self.videoStream.isReadyForPlayback, self.audioStream.isReadyForPlayback, self.requestNumber);
			// Small gap so a stream that returns empty fast does not fire 10 requests in a second.
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
				[self requestAdditionalData:0 state:SabrBufferingFastTrack];
			});
		}
	}
}

#pragma mark - request body (hand-rolled protobuf)

- (void)appendFormatIds:(ProtobufEncoder *)enc field:(uint32_t)field forAudio:(BOOL)audio
{
	// Once the server has chosen a format, only that one: the HLS playlists and the segments kept are of that itag.
	int chosen = audio ? self.audioStream.itag : self.videoStream.itag;
	for(TRAdaptiveFormat *f in self.formats.allValues)
	{
		BOOL isAudio = [f.mimeType hasPrefix:@"audio"];
		if(isAudio != audio || (chosen && (int)f.itag != chosen)) continue;
		long long lm = 0;
		[[NSScanner scannerWithString:f.lastModified ?: @""] scanLongLong:&lm];
		[enc writeMessageField:field usingBlock:^(ProtobufEncoder *fid) {
			[fid writeUInt32Field:1 value:f.itag];                  // itag
			if(lm) [fid writeUInt64Field:2 value:(uint64_t)lm];     // last_modified
			if(f.xtags.length) [fid writeStringField:3 string:f.xtags];
		}];
	}
}

- (NSData *)buildRequestBody:(int)currentStreamTimeMS
{
	ProtobufEncoder *req = [[ProtobufEncoder alloc] init];

	// field 1: ClientAbrState
	[req writeMessageField:1 usingBlock:^(ProtobufEncoder *st) {
		[st writeUInt32Field:18 value:640];   // client_viewport_width  (small -> SABR serves low res, easy on the A5)
		[st writeUInt32Field:19 value:360];   // client_viewport_height
		if(self.bandwidthEstimate > 0) [st writeUInt64Field:23 value:(uint64_t)self.bandwidthEstimate]; // bandwidth_estimate
		[st writeUInt64Field:28 value:(uint64_t)currentStreamTimeMS]; // player_time_ms
		[st writeUInt32Field:34 value:1];     // visibility
		union { float f; uint32_t u; } pr; pr.f = 1.0f;
		[st writeFixed32Field:35 value:pr.u]; // playback_rate (float)
		[st writeUInt64Field:36 value:(uint64_t)(-[self.playbackStartAt timeIntervalSinceNow] * 1000.0)]; // elapsed_wall_time_ms
		[st writeUInt32Field:40 value:0];     // enabled_track_types_bitfield (0 = audio+video)
		[st writeUInt32Field:46 value:1];     // drc_enabled
	}];

	// field 5: videoPlaybackUstreamerConfig
	if(self.ustreamConfig.length) [req writeBytesField:5 data:self.ustreamConfig];

	// fields 16/17: preferred audio/video format ids
	[self appendFormatIds:req field:16 forAudio:YES];
	[self appendFormatIds:req field:17 forAudio:NO];

	// field 19: StreamerContext
	[req writeMessageField:19 usingBlock:^(ProtobufEncoder *ctx) {
		NSDictionary *c = self.client;
		[ctx writeMessageField:1 usingBlock:^(ProtobufEncoder *ci) {   // ClientInfo (must match the /player client)
			[ci writeUInt32Field:16 value:[c[@"id"] unsignedIntValue]];                 // client_name
			[ci writeStringField:17 string:c[@"version"]];                              // client_version
			if(c[@"osName"]) [ci writeStringField:18 string:c[@"osName"]];              // os_name
			if(c[@"osVersion"]) [ci writeStringField:19 string:c[@"osVersion"]];        // os_version
			if(c[@"sdk"]) [ci writeUInt32Field:64 value:[c[@"sdk"] unsignedIntValue]];  // android_sdk_version
		}];
		NSData *po = self.poToken.length ? self.poToken : self.coldstart;
		if(po.length) [ctx writeBytesField:2 data:po];                 // po_token
		if(self.playbackCookie.length) [ctx writeBytesField:3 data:self.playbackCookie]; // playback_cookie
	}];

	return [req dataRepresentation];
}

#pragma mark - response parts

- (void)handlePart:(TRUmpPart *)part headers:(NSMutableDictionary *)headers datas:(NSMutableDictionary *)datas
{
	if(!self.isStreamReady) return;
	switch(part.type)
	{
		case UMP_STREAM_PROTECTION_STATUS:
		{
			// status 3 = YouTube wants a trusted poToken (no BotGuard one could be made, see BotGuard.h): it serves
			// about a minute of the video and then no more media. Logged once.
			NSNumber *status = pbParse(part.data)[@(1)];
			if([status intValue] != self.protection) LogLine(@"sabr: protection status %d (request %d)", self.protection = [status intValue], self.requestNumber - 1);
			break;
		}
		case UMP_NEXT_REQUEST_POLICY:
		{
			NSData *cookie = pbParse(part.data)[@(7)];
			if(cookie)
			{
				self.playbackCookie = cookie;
				NSDictionary *pc = pbParse(cookie);
				NSData *vf = pc[@(7)], *af = pc[@(8)];
				if(self.videoStream.itag == 0 && vf) { self.videoStream.itag = [pbParse(vf)[@(1)] intValue]; self.videoStream.mediaType = TRSabrMediaTypeVideo; }
				if(self.audioStream.itag == 0 && af) { self.audioStream.itag = [pbParse(af)[@(1)] intValue]; self.audioStream.mediaType = TRSabrMediaTypeAudio; }
			}
			break;
		}
		case UMP_SABR_REDIRECT:
		{
			NSData *u = pbParse(part.data)[@(1)];
			NSString *s = u ? [[NSString alloc] initWithData:u encoding:NSUTF8StringEncoding] : nil;
			if(s.length) self.decipheredStreamURL = s;
			break;
		}
		case UMP_SABR_ERROR:
			LogLine(@"sabr: server reported SABR error"); [self declareStreamBad]; break;
		case UMP_MEDIA_HEADER:
		{
			NSDictionary *mh = pbParse(part.data);
			int itag = [mh[@(3)] intValue];
			BOOL isInit = [mh[@(8)] intValue] != 0;
			// Assign the stream itags from the served segment's own itag (classified video/audio via the formats dict),
			// not only from NextRequestPolicy.playbackCookie: some videos deliver media before (or without) a cookie, and
			// then MediaEnd would never match videoStream/audioStream.itag (0) and init would never complete.
			if(itag != 0)
			{
				TRAdaptiveFormat *f = self.formats[@(itag)];
				if([f.mimeType hasPrefix:@"video"] && self.videoStream.itag == 0) { self.videoStream.itag = itag; self.videoStream.mediaType = TRSabrMediaTypeVideo; }
				else if([f.mimeType hasPrefix:@"audio"] && self.audioStream.itag == 0) { self.audioStream.itag = itag; self.audioStream.mediaType = TRSabrMediaTypeAudio; }
			}
			if(isInit && ((itag == self.videoStream.itag && self.videoStream.isReadyForPlayback) ||
			              (itag == self.audioStream.itag && self.audioStream.isReadyForPlayback))) break;
			NSNumber *hid = mh[@(1)];
			headers[hid] = mh;
			datas[hid] = [NSMutableData data];
			break;
		}
		case UMP_MEDIA:
		{
			if(part.data.length < 1) break;
			uint8_t hid = *(const uint8_t *)part.data.bytes;
			NSMutableData *acc = datas[@(hid)];
			if(acc) [acc appendData:[part.data subdataWithRange:NSMakeRange(1, part.data.length - 1)]];
			break;
		}
		case UMP_MEDIA_END:
		{
			if(part.data.length < 1) break;
			uint8_t hid = *(const uint8_t *)part.data.bytes;
			NSDictionary *mh = headers[@(hid)];
			NSMutableData *acc = datas[@(hid)];
			if(!mh || !acc) break;
			int itag = [mh[@(3)] intValue];
			BOOL isInit = [mh[@(8)] intValue] != 0;
			int seq = [mh[@(9)] intValue];
			TRSabrMedia *m = (itag == self.videoStream.itag) ? self.videoStream : (itag == self.audioStream.itag) ? self.audioStream : nil;
			if(m)
			{
				if(isInit) { if(!m.isReadyForPlayback) [m parseMP4Header:acc]; }
				else if(m.segmentData[@(seq)] == nil) [m addNewFMP4FragmentWithID:seq data:acc];
			}
			[headers removeObjectForKey:@(hid)];
			[datas removeObjectForKey:@(hid)];
			break;
		}
		default: break;
	}
}

#pragma mark - HLS root + buffering

- (NSString *)createHLSRootManifest
{
	return @"#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-INDEPENDENT-SEGMENTS\n"
	        "#EXT-X-MEDIA:GROUP-ID=\"audio\",NAME=\"Audio\",TYPE=AUDIO,DEFAULT=YES,AUTOSELECT=YES,URI=\"audio.m3u8\"\n"
	        "#EXT-X-STREAM-INF:BANDWIDTH=1000000,AUDIO=\"audio\"\nvideo.m3u8\n";
}

- (void)fetchSegment:(int)seg of:(TRSabrMedia *)m
{
	if(!self.isStreamReady) return;
	double at = 0;
	if(seg > 0 && seg <= (int)m.segmentIndexesCombined.count && m.timescale) at = [m.segmentIndexesCombined[seg - 1] doubleValue] / (double)m.timescale;
	[self requestAdditionalData:(int)(at * 1000) + 1 state:SabrBufferingFastTrack];
}

- (void)handleBufferingWithCurrentSegment:(uint16_t)segmentIdx mediaType:(TRSabrMediaType)mediaType
{
	if(!self.isStreamReady) return;
	TRSabrMedia *m = (mediaType == TRSabrMediaTypeVideo) ? self.videoStream : self.audioStream;
	if(segmentIdx >= m.segmentIndexes.count) return;

	double segStart = [m.segmentIndexesCombined[segmentIdx] doubleValue] / (double)m.timescale;
	double segEnd = segStart + [m.segmentIndexes[segmentIdx] doubleValue] / (double)m.timescale;

	// Drop cached segments far behind/ahead of the play head to bound RAM (512 MB, no swap).
	for(NSNumber *k in m.segmentData.allKeys)
	{
		int ki = [k intValue];
		if(ki - 1 < 0 || ki - 1 >= (int)m.segmentIndexesCombined.count) continue;
		double startIdx = [m.segmentIndexesCombined[ki - 1] doubleValue] / (double)m.timescale;
		double endIdx = startIdx + [m.segmentIndexes[ki - 1] doubleValue] / (double)m.timescale;
		if(ki == 1 || (ki - 1 >= segmentIdx && ki - 1 <= segmentIdx + 4)) continue;
		if(endIdx + 10 < segStart) [m.segmentData removeObjectForKey:k];
		else if(startIdx > segStart + 45) [m.segmentData removeObjectForKey:k];
	}

	// Ask for more when the next segments are not yet downloaded.
	if(m.segmentData[@(segmentIdx + 2)] == nil)
		[self requestAdditionalData:(int)(segEnd * 1000) state:SabrBufferingNormal];
	if(m.segmentData[@(segmentIdx + 1)] == nil)
		[self requestAdditionalData:(int)(segStart * 1000) state:SabrBufferingFastTrack];
}

@end
