// Pivot: the watch page's suggestions (the October 2017 client's div.pivot-shelf-list with one pivot-shelf of
// pivot-video-tiles). It covers the whole page; the player moves it between three states.
#import <UIKit/UIKit.h>
#import "YTData.h"

typedef NS_ENUM(int, PivotState) {
	PivotHidden,    // controls hidden
	PivotPeek,      // controls shown: the row half see-through under the buttons
	PivotFocused,   // Down from the buttons: the row moved up, highlighted tile, its title above
	PivotPostPlay,  // under the end screen (EndScreen): the row where focused puts it, half see-through, its gradient behind
};

@interface Pivot : UIView
@property (nonatomic, copy) NSArray *videos;   // YTVideo; set once
@property (nonatomic, readonly) YTVideo *selectedVideo;
- (void)setState:(PivotState)state animated:(BOOL)animated;
- (void)moveBy:(int)step;
@end
