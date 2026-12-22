#import "Guide.h"
#import "Style.h"

// Measures (measure/home.json closed, state_6_g.json open):
//   guide 672x1080, translateX(-552) closed, 0 open, "transition: transform 0.4s cubic-bezier(0.4, 0, 0.2, 1)";
//   box-shadow 2.4px 0 24px black; background rgb(30,30,30) closed, rgb(223,35,35) open, "background-color 0.4s";
//   collapsed icons, closed only ("opacity 0.15s 0.45s": back 0.45 s after closing starts): 77 wide at x 24 of the
//   screen, centred, youtube-icons 38.4px rgb(133,136,138): home at y 326, settings 403, ellipsis 479, 38 high;
//   rows (shown open only) from y 48, 96 high, 672 wide: icon 83x46 at (111, +28) centred, 46.08px; title at
//   (219.4, +16), 69.36 high, Roboto 40.8px; white on red, the current row red on white.
//   Signed in (measure_2018_guide/state_4_wait.json closed, state_6_wait.json open; serve.py YT_GUIDE_2018=1, the
//   Feb 2018 build with an account header): the rail adds the subscriptions icon, so home 326.39, subscriptions 402.78,
//   settings 479.17, ellipsis 555.56; a round account picture 55.44 at (36.56, 75.88) of the screen shows closed.
//   Open, the account header (.active-account-header) is 672x204.72, rgb(147,23,23); picture 88.70 round at
//   (104.58, 59.97); name Roboto 38.4px rgb(251,218,218) at (224.36, 72.47), 69.11 high, at most 10em wide, then the
//   caret (.caret:after: a 0.3em border triangle, 23.04x11.52, 0.3em after the name, its top 99.9 by the CSS box
//   model: line box 74.39, 65.28 high, plus "top: 0.7em"); focused, white with the name and caret rgb(223,35,35).
//   The rows then start at y 252.72 (the list at 204.72, its 48 inset).
static const CGFloat kWidth = 672, kClosedX = -552, kHeaderHeight = 204.72;

@implementation Guide {
	UIView *_rail;          // the collapsed icons
	UIView *_list;
	NSMutableArray *_rows;  // UIView, with the icon and title labels as subviews 0 and 1
	UIImageView *_preview;  // signed in: the account picture on the closed guide
	UIView *_header;        // signed in, open: the account header
	UIImageView *_photo;
	UILabel *_name;
	CAShapeLayer *_caret;
}

- (instancetype)initWithItems:(NSArray *)items signedIn:(BOOL)signedIn
{
	if(!(self = [super initWithFrame:CGRectMake(0, 0, kWidth, 1080)])) return nil;
	_signedIn = signedIn;
	self.backgroundColor = RGB(30, 30, 30);
	self.layer.shadowPath = [UIBezierPath bezierPathWithRect:self.bounds].CGPath;
	self.layer.shadowColor = [UIColor blackColor].CGColor;
	self.layer.shadowOffset = CGSizeMake(2.4, 0);
	self.layer.shadowRadius = 12;
	self.layer.shadowOpacity = 1;
	self.transform = CGAffineTransformMakeTranslation(kClosedX, 0);

	_rail = [[UIView alloc] initWithFrame:CGRectMake(24 - kClosedX, 0, 77, 1080)];
	NSArray *icons = signedIn ? @[kIconHome, kIconSubscriptions, kIconSettings, kIconEllipsis] : @[kIconHome, kIconSettings, kIconEllipsis];
	for(NSUInteger i = 0; i < icons.count; i++)
	{
		UILabel *l = MakeLabel(CGRectMake(0, 326.39 + 76.39 * i, 77, 38), Icons(38.4), RGB(133, 136, 138), icons[i]);
		l.textAlignment = NSTextAlignmentCenter;
		[_rail addSubview:l];
	}
	[self addSubview:_rail];

	CGFloat top = 0;
	if(signedIn)
	{
		top = kHeaderHeight;
		_preview = [self roundImage:CGRectMake(36.56 - kClosedX, 75.88, 55.44, 55.44)];
		[self addSubview:_preview];
		_header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kWidth, kHeaderHeight)];
		_header.hidden = YES;
		_photo = [self roundImage:CGRectMake(104.58, 59.97, 88.70, 88.70)];
		[_header addSubview:_photo];
		_name = MakeLabel(CGRectMake(224.36, 72.47, 384, 69.11), Roboto(38.4), RGB(251, 218, 218), @"");
		_name.lineBreakMode = NSLineBreakByTruncatingTail;
		[_header addSubview:_name];
		_caret = [CAShapeLayer layer];
		UIBezierPath *path = [UIBezierPath bezierPath];
		[path moveToPoint:CGPointZero];
		[path addLineToPoint:CGPointMake(23.04, 0)];
		[path addLineToPoint:CGPointMake(11.52, 11.52)];
		[path closePath];
		_caret.path = path.CGPath;
		_caret.hidden = YES;
		[_header.layer addSublayer:_caret];
		[self paintHeader];
		[self addSubview:_header];
	}

	_list = [[UIView alloc] initWithFrame:CGRectMake(0, top, kWidth, 876)];
	_list.clipsToBounds = YES;
	_list.hidden = YES;
	_rows = [NSMutableArray array];
	for(NSUInteger i = 0; i < items.count; i++)
	{
		UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 48 + 96 * i, kWidth, 96)];
		UILabel *icon = MakeLabel(CGRectMake(111, 28, 83, 46), Icons(46.08), [UIColor whiteColor], items[i][1]);
		icon.textAlignment = NSTextAlignmentCenter;
		[row addSubview:icon];
		UILabel *title = MakeLabel(CGRectMake(219.4, 16, kWidth - 219.4 - 24, 69.36), Roboto(40.8), [UIColor whiteColor], items[i][0]);
		title.lineBreakMode = NSLineBreakByTruncatingTail;
		[row addSubview:title];
		[_list addSubview:row];
		[_rows addObject:row];
	}
	[self addSubview:_list];
	_selected = -1;
	return self;
}

