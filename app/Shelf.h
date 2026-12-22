// Shelf: a titled row of video tiles (the client's div.shelf), 1920x576: title at (192, 0), tiles from (192, 84),
// 486 apart. October 2017 look: a white highlighter slides behind the focused tile, and once the focused tile
// would pass x 732 the row scrolls to keep it centred there (see Shelf.m for the measures).
#import <UIKit/UIKit.h>
#import "YTData.h"

@interface Shelf : UIView
- (instancetype)initWithTitle:(NSString *)title videos:(NSArray *)videos;
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSArray *videos;
@property (nonatomic, readonly) NSInteger column;   // the tile focused in this row (kept when the row is left)
@property (nonatomic) BOOL active;                   // the row has the focus: title white, highlighter on the column's tile
- (BOOL)moveBy:(NSInteger)step;                      // NO at either end
- (CGFloat)focusedTileX;                             // its left edge on screen
// Tiles exist only for rows near the focused one (memory: 512 MB, no swap): YES builds them, NO drops them.
@property (nonatomic) BOOL live;
// The row's next page (YTShelf continuation and endpoint): asked for when the focus comes near the row's end, and its
// videos added to the row, as the 2018 client's rows grew. nil: the row ends here.
- (void)setContinuation:(NSString *)token endpoint:(NSString *)endpoint;
@end
