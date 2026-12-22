// EndScreen: what the watch page shows at a video's end while autoplay is on (the 2018 client's watch-next end
// screen with its autoplay tile): the next video's tile, "Up next in N" counting down one second at a time, its title,
// channel and views. At 0 it calls onCountdownEnd; stopCountdown leaves "Up next" without the number (the 2018
// client stopped the countdown on any key). The player handles the keys.
#import <UIKit/UIKit.h>
#import "YTData.h"

@interface EndScreen : UIView
- (instancetype)initWithFrame:(CGRect)frame video:(YTVideo *)next countDown:(NSInteger)seconds;
@property (nonatomic, readonly) YTVideo *video;
@property (nonatomic, copy) void (^onCountdownEnd)(void);
@property (nonatomic) BOOL tileFocused;   // the autoplay tile's focused look (Down moves the focus to the suggestions)
- (void)stopCountdown;
@end
