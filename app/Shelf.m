#import "Shelf.h"
#import "Tile.h"
#import "Style.h"

// October 2017 build 24139dc7 (measure_2017/state_*_right.json, anim_*_right.json; its browse-list config
// "defaultItemSize:19, duration:150, ease:linear, leftPadding:8, rightPadding:2, size:80, spacing:1.25" in em of 24px):
//   the row does not scroll while the focused tile's left edge is at most 732 (the tile centred: (1920 - 456) / 2);
//   further right it scrolls to keep it at 732, over 0.15 s linear; at the end the last tile stops 48 (rightPadding)
//   from the right edge (from the config, not measured: the measured rows never reached their end);
//   the highlighter (div.browse-highlighter): white, 456x488 at the focused tile's left edge, 4 below the tile's top,
//   box-shadow 0 0 60px rgba(153,153,153,.3), behind the tiles; "transition: -webkit-transform 0.15s linear" (it
//   slides to the new tile); shown (opacity 1) only in the focused row, without a transition.
static const CGFloat kLeft = 192;
static const CGFloat kCentred = (1920 - kTileWidth) / 2;   // 732
static const CGFloat kLastRight = 1920 - 48 - kTileWidth;  // 1416: the last tile's left edge once scrolled to the end
static const NSTimeInterval kSlide = 0.15;
// The next page is asked for when the focus is this many tiles from the row's end. The 2018 list took a
// continuationThreshold this port could not read out of the minified script; estimated. Rows stop growing at
// kMostVideos (memory: only the tiles near the focus exist, but every video's data is kept).
static const NSInteger kNearEnd = 4, kMostVideos = 300;

@implementation Shelf {
	UILabel *_titleLabel;
	UIView *_row;      // the tiles; scrolled through its bounds
	NSMutableArray *_tiles;   // Tile or NSNull, one per video
	CGFloat _offset;
	UIView *_highlighter;
	NSString *_continuation, *_endpoint;
	BOOL _loading;
	int _samePages;   // pages in a row that brought nothing new
}

- (instancetype)initWithTitle:(NSString *)title videos:(NSArray *)videos
{
	if(!(self = [super initWithFrame:CGRectMake(0, 0, 1920, 576)])) return nil;
	_title = [title copy];
	_videos = [videos copy];
	// Shelf title: Roboto 38.4px at (192, 0), 46 high; white in the focused row, rgb(153,153,153) in the others.
	_titleLabel = MakeLabel(CGRectMake(kLeft, 0, 1500, 46), Roboto(38.4), RGB(153, 153, 153), title);
	[self addSubview:_titleLabel];
	_highlighter = [[UIView alloc] initWithFrame:CGRectMake(kLeft, 84 + 4, kTileWidth, 488)];
	_highlighter.backgroundColor = [UIColor whiteColor];
	_highlighter.layer.shadowColor = RGB(153, 153, 153).CGColor;
	_highlighter.layer.shadowOpacity = 0.3;
	_highlighter.layer.shadowRadius = 30;   // a CSS blur length is about twice Core Animation's radius
	_highlighter.layer.shadowOffset = CGSizeZero;
	_highlighter.layer.shadowPath = [UIBezierPath bezierPathWithRect:_highlighter.bounds].CGPath;
	_highlighter.hidden = YES;
	[self addSubview:_highlighter];
	_row = [[UIView alloc] initWithFrame:CGRectMake(0, 84, 1920, 504)];
	[self addSubview:_row];
	return self;
}

- (void)setLive:(BOOL)live
{
	if(live == _live) return;
	_live = live;
	if(!live)
	{
		for(UIView *t in _row.subviews) [t removeFromSuperview];
		_tiles = nil;
		return;
	}
	_tiles = [NSMutableArray array];
	for(NSUInteger i = 0; i < _videos.count; i++) [_tiles addObject:[NSNull null]];
	[self buildVisible];
	if(_active) [[self tileAt:_column] setFocused:YES animated:NO];
}

// Tiles from one left of the screen to one right of it: the others are made when the row scrolls to them.
- (void)buildVisible
{
	if(!_live) return;
	NSInteger first = MAX(0, (NSInteger)floor((_offset - kLeft) / kTilePitch) - 1);
	NSInteger last = MIN((NSInteger)_videos.count - 1, (NSInteger)ceil((_offset + 1920) / kTilePitch) + 1);
	for(NSInteger i = first; i <= last; i++) [self tileAt:i];
}

