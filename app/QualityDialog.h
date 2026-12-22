// QualityDialog: the February 2018 client's "Video quality" dialog (17499bfb, qualityDialog, behind its
// enable_quality_selector flag), opened from the Quality button of the player's second row.
#import <UIKit/UIKit.h>
#import "Remote.h"

@interface QualityDialog : UIView
// heights: the video's heights, highest first. chosen: the current choice, 0 for Auto. playing: the height on the
// screen, shown as "Auto (720p)".
- (instancetype)initWithHeights:(NSArray *)heights chosen:(int)chosen playing:(int)playing;
// Called once: a height (0 for Auto), or -1 when Menu closed the dialog without a choice.
@property (nonatomic, copy) void (^onClose)(int height);
- (void)press:(RemoteButton)button released:(BOOL)released;
@end
