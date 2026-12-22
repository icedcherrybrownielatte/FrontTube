#import "Pivot.h"
#import "Style.h"

// Measures, October 2017 build 24139dc7 signed in (measure_2017_related, run
// "home,enter,wait,down,down,wait,right,left,up,wait" with &track= on the pivot elements: state_3_down, state_4_down,
// state_6_right, anim_3_down, anim_4_down, anim_6_right, anim_8_up; app-prod.css). serve.py hands the old client
// today's suggestions in its pivot.pivot shape and, for measuring only, tells it the player is playing (the archived
// player script cannot play here, and the client fills the row only once it plays).
//   tiles (div.pivot-video-tile) 336x187.91, 359.52 apart; thumbnail (mqdefault) filling the width on black;
//   duration badge Roboto bold 24px white on rgba(0,0,0,.7), 12 padding, 53 high, its right edge on the tile's, its
//   top 137.52 below the tile's (the tile cuts its bottom);
//   the focused tile always at x 92.89: the row slides 0.2 s, cubic-bezier(0.4, 0, 0.2, 1);
//   controls shown (on the buttons or the bar): tiles at y 889.17, the row at opacity .5, no highlighter, no title;
//   it comes and goes with the controls: 240 lower and transparent when hidden, 0.25 s (transform and opacity, ease);
//   focused (Down from the buttons): tiles at y 677.98 (211.19 higher, 0.25 s ease), row opacity 1; the transport
//   controls and the title card fade out (0.25 s); behind the row a gradient transparent to black, 1920x732 at y 366;
//   the highlighter (div.pivot-sliding-highlighter) 355.19x204 at (83.3, 668.39): 12 white border, box-shadow
//   rgb(0,0,0) 1.992px 1.992px 18px 4.008px inset; above the row at y 613.19 the focused tile's title (Roboto 31.2px
//   white, 38 high, max 30em = 936 wide, ellipsis), then 13.14 apart "by <channel>" and the views (Roboto 24px
//   #e1e1e1, 29 high, at y 622.19).
// Not measured: whether the gradient and title fade (they switch at once here, as the CSS has no transition for them).
static const CGFloat kTileW = 336, kTileH = 187.91, kPitch = 359.52, kLeft = 92.89, kTileY = 677.98;
static const CGFloat kPeekDrop = 211.19, kHiddenDrop = 240;

static void animate(CALayer *layer, NSString *key, id to, double duration, CAMediaTimingFunction *timing)
{
	CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:key];
	a.fromValue = [layer.presentationLayer ?: layer valueForKeyPath:key];
	a.toValue = to;
	a.duration = duration;
	a.timingFunction = timing;
	[layer setValue:to forKeyPath:key];
	[layer addAnimation:a forKey:key];
}

static CAMediaTimingFunction *ease(void) { return [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionDefault]; }

@implementation Pivot {
	UIView *_back, *_row, *_strip, *_highlight;
	UILabel *_title, *_author, *_views;
	NSMutableArray *_tiles;   // UIView per video; thumbnails asked for as they come near
	int _focus;
	PivotState _state;
}

- (instancetype)initWithFrame:(CGRect)frame
{
	if(!(self = [super initWithFrame:frame])) return nil;
	self.userInteractionEnabled = NO;
	_back = [[UIView alloc] initWithFrame:CGRectMake(0, 366, 1920, 732)];
	CAGradientLayer *g = [CAGradientLayer layer];
	g.frame = _back.bounds;
	g.colors = @[(id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor blackColor].CGColor];
	[_back.layer addSublayer:g];
	[self addSubview:_back];

	_title = MakeLabel(CGRectZero, Roboto(31.2), [UIColor whiteColor], nil);
	_title.lineBreakMode = NSLineBreakByTruncatingTail;
	_author = MakeLabel(CGRectZero, Roboto(24), RGB(225, 225, 225), nil);
	_author.lineBreakMode = NSLineBreakByTruncatingTail;
	_views = MakeLabel(CGRectZero, Roboto(24), RGB(225, 225, 225), nil);
	for(UILabel *l in @[_title, _author, _views]) [self addSubview:l];

	_row = [[UIView alloc] initWithFrame:CGRectMake(0, kTileY, 1920, kTileH)];
	_strip = [[UIView alloc] initWithFrame:_row.bounds];
	[_row addSubview:_strip];
	[self addSubview:_row];

	_highlight = [[UIView alloc] initWithFrame:CGRectMake(83.3, 668.39, 355.19, 204)];
	_highlight.layer.borderWidth = 12;
	_highlight.layer.borderColor = [UIColor whiteColor].CGColor;
	// The inset shadow: a ring around the inside, its shadow falling inwards, cut to the inside.
	UIView *inside = [[UIView alloc] initWithFrame:CGRectInset(_highlight.bounds, 12, 12)];
	inside.clipsToBounds = YES;
	CALayer *ring = [CALayer layer];
	ring.frame = inside.bounds;
	UIBezierPath *path = [UIBezierPath bezierPathWithRect:CGRectInset(inside.bounds, -60, -60)];
	[path appendPath:[[UIBezierPath bezierPathWithRect:CGRectInset(inside.bounds, 4.008, 4.008)] bezierPathByReversingPath]];
	ring.shadowPath = path.CGPath;
	ring.shadowColor = [UIColor blackColor].CGColor;
	ring.shadowOpacity = 1;
	ring.shadowRadius = 9;   // CSS blur 18
	ring.shadowOffset = CGSizeMake(1.992, 1.992);
	[inside.layer addSublayer:ring];
	[_highlight addSubview:inside];
	[self addSubview:_highlight];

	_state = PivotFocused;
	[self setState:PivotHidden animated:NO];
	return self;
}