- (Tile *)tileAt:(NSInteger)i
{
	if(!_live || i < 0 || i >= (NSInteger)_tiles.count) return nil;
	if(_tiles[i] != [NSNull null]) return _tiles[i];
	Tile *t = [[Tile alloc] initWithVideo:_videos[i] x:kLeft + i * kTilePitch];
	_tiles[i] = t;
	[_row addSubview:t];
	return t;
}

- (void)setActive:(BOOL)focused
{
	_active = focused;
	_titleLabel.textColor = focused ? [UIColor whiteColor] : RGB(153, 153, 153);
	[[self tileAt:_column] setFocused:focused animated:YES];
	[self placeHighlighterAnimated:NO];
	_highlighter.hidden = !focused;
}

- (void)placeHighlighterAnimated:(BOOL)animated
{
	CGRect f = _highlighter.frame;
	f.origin.x = self.focusedTileX;
	if(!animated) { _highlighter.frame = f; return; }
	[UIView animateWithDuration:kSlide delay:0 options:UIViewAnimationOptionCurveLinear | UIViewAnimationOptionBeginFromCurrentState
		animations:^{ _highlighter.frame = f; } completion:nil];
}

- (CGFloat)focusedTileX { return kLeft + _column * kTilePitch - _offset; }

- (void)scrollToColumnAnimated:(BOOL)animated
{
	CGFloat x = kLeft + _column * kTilePitch;   // left edge without scrolling
	CGFloat end = MAX(0, kLeft + ((NSInteger)_videos.count - 1) * kTilePitch - kLastRight);
	_offset = MIN(MAX(0, x - kCentred), end);
	[self buildVisible];
	CGRect b = _row.bounds;
	b.origin.x = _offset;
	if(!animated) { _row.bounds = b; return; }
	[UIView animateWithDuration:kSlide delay:0 options:UIViewAnimationOptionCurveLinear | UIViewAnimationOptionBeginFromCurrentState
		animations:^{ _row.bounds = b; } completion:nil];
}

- (void)setColumn:(NSInteger)column animated:(BOOL)animated
{
	column = MAX(0, MIN(column, (NSInteger)_videos.count - 1));
	if(_active) [[self tileAt:_column] setFocused:NO animated:animated];
	_column = column;
	[self scrollToColumnAnimated:animated];
	if(_active)
	{
		[self placeHighlighterAnimated:animated];
		[[self tileAt:_column] setFocused:YES animated:animated];
	}
}

- (BOOL)moveBy:(NSInteger)step
{
	NSInteger to = _column + step;
	if(to < 0 || to >= (NSInteger)_videos.count) return NO;
	[self setColumn:to animated:YES];
	[self loadMoreIfNearEnd];
	return YES;
}

- (void)setContinuation:(NSString *)token endpoint:(NSString *)endpoint
{
	_continuation = [token copy];
	_endpoint = [endpoint copy];
}

- (void)loadMoreIfNearEnd
{
	if(!_continuation || _loading || _column < (NSInteger)_videos.count - kNearEnd || _videos.count >= kMostVideos) return;
	_loading = YES;
	__weak Shelf *weakSelf = self;
	YTMoreVideos(_endpoint, _continuation, ^(NSArray *videos, NSString *next) { [weakSelf addVideos:videos next:next]; });
}

// A page of the row: the videos it does not have yet, at its end. A failed page (none) ends the row.
- (void)addVideos:(NSArray *)videos next:(NSString *)next
{
	_loading = NO;
	_continuation = videos.count ? [next copy] : nil;
	NSMutableSet *have = [NSMutableSet set];
	for(YTVideo *v in _videos) [have addObject:v.videoID];
	NSMutableArray *all = [_videos mutableCopy];
	for(YTVideo *v in videos) if(![have containsObject:v.videoID]) { [have addObject:v.videoID]; [all addObject:v]; }
	NSUInteger added = all.count - _videos.count;
	_videos = all;
	if(_live) for(NSUInteger i = 0; i < added; i++) [_tiles addObject:[NSNull null]];
	[self buildVisible];
	// A page of videos it had: on to the next, but not forever.
	_samePages = added ? 0 : _samePages + 1;
	if(!added && _samePages < 3) [self loadMoreIfNearEnd];
}

@end
