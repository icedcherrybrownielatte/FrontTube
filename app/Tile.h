// Tile: one video in a shelf (the client's div.tile.video-tile), 456x492: thumbnail 456x246 with the length badge,
// then title, channel, views and age. Focused (October 2017 look), the title turns black on the shelf's white
// highlighter, which slides behind the tile (Shelf.m).
#import <UIKit/UIKit.h>
#import "YTData.h"

#define kTileWidth 456.0
#define kTilePitch 486.0    // tile left edges in a row
#define kThumbHeight 246.0

@interface Tile : UIView
- (instancetype)initWithVideo:(YTVideo *)video x:(CGFloat)x;
@property (nonatomic, readonly) YTVideo *video;
- (void)setFocused:(BOOL)focused animated:(BOOL)animated;
@end
