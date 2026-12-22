// SeekPreview: the frames over the progress bar while seeking on it (the 2018 client's storyboard thumbnails): the
// frame at the seek time, larger and framed, with the storyboard's three frames before and after it, and the time
// above. Covers the page (1920x1080); the player shows it on Left/Right on the bar and hides it with the controls.
#import <UIKit/UIKit.h>

@interface SeekPreview : UIView
- (instancetype)initWithVideoID:(NSString *)videoID;   // asks for the storyboard; shows nothing without one
- (void)showAt:(double)seconds length:(double)length;
- (void)hide;
@end