- (UIView *)tileFor:(YTVideo *)video at:(int)i
{
	UIView *t = [[UIView alloc] initWithFrame:CGRectMake(kLeft + kPitch * i, 0, kTileW, kTileH)];
	t.backgroundColor = [UIColor blackColor];
	t.clipsToBounds = YES;
	UIImageView *thumb = [[UIImageView alloc] initWithFrame:t.bounds];
	thumb.contentMode = UIViewContentModeScaleAspectFill;
	[t addSubview:thumb];
	if(video.length.length)
	{
		UILabel *badge = MakeLabel(CGRectZero, RobotoBold(24), [UIColor whiteColor], video.length);
		badge.backgroundColor = RGBA(0, 0, 0, 0.7);
		badge.textAlignment = NSTextAlignmentCenter;
		CGFloat w = ceil([badge sizeThatFits:CGSizeMake(300, 53)].width) + 24;
		badge.frame = CGRectMake(kTileW - w, 137.52, w, 53);
		[t addSubview:badge];
	}
	return t;
}

- (void)setVideos:(NSArray *)videos
{
	_videos = [videos copy];
	_tiles = [NSMutableArray array];
	for(int i = 0; i < (int)_videos.count; i++)
	{
		UIView *t = [self tileFor:_videos[i] at:i];
		[_strip addSubview:t];
		[_tiles addObject:t];
	}
	_focus = 0;
	[self showFocus:NO];
}

- (YTVideo *)selectedVideo { return _focus < (int)_videos.count ? _videos[_focus] : nil; }

// The thumbnails of the tiles on screen and the next few.
- (void)loadThumbnails
{
	for(int i = MAX(0, _focus - 1); i < MIN((int)_tiles.count, _focus + 7); i++)
	{
		UIImageView *thumb = [_tiles[i] subviews][0];
		if(thumb.image || thumb.tag) continue;
		thumb.tag = 1;   // asked for
		YTImage([_videos[i] thumbnailURL], ^(UIImage *image) { thumb.image = image; });
	}
}

- (void)showFocus:(BOOL)animated
{
	CGFloat x = -kPitch * _focus + _strip.bounds.size.width / 2;
	if(animated) animate(_strip.layer, @"position.x", @(x), 0.2, [CAMediaTimingFunction functionWithControlPoints:0.4 :0 :0.2 :1]);
	else _strip.layer.position = CGPointMake(x, _strip.layer.position.y);
	[self loadThumbnails];

	YTVideo *v = self.selectedVideo;
	_title.text = v.title;
	CGFloat w = MIN(936, ceil([_title sizeThatFits:CGSizeMake(2000, 38)].width));
	_title.frame = CGRectMake(kLeft, 613.19, w, 38);
	CGFloat x2 = kLeft + w + 13.14;
	_author.text = v.channel.length ? [@"by " stringByAppendingString:v.channel] : nil;
	CGFloat aw = _author.text ? MIN(480, ceil([_author sizeThatFits:CGSizeMake(2000, 29)].width)) : 0;   // max-width 20em
	_author.frame = CGRectMake(x2, 622.19, aw, 29);
	if(aw) x2 += aw + 13.14;
	_views.text = v.views;
	_views.frame = CGRectMake(x2, 622.19, MIN(480, ceil([_views sizeThatFits:CGSizeMake(2000, 29)].width)), 29);
}

- (void)moveBy:(int)step
{
	int to = _focus + step;
	if(to < 0 || to >= (int)_videos.count) return;
	_focus = to;
	[self showFocus:YES];
}

- (void)setState:(PivotState)state animated:(BOOL)animated
{
	if(!_videos.count) state = PivotHidden;
	if(state == _state) return;
	_state = state;
	BOOL focused = state == PivotFocused;
	_highlight.hidden = _title.hidden = _author.hidden = _views.hidden = !focused;
	_back.hidden = !focused && state != PivotPostPlay;
	CGFloat drop = state == PivotFocused || state == PivotPostPlay ? 0 : state == PivotPeek ? kPeekDrop : kPeekDrop + kHiddenDrop;
	NSValue *move = [NSValue valueWithCATransform3D:CATransform3DMakeTranslation(0, drop, 0)];
	NSNumber *alpha = @(state == PivotHidden ? 0 : 1), *rowAlpha = @(focused ? 1 : 0.5);
	if(animated)
	{
		animate(self.layer, @"transform", move, 0.25, ease());
		animate(self.layer, @"opacity", alpha, 0.25, ease());
		animate(_row.layer, @"opacity", rowAlpha, 0.25, ease());
	}
	else
	{
		self.layer.transform = move.CATransform3DValue;
		self.layer.opacity = alpha.floatValue;
		_row.layer.opacity = rowAlpha.floatValue;
	}
}

@end