- (UIImageView *)roundImage:(CGRect)frame
{
	UIImageView *v = [[UIImageView alloc] initWithFrame:frame];
	v.layer.cornerRadius = frame.size.width / 2;
	v.clipsToBounds = YES;
	v.contentMode = UIViewContentModeScaleAspectFill;
	return v;
}

- (void)setAccountName:(NSString *)name
{
	if(!_name) return;
	_name.text = name;
	CGFloat width = MIN(ceil([name sizeWithAttributes:@{NSFontAttributeName: _name.font}].width), 384);
	CGRect f = _name.frame;
	f.size.width = width;
	_name.frame = f;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	_caret.frame = CGRectMake(CGRectGetMaxX(f) + 11.52, 99.9, 23.04, 11.52);
	_caret.hidden = !name.length;
	[CATransaction commit];
}

- (void)setAccountPhoto:(UIImage *)photo
{
	_photo.image = photo;
	_preview.image = photo;
}

- (void)paintHeader
{
	_header.backgroundColor = _headerFocused ? [UIColor whiteColor] : RGB(147, 23, 23);
	UIColor *text = _headerFocused ? kRed : RGB(251, 218, 218);
	_name.textColor = text;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	_caret.fillColor = text.CGColor;
	[CATransaction commit];
}

- (void)setHeaderFocused:(BOOL)focused
{
	if(focused && !_signedIn) return;
	_headerFocused = focused;
	[self paintHeader];
	if(_selected >= 0) [self paint:_rows[_selected] current:!focused];
}

- (void)select:(NSInteger)row
{
	if(row < 0 || row >= (NSInteger)_rows.count) return;
	if(_headerFocused) { _headerFocused = NO; [self paintHeader]; }
	if(_selected >= 0) [self paint:_rows[_selected] current:NO];
	_selected = row;
	[self paint:_rows[row] current:YES];
}

- (void)paint:(UIView *)row current:(BOOL)current
{
	row.backgroundColor = current ? [UIColor whiteColor] : [UIColor clearColor];
	for(UILabel *l in row.subviews) l.textColor = current ? kRed : [UIColor whiteColor];
}

- (BOOL)moveBy:(NSInteger)step
{
	if(_headerFocused)
	{
		if(step < 0) return NO;
		[self select:_selected >= 0 ? _selected : 0];
		return YES;
	}
	if(_selected == 0 && step < 0 && _signedIn) { [self setHeaderFocused:YES]; return YES; }
	NSInteger to = _selected + step;
	if(to < 0 || to >= (NSInteger)_rows.count) return NO;
	[self select:to];
	return YES;
}

- (void)setOpen:(BOOL)open
{
	if(open == _open) return;
	_open = open;
	CAMediaTimingFunction *curve = [CAMediaTimingFunction functionWithControlPoints:0.4 :0 :0.2 :1];
	[CATransaction begin];
	[CATransaction setAnimationTimingFunction:curve];
	[UIView animateWithDuration:0.4 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
		self.transform = open ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(kClosedX, 0);
	} completion:nil];
	[CATransaction commit];
	// The background colour changes on CSS's default curve (ease).
	[UIView animateWithDuration:0.4 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseInOut
		animations:^{ self.backgroundColor = open ? kRed : RGB(30, 30, 30); } completion:nil];
	_list.hidden = !open;
	_header.hidden = !open;
	[_rail.layer removeAllAnimations];
	if(open) _rail.alpha = 0;
	else [UIView animateWithDuration:0.15 delay:0.45 options:0 animations:^{ _rail.alpha = 1; } completion:nil];
}

@end
