// Search: the search page (the client's div#search): a text box, the on-screen keyboard, and the results as a
// shelf. Remote presses come from the browse screen; NO from press: means the press leaves the page (Left at the
// keyboard's left edge, Menu) and the browse screen handles it.
#import <UIKit/UIKit.h>
#import "Remote.h"

@class YTVideo;

@interface Search : UIView
- (BOOL)press:(RemoteButton)button;
- (void)reset;   // empty text, focus on A, no results
@property (nonatomic, copy) void (^onPlay)(YTVideo *video);   // Select on a result
@end
