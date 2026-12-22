// Player: the watch page (the client's div#watch over div#player). It plays a video full screen with AVPlayer,
// shows the 2018 loading spinner until the picture starts, and the title card and transport controls on a press.
#import <UIKit/UIKit.h>
#import "Remote.h"

@class YTVideo;

@interface Player : UIView
- (instancetype)initWithFrame:(CGRect)frame video:(YTVideo *)video;
// A remote press, as Browse gets it. NO: the press leaves the watch page (Menu); the caller then calls stop.
- (BOOL)press:(RemoteButton)button released:(BOOL)released;
@property (nonatomic, copy) void (^onEnd)(void);   // the video played to its end
@property (nonatomic, copy) void (^onPlay)(YTVideo *video);   // a suggestion was chosen
- (void)stop;
@end
