// SabrServer: a minimal localhost HTTP/1.0 server that hands AVPlayer the HLS that SabrStream produces. TubeReplacer
// used cocoahttpserver; this is a small BSD-socket server instead, enough for one AVPlayer client on 127.0.0.1.
// Routes: /master.m3u8, /video.m3u8, /audio.m3u8, and /s<itag>-<index>.ts (transmuxed on demand). A request for a
// segment not yet downloaded blocks until SABR delivers it (or a timeout).
#import <Foundation/Foundation.h>
@class SabrStream;

@interface SabrServer : NSObject
- (instancetype)initWithStream:(SabrStream *)stream;
// No stream: serves this master playlist as /master.m3u8 and nothing else (the visionOS route, whose master from
// YouTube has to be trimmed for iOS 8; its renditions stay on googlevideo). The server then stands in for a SabrStream
// in Player: declareStreamBad stops it, onFailure is never called.
- (instancetype)initWithMaster:(NSString *)master;
// Read on the server thread for each /master.m3u8; Player replaces it to change the quality.
@property (atomic, copy) NSString *master;
- (void)declareStreamBad;
@property (nonatomic, copy) void (^onFailure)(void);
- (void)start;
- (void)stop;
@property (nonatomic, readonly) uint16_t port;
@end
