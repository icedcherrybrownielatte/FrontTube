#import "QualityDialog.h"
#import "Style.h"

// Measures (measure_2018_quality: serve.py with YT_BUILD=feb2018 YT_MEASURE=1 YT_QUALITY=1, run
// "left,enter,enter,wait,down,left,enter,right,enter,wait,down,down"; state_9_wait.json and state_11_down.json; and
// 17499bfb app-prod.css):
//   the page under the dialog: div#dialog-wrapper 1920 wide from y 0, rgba(32,32,32,.5); the transport controls are
//   hidden while it is open;
//   div.dialog-contents 1536x864 at (192, 108), black;
//   header 1464 wide at (228, 108), 3.4em (81.6) high with a 1px rgba(255,255,255,.2) line under it; its title
//   "Video quality" Roboto 31.2px rgba(255,255,255,.5), line height 93.6;
//   the options (.quality-options-list .button): 639.6x78 at x 225.6, the first at y 224.2, 90.44 apart (spacing
//   .4em); background rgb(30,30,30), corner radius .1em (3.12), label Roboto 31.2px rgb(250,250,250) at x 249 (padding
//   .75em), 15.6 below the top (padding .5em), line height 46.8; focused: background rgb(250,250,250), label
//   rgb(33,33,33);
//   the chosen one (.active.check-button) has its label 544.4 wide and a check (icon-check, \e908) 46.8x46.8 at
//   x 793.4, 46.8px, rgb(123,170,247), in the label's line;
//   labels: "Auto (<height>p)" first, then "<height>p" highest first ("2160p 4K" for 2160); the focus starts on the
//   chosen one; Select chooses (the client sets the quality, closes the dialog and plays).
// Not measured: Menu (closes the dialog here, as the client's dialogs do, and plays on).
static const CGFloat kX = 225.6, kY = 224.2, kW = 639.6, kH = 78, kStep = 90.44;

@implementation QualityDialog {
	NSArray *_heights;     // NSNumber: 0 (Auto), then the heights
	NSMutableArray *_buttons;
	int _focus;
	BOOL _closed;
}

- (instancetype)initWithHeights:(NSArray *)heights chosen:(int)chosen playing:(int)playing
{
	if(!(self = [super initWithFrame:CGRectMake(0, 0, 1920, 1080)])) return nil;
	self.backgroundColor = RGBA(32, 32, 32, 0.5);
	UIView *contents = [[UIView alloc] initWithFrame:CGRectMake(192, 108, 1536, 864)];
	contents.backgroundColor = [UIColor blackColor];
	[self addSubview:contents];
	[self addSubview:MakeLabel(CGRectMake(228, 108, 1464, 93.6), Roboto(31.2), RGBA(255, 255, 255, 0.5), @"Video quality")];
	UIView *line = [[UIView alloc] initWithFrame:CGRectMake(228, 108 + 81.6, 1464, 1)];
	line.backgroundColor = RGBA(255, 255, 255, 0.2);
	[self addSubview:line];

	_heights = [@[@0] arrayByAddingObjectsFromArray:heights];
	_buttons = [NSMutableArray array];
	for(NSUInteger i = 0; i < _heights.count; i++)
	{
		int h = [_heights[i] intValue];
		NSString *text = h == 0 ? (playing > 0 ? [NSString stringWithFormat:@"Auto (%dp)", playing] : @"Auto")
			: h == 2160 ? @"2160p 4K" : [NSString stringWithFormat:@"%dp", h];
		UIView *b = [[UIView alloc] initWithFrame:CGRectMake(kX, kY + i * kStep, kW, kH)];
		b.layer.cornerRadius = 3.12;
		BOOL active = h == chosen;
		UILabel *label = MakeLabel(CGRectMake(23.4, 15.6, active ? 544.4 : kW - 46.8, 46.8), Roboto(31.2), nil, text);
		[b addSubview:label];
		if(active)
		{
			UILabel *check = MakeLabel(CGRectMake(793.4 - kX, 15.6, 46.8, 46.8), Icons(46.8), RGB(123, 170, 247), @"");
			check.textAlignment = NSTextAlignmentCenter;
			[b addSubview:check];
			_focus = (int)i;
		}
		[self addSubview:b];
		[_buttons addObject:b];
	}
	[self draw];
	return self;
}

- (void)draw
{
	for(NSUInteger i = 0; i < _buttons.count; i++)
	{
		UIView *b = _buttons[i];
		BOOL focused = (int)i == _focus;
		b.backgroundColor = focused ? RGB(250, 250, 250) : RGB(30, 30, 30);
		((UILabel *)b.subviews[0]).textColor = focused ? RGB(33, 33, 33) : RGB(250, 250, 250);
	}
}

- (void)closeWith:(int)height
{
	if(_closed) return;
	_closed = YES;
	[self removeFromSuperview];
	if(self.onClose) self.onClose(height);
}

- (void)press:(RemoteButton)button released:(BOOL)released
{
	BOOL arrow = button == RemoteUp || button == RemoteDown || button == RemoteLeft || button == RemoteRight;
	if(arrow == released) return;   // arrows act on the press, the other buttons on the release
	if(button == RemoteUp && _focus > 0) _focus--;
	else if(button == RemoteDown && _focus + 1 < (int)_buttons.count) _focus++;
	else if(button == RemoteSelect) { [self closeWith:[_heights[_focus] intValue]]; return; }
	else if(button == RemoteMenu) { [self closeWith:-1]; return; }
	[self draw];
}
@end
