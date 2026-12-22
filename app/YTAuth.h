// YTAuth: the two YouTube anti-bot pieces SABR needs, trimmed from TubeReplacer's challenge solver.
//  - nsig: YouTube throttles a stream url unless its `n` query parameter is run through a per-player JS function.
//    The function changes when YouTube ships a new player, so it is fetched from preloading.dev (the same endpoint
//    TubeReplacer uses) and run in a hidden UIWebView, which iOS 8 still has.
//  - poToken: a "proof of origin" token. A full one needs BotGuard (a heavy JS VM); the cold-start variant is a
//    pure-C packet that YouTube accepts for playback, so that is all this does.
#import <Foundation/Foundation.h>

@interface YTAuth : NSObject
+ (instancetype)shared;
// Build the hidden webview and fetch the nsig JS. Call once at launch; safe to call again.
- (void)prepare;
// Decipher a stream url's `n` parameter. Returns the rewritten url, or the input unchanged if nsig is not ready
// (best effort: a throttled stream still often plays). Blocks briefly on the main thread.
- (NSString *)decipherURL:(NSString *)url;
// A cold-start poToken (base64), bound to the video id. Pure C, no webview.
+ (NSString *)coldStartTokenForVideo:(NSString *)videoID;
@property (nonatomic, readonly) BOOL ready;
@end
