#import "Toast.h"
#import "Style.h"

// Measures. The default toast (measure_2017/home.json, the shared-device toast; the February 2018
// CSS has the same rules): its card 688x162 at (1232, 42.7), right edge on the screen's, white, box-shadow -4px 0 11px
// rgba(0,0,0,.2); the message at +32 +26.6, Roboto 26.67px #191919, one line 32 high; the detail at +32 +79.9, 624
// wide, Roboto 21.33px #6e6e6e, wrapping; 32.1 under it to the card's bottom. It comes in from 18em (384) to the right
// at opacity 0 over 0.6 s ease (.default-toast.toast-displaying) and goes by fading over 0.3 s (.toast-removing).
// The auth-action toast (17499bfb app-prod.css, not measured: no run showed one; the toaster's font 31.92px): its
// card 27em x 5.26em (861.84x167.9) white with a 1px black border, centred in the toaster right of its 16.5em
// padding, at y 79.8 (.8em + 1.5em + .2em); the picture the card's height and 5.3em (169.18) wide, cover, on black;
// the text 1.1em (35.11) right of it, at most 16em (510.72) wide, centred on the card's height: the message .95em
// (30.32px) #191919 on 1.5em lines, the detail .75em (23.94px) #6e6e6e on 1.25em lines. Signed out the picture is
// the account glyph (icon-account-circle e900, 4em = 127.68px) in the toaster's #aaa, centred (its place in the box
// not worked out). No CSS slides it in: it shows at once and fades out over 0.3 s.
static const CGFloat kDefaultW = 688, kDefaultTop = 42.7;
static const CGFloat kAuthW = 861.84, kAuthH = 167.9, kAuthX = 526.68 + (1393.32 - 863.84) / 2, kAuthY = 79.8, kPictureW = 169.18;

@implementation Toaster {
	UIView *_card;
	NSUInteger _shown;   // counts toasts, so an old one's timer does not take a newer one away
}

- (instancetype)initWithFrame:(CGRect)frame
{
	if(!(self = [super initWithFrame:frame])) return nil;
	self.userInteractionEnabled = NO;
	return self;
}

static CGFloat heightOf(UILabel *l, CGFloat width)
{
	return ceil([l sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
}

// Lines of a given height (CSS line-height), as one attributed text.
static void setLines(UILabel *l, NSString *text, CGFloat lineHeight)
{
	NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
	p.minimumLineHeight = p.maximumLineHeight = lineHeight;
	l.attributedText = [[NSAttributedString alloc] initWithString:text ?: @""
		attributes:@{NSFontAttributeName: l.font, NSForegroundColorAttributeName: l.textColor, NSParagraphStyleAttributeName: p}];
}

- (void)present:(UIView *)card from:(CGAffineTransform)start seconds:(NSTimeInterval)seconds
{
	[_card removeFromSuperview];
	_card = card;
	[self addSubview:card];
	[self.superview bringSubviewToFront:self];
	NSUInteger shown = ++_shown;
	if(!CGAffineTransformIsIdentity(start))
	{
		card.transform = start;
		card.alpha = 0;
		[UIView animateWithDuration:0.6 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
			card.transform = CGAffineTransformIdentity;
			card.alpha = 1;
		} completion:nil];
	}
	__weak Toaster *weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		Toaster *t = weakSelf;
		if(!t || shown != t->_shown) return;
		[UIView animateWithDuration:0.3 animations:^{ card.alpha = 0; } completion:^(BOOL finished) {
			if(t->_card == card) { [card removeFromSuperview]; t->_card = nil; }
		}];
	});
}

- (void)showMessage:(NSString *)message detail:(NSString *)detail seconds:(NSTimeInterval)seconds
{
	UIView *card = [[UIView alloc] init];
	card.backgroundColor = [UIColor whiteColor];
	card.layer.shadowColor = [UIColor blackColor].CGColor;
	card.layer.shadowOpacity = 0.2;
	card.layer.shadowRadius = 5.5;   // CSS blur 11
	card.layer.shadowOffset = CGSizeMake(-4, 0);
	UILabel *m = MakeLabel(CGRectMake(32, 26.6, kDefaultW - 64, 32), Roboto(26.67), RGB(25, 25, 25), message);
	m.lineBreakMode = NSLineBreakByTruncatingTail;
	[card addSubview:m];
	UILabel *d = MakeLabel(CGRectZero, Roboto(21.33), RGB(110, 110, 110), detail);
	d.numberOfLines = 0;
	CGFloat dh = heightOf(d, 624);
	d.frame = CGRectMake(32, 79.9, 624, dh);
	[card addSubview:d];
	card.frame = CGRectMake(1920 - kDefaultW, kDefaultTop, kDefaultW, 79.9 + dh + 32.1);
	card.layer.shadowPath = [UIBezierPath bezierPathWithRect:card.bounds].CGPath;
	[self present:card from:CGAffineTransformMakeTranslation(384, 0) seconds:seconds];
}

- (void)showAccountMessage:(NSString *)message detail:(NSString *)detail photo:(UIImage *)photo seconds:(NSTimeInterval)seconds
{
	UIView *card = [[UIView alloc] initWithFrame:CGRectMake(kAuthX, kAuthY, kAuthW + 2, kAuthH + 2)];
	card.backgroundColor = [UIColor whiteColor];
	card.layer.borderColor = [UIColor blackColor].CGColor;
	card.layer.borderWidth = 1;
	UIView *picture;
	if(photo)
	{
		UIImageView *iv = [[UIImageView alloc] initWithImage:photo];
		iv.contentMode = UIViewContentModeScaleAspectFill;
		iv.backgroundColor = [UIColor blackColor];
		picture = iv;
	}
	else
	{
		UILabel *glyph = MakeLabel(CGRectZero, Icons(127.68), RGB(170, 170, 170), @"\ue900");   // icon-account-circle
		glyph.textAlignment = NSTextAlignmentCenter;
		picture = glyph;
	}
	picture.frame = CGRectMake(1, 1, kPictureW, kAuthH);
	picture.clipsToBounds = YES;
	[card addSubview:picture];
	CGFloat x = 1 + kPictureW + 35.11, w = 510.72;
	UILabel *m = MakeLabel(CGRectZero, Roboto(30.32), RGB(25, 25, 25), nil);
	m.numberOfLines = 0;
	setLines(m, message, 45.48);
	UILabel *d = MakeLabel(CGRectZero, Roboto(23.94), RGB(110, 110, 110), nil);
	d.numberOfLines = 0;
	setLines(d, detail, 29.9);
	CGFloat mh = heightOf(m, w), dh = detail.length ? heightOf(d, w) : 0, top = 1 + (kAuthH - mh - dh) / 2;
	m.frame = CGRectMake(x, top, w, mh);
	d.frame = CGRectMake(x, top + mh, w, dh);
	[card addSubview:m];
	[card addSubview:d];
	[self present:card from:CGAffineTransformIdentity seconds:seconds];
}

@end
