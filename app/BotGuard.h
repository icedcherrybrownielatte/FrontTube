// BotGuard: real poTokens, so YouTube keeps streaming past the first minute. Without one, SABR answers with
// StreamProtectionStatus 3 and stops sending media about a minute into a video (seen 2026-12-07); the cold-start
// token (YTAuth) is not enough any more. Ported from TubeReplacer's challenge solver (common/challengesolver, GPL-3.0),
// itself a port of LuanRT/BgUtils:
//   1. www.youtube.com's page carries ytcfg (the web client's context) and the BotGuard challenge (window.ytAtN);
//   2. the challenge's interpreter script runs the challenge program in a hidden UIWebView (botguard.html);
//   3. its snapshot goes to /api/jnn/v1/GenerateIT for an integrity token (valid for hours);
//   4. with that, the page mints a poToken for any content binding (here the video id) in a few ms.
// The page answers as the client YouTube served it (MWEB for this app's user agent); /player and SABR must then be
// asked as that same client: see webClient.
#import <Foundation/Foundation.h>

@interface BotGuard : NSObject
+ (instancetype)shared;
// Start (or restart) the whole sequence. Call at launch; safe to call again.
- (void)prepare;
// A poToken (base64url) bound to videoID; waits up to `wait` s for BotGuard to be ready. nil if it could not be made.
// Called on the main thread; done on the main thread.
- (void)poTokenFor:(NSString *)videoID wait:(NSTimeInterval)wait done:(void (^)(NSString *token))done;
// ytcfg's INNERTUBE_CONTEXT client (clientName, clientVersion, visitorData, osName ...) of the page the tokens belong
// to, and its client number (INNERTUBE_CONTEXT_CLIENT_NAME). nil before the page was read.
@property (nonatomic, readonly) NSDictionary *webClient;
@property (nonatomic, readonly) NSNumber *webClientID;
@end
