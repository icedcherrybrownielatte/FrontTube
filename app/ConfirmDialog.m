#import "ConfirmDialog.h"
#import "Style.h"

@implementation ConfirmDialog {
	UILabel *_buttons[2];   // Cancel, the action
	int _focus;
}

- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title detail:(NSString *)detail action:(NSString *)action
{
	if(!(self = [super initWithFrame:frame])) return nil;
	self.backgroundColor = RGBA(0, 0, 0, 0.7);
	UIView *card = [[UIView alloc] initWithFrame:CGRectMake(510, 350, 900, 380)];
	card.backgroundColor = RGB(47, 47, 47);
	card.layer.cornerRadius = 4;
	[self addSubview:card];
	UILabel *t = MakeLabel(CGRectMake(48, 44, 804, 60), Roboto(46), [UIColor whiteColor], title);
	UILabel *d = MakeLabel(CGRectMake(48, 118, 804, 90), Roboto(30), RGBA(255, 255, 255, 0.7), detail);
	d.numberOfLines = 2;
	[card addSubview:t];
	[card addSubview:d];
	NSArray *names = @[@"Cancel", action];
	for(int i = 0; i < 2; i++)
	{
		UILabel *b = MakeLabel(CGRectMake(48 + 414 * i, 252, 390, 80), Roboto(34), nil, names[i]);
		b.textAlignment = NSTextAlignmentCenter;
		b.layer.cornerRadius = 4;
		b.clipsToBounds = YES;
		[card addSubview:b];
		_buttons[i] = b;
	}
	[self paint];
	return self;
}

- (void)paint
{
	for(int i = 0; i < 2; i++)
	{
		_buttons[i].backgroundColor = i == _focus ? [UIColor whiteColor] : RGBA(255, 255, 255, 0.12);
		_buttons[i].textColor = i == _focus ? RGB(34, 34, 34) : [UIColor whiteColor];
	}
}

- (void)press:(RemoteButton)button
{
	if(button == RemoteLeft || button == RemoteRight) { _focus = button == RemoteRight; [self paint]; }
	else if(button == RemoteMenu) self.onClose(NO);
	else if(button == RemoteSelect) self.onClose(_focus == 1);
}

@end
