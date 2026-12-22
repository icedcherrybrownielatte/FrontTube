// SabrStream: YouTube's current streaming protocol (SABR / server-ABR), ported from TubeReplacer for the Apple TV.
// A plain range GET of a googlevideo url now 403s past the first chunk; instead the client POSTs a protobuf
// (VideoPlaybackAbrRequest) to serverAbrStreamingUrl and the server streams back UMP-framed fMP4 segments, choosing
// the format itself. This object drives that exchange, transmuxes each fMP4 segment to MPEG-TS (TRSabrMedia), and
// serves the result as local HLS (SabrServer) so iOS 8's AVPlayer — which cannot fetch googlevideo directly — plays
// http://127.0.0.1:<port>/master.m3u8.
#import <Foundation/Foundation.h>
#import "TRSabrMedia.h"
#import "TRAdaptiveFormat.h"

typedef NS_ENUM(NSInteger, SabrBufferingType) { SabrBufferingNormal = 0, SabrBufferingFastTrack };

@interface SabrStream : NSObject
// formats: TRAdaptiveFormat list (avc1 video + mp4a audio) from the /player response.
// client: the innertube client the /player answer came from, for SABR's StreamerContext (it must match):
// @{@"id": @(client number), @"version", optionally @"osName", @"osVersion", @"sdk"}. poToken: a BotGuard poToken
// (base64url) bound to the video id, or nil for the cold-start one. Without a real poToken YouTube answers with
// StreamProtectionStatus 3 and stops sending media about a minute into the video.
- (instancetype)initWithStreamURL:(NSString *)streamURL ustreamConfig:(NSString *)ustreamConfig
                          formats:(NSArray *)formats videoID:(NSString *)videoID
                           client:(NSDictionary *)client poToken:(NSString *)poToken;
- (void)start;                        // begins the first request + starts the local HTTP server
- (NSURL *)localURL;                  // http://127.0.0.1:<port>/master.m3u8, valid after start
- (NSString *)createHLSRootManifest;  // master.m3u8 body (served by SabrServer)
- (void)handleBufferingWithCurrentSegment:(uint16_t)segmentIdx mediaType:(TRSabrMediaType)mediaType;
- (void)fetchSegment:(int)seg of:(TRSabrMedia *)m;   // asks YouTube for one missing segment (SABR number, from 1)
- (void)declareStreamBad;

@property (nonatomic, strong) TRSabrMedia *videoStream;
@property (nonatomic, strong) TRSabrMedia *audioStream;
@property (nonatomic, assign) BOOL isStreamReady;
@property (nonatomic, assign) BOOL isStreamBad;
// Called when the stream cannot continue (so the player can show an error). Optional.
@property (nonatomic, copy) void (^onFailure)(void);
@end
