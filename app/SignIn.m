#import "SignIn.h"
#import "Style.h"
#import "Account.h"

// Measures (measure, fresh profile, run "right,enter" from the Welcome dialog's Sign In button:
// state_1_enter.json):
//   over the page rgba(32,32,32,.5); the dialog 1536x864 at (192, 108), black;
//   text boxes 1329.6 wide from x 295.2, centred: "Use a web browser to sign in" Roboto 60px white, y 192, 72 high;
//   "1. On your phone or computer, go to" 36px rgb(128,128,128), y 345, 43 high; "youtube.com/activate" 60px white,
//   y 400.6, 72 high; "2. Sign in with your Google account, then enter:" 36px rgb(128,128,128), y 544.6; the code
//   120px rgb(102,153,255), y 600.2, 144 high, its first dash shown as a wide space ("DWP  WHG-RYGH");
//   Cancel 193.9x73.6 at (1463.5, 831.2), focused: rgb(241,241,241) behind black Roboto 33.6px, upper case.
@implementation SignIn {
	UILabel *_title, *_code, *_url;
	BOOL _closed;
}

static UILabel *line(CGFloat y, CGFloat h, CGFloat size, UIColor *color, NSString *text, UIView *parent)
{
	UILabel *l = MakeLabel(CGRectMake(295.2, y, 1329.6, h), Roboto(size), color, text);
	l.textAlignment = NSTextAlignmentCenter;
	l.adjustsFontSizeToFitWidth = YES;
	[parent addSubview:l];
	return l;
}

- (instancetype)initWithFrame:(CGRect)frame
{
	if(!(self = [super initWithFrame:frame])) return nil;
	self.backgroundColor = RGBA(32, 32, 32, 0.5);
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(192, 108, 1536, 864)];
	box.backgroundColor = [UIColor blackColor];
	[self addSubview:box];
	_title = line(192, 72, 60, [UIColor whiteColor], @"Use a web browser to sign in", self);
	line(345, 43, 36, RGB(128, 128, 128), @"1. On your phone or computer, go to", self);
	_url = line(400.6, 72, 60, [UIColor whiteColor], @"youtube.com/activate", self);
	line(544.6, 43, 36, RGB(128, 128, 128), @"2. Sign in with your Google account, then enter:", self);
	_code = line(600.2, 144, 120, RGB(102, 153, 255), @"", self);
	UIView *cancel = [[UIView alloc] initWithFrame:CGRectMake(1463.5, 831.2, 193.9, 73.6)];
	cancel.backgroundColor = RGB(241, 241, 241);
	UILabel *label = MakeLabel(cancel.bounds, Roboto(33.6), [UIColor blackColor], @"CANCEL");
	label.textAlignment = NSTextAlignmentCenter;
	[cancel addSubview:label];
	[self addSubview:cancel];

	AccountStart(^(NSString *code, NSString *url, NSString *problem) {
		if(_closed) return;
		if(!code) { _title.text = problem; return; }
		_code.text = code;   // as Google writes it (JXC-XCK-NSV today)
		AccountWait(^(BOOL signedIn, NSString *why) {
			if(_closed) return;
			if(signedIn) { [self close:YES]; return; }
			_title.text = why;
			_code.text = @"";
		});
	});
	return self;
}

- (void)close:(BOOL)signedIn
{
	if(_closed) return;
	_closed = YES;
	AccountCancel();
	if(self.onClose) self.onClose(signedIn);
}

// Cancel has the focus, as in the 2018 dialog: Select or Menu closes it.
- (void)press:(RemoteButton)button released:(BOOL)released
{
	if(released && (button == RemoteSelect || button == RemoteMenu)) [self close:NO];
}
@end
