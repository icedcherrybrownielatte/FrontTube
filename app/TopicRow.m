#import "TopicRow.h"
#import "Style.h"

// Measures (measure_2017_topics and measure_2017_topics2: the October 2017 build signed in with
// the TV's account, runs "home,up,right,wait,down" and "home,up,right x6,up"; app-prod.css):
//   tiles (div.topic-tile) 309.59x67.19 at y 192, the first at x 192, each 318.48 further; background #505050,
//   title Roboto 31.2px #b9b9b9 centred in a 308.88x62.39 box 4.8 below the tile's top;
//   selected: background #e12c26, title white, and a pointer under it: a triangle 32x19 at (tile x + 138.8, 258.95),
//   #e12c26, white when the tile also has the focus;
//   focused: shadow 0 4px 10px 8px rgba(0,0,0,.4), and a 0.2em (6.24) white outline round the title's box;
//   the row scrolls so the focused tile is at x 865.2, no further than the first tile at 192 or the last tile's right
//   edge at 1800; it jumps there (no animation in the frames, anim_4_right) and so do the colours.
// Titles longer than 15 characters get a 25.8em tile in the client; none of this port's topics are that long.
static const CGFloat kTileY = 192, kFirstX = 192, kPitch = 318.48, kTileW = 309.59, kTileH = 67.19;
static const CGFloat kFocusX = 865.2, kRightEnd = 1800, kOutline = 6.24;

@implementation TopicRow {
	UIView *_content;
	NSArray *_tiles, *_labels;
	UIView *_outline;
	CAShapeLayer *_pointer;
}

- (instancetype)initWithTitles:(NSArray *)titles
{
	if(!(self = [super initWithFrame:CGRectMake(0, 0, 1920, 300)])) return nil;
	self.userInteractionEnabled = NO;
	_content = [[UIView alloc] initWithFrame:self.bounds];
	[self addSubview:_content];
	NSMutableArray *tiles = [NSMutableArray array], *labels = [NSMutableArray array];
	for(NSUInteger i = 0; i < titles.count; i++)
	{
		UIView *t = [[UIView alloc] initWithFrame:CGRectMake(kFirstX + kPitch * i, kTileY, kTileW, kTileH)];
		t.layer.shadowColor = [UIColor blackColor].CGColor;
		t.layer.shadowOffset = CGSizeMake(0, 4);
		t.layer.shadowRadius = 10;
		t.layer.shadowPath = [UIBezierPath bezierPathWithRect:CGRectInset(t.bounds, -8, -8)].CGPath;   // 8px spread
		UILabel *l = MakeLabel(CGRectMake(0, 4.8, 308.88, 62.39), Roboto(31.2), nil, titles[i]);
		l.textAlignment = NSTextAlignmentCenter;
		[t addSubview:l];
		[_content addSubview:t];
		[tiles addObject:t];
		[labels addObject:l];
	}
	_tiles = tiles;
	_labels = labels;
	_outline = [[UIView alloc] init];
	_outline.layer.borderColor = [UIColor whiteColor].CGColor;
	_outline.layer.borderWidth = kOutline;
	[_content addSubview:_outline];
	_pointer = [CAShapeLayer layer];
	UIBezierPath *p = [UIBezierPath bezierPath];
	[p moveToPoint:CGPointZero];
	[p addLineToPoint:CGPointMake(32, 0)];
	[p addLineToPoint:CGPointMake(16, 19)];
	[p closePath];
	_pointer.path = p.CGPath;
	[_content.layer addSublayer:_pointer];
	[self draw];
	return self;
}

- (void)draw
{
	[CATransaction begin];
	[CATransaction setDisableActions:YES];   // the client changes them at once
	for(NSInteger i = 0; i < (NSInteger)_tiles.count; i++)
	{
		BOOL selected = i == _selected;
		UIView *t = _tiles[i];
		t.backgroundColor = selected ? RGB(225, 44, 38) : RGB(80, 80, 80);
		((UILabel *)_labels[i]).textColor = selected ? [UIColor whiteColor] : RGB(185, 185, 185);
		t.layer.shadowOpacity = selected && _hasFocus ? 0.4 : 0;
	}
	UIView *sel = _tiles[_selected];
	_outline.hidden = !_hasFocus;
	_outline.frame = CGRectInset(CGRectMake(sel.frame.origin.x, kTileY + 4.8, 308.88, 62.39), -kOutline, -kOutline);
	_pointer.frame = CGRectMake(sel.frame.origin.x + 138.8, 258.95, 32, 19);
	_pointer.fillColor = (_hasFocus ? [UIColor whiteColor] : RGB(225, 44, 38)).CGColor;
	// Scroll: the selected (focused) tile at kFocusX, within the row's ends.
	CGFloat x = kFirstX + kPitch * _selected, last = kFirstX + kPitch * (_tiles.count - 1) + kTileW;
	CGFloat offset = MIN(0, MAX(kRightEnd - last, kFocusX - x));
	_content.frame = CGRectMake(offset, 0, _content.frame.size.width, _content.frame.size.height);
	[CATransaction commit];
}

- (void)setSelected:(NSInteger)selected
{
	_selected = MAX(0, MIN((NSInteger)_tiles.count - 1, selected));
	[self draw];
}

- (void)setHasFocus:(BOOL)hasFocus
{
	_hasFocus = hasFocus;
	[self draw];
}

- (BOOL)moveBy:(NSInteger)step
{
	NSInteger to = _selected + step;
	if(to < 0 || to >= (NSInteger)_tiles.count) return NO;
	self.selected = to;
	return YES;
}
@end
