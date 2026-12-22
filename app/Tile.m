#import "Tile.h"
#import "Style.h"

// Measures, October 2017 build 24139dc7 (measure_2017/state_1_right.json; positions relative to the tile):
//   tile-top 456x246 on black, not scaled, no shadow, no mask, no sheen: the focus is drawn by the shelf's white
//   highlighter (Shelf.m) behind the tile;
//   duration: right edge 12.3 from the thumbnail's right, top 208.09, height 32, Roboto 26.4px white on
//   rgba(0,0,0,.7), padding 2.64px, upper case;
//   title: (24, 276.47) 413.28 wide, Roboto 31.2px, line-height 39px, two lines at most (76.44 high, cut, no ellipsis),
//   rgb(0,0,0) focused, rgb(225,225,225) not (no transition);
//   by: (24, 365.33) 432x36.95, 26.4px, one line with ellipsis; views (24, 402.28), age (24, 434.28), 32 high;
//   all rgb(100,100,100), focused or not.
#define kTitleColor RGB(225, 225, 225)
#define kTitleFocusedColor RGB(0, 0, 0)
#define kDetailColor RGB(100, 100, 100)

@implementation Tile {
	UIImageView *_thumb;
	UILabel *_title;
	BOOL _focused;
}

- (instancetype)initWithVideo:(YTVideo *)video x:(CGFloat)x
{
	if(!(self = [super initWithFrame:CGRectMake(x, 0, kTileWidth, 492)])) return nil;
	_video = video;
	CGRect thumbRect = CGRectMake(0, 0, kTileWidth, kThumbHeight);

	UIView *top = [[UIView alloc] initWithFrame:thumbRect];
	top.backgroundColor = [UIColor blackColor];
	top.clipsToBounds = YES;
	_thumb = [[UIImageView alloc] initWithFrame:thumbRect];
	_thumb.contentMode = UIViewContentModeScaleAspectFill;
	[top addSubview:_thumb];
	// How much of it the account has watched (the tile's progress-overlay, both builds; from the CSS): across the
	// thumbnail's bottom, .3em of the tile's 24px = 7.2 high (Chrome draws 7, from 239), a grey track
	// rgba(204,204,204,.6) the tile's width and over it red #e62117 as wide as the share watched. Only when YouTube
	// gives a share (signed in). Under the duration badge, which is positioned and so drawn over it.
	if(video.watched > 0)
	{
		UIView *track = [[UIView alloc] initWithFrame:CGRectMake(0, kThumbHeight - 7, kTileWidth, 7)];
		track.backgroundColor = RGBA(204, 204, 204, 0.6);
		[top addSubview:track];
		UIView *red = [[UIView alloc] initWithFrame:CGRectMake(0, kThumbHeight - 7, round(kTileWidth * video.watched / 100.0), 7)];
		red.backgroundColor = RGB(230, 33, 23);
		[top addSubview:red];
	}
	if(video.length.length)
	{
		UILabel *badge = MakeLabel(CGRectZero, Roboto(26.4), [UIColor whiteColor], video.length.uppercaseString);
		badge.backgroundColor = RGBA(0, 0, 0, 0.7);
		badge.textAlignment = NSTextAlignmentCenter;
		CGFloat w = ceil([badge sizeThatFits:CGSizeMake(400, 32)].width) + 2 * 2.64;
		badge.frame = CGRectMake(kTileWidth - 12.31 - w, 208.09, w, 32);
		[top addSubview:badge];
	}
	[self addSubview:top];

	// CSS centres the 39px line box's extra height on the text; UIKit puts all of it above: moved up by half.
	CGFloat half = (39 - Roboto(31.2).lineHeight) / 2;
	_title = MakeLabel(CGRectMake(24, 276.47 - half, 413.28, 78), Roboto(31.2), kTitleColor, nil);
	_title.numberOfLines = 2;
	NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
	p.minimumLineHeight = p.maximumLineHeight = 39;
	p.lineBreakMode = NSLineBreakByWordWrapping;
	_title.attributedText = [[NSAttributedString alloc] initWithString:video.title ?: @""
		attributes:@{NSParagraphStyleAttributeName: p, NSFontAttributeName: Roboto(31.2), NSForegroundColorAttributeName: kTitleColor}];
	CGRect f = _title.frame;
	f.size.height = MIN(ceil([_title sizeThatFits:CGSizeMake(f.size.width, 1000)].height), 78);   // top-aligned
	_title.frame = f;
	[self addSubview:_title];

	UILabel *by = MakeLabel(CGRectMake(24, 365.33, 432, 36.95), Roboto(26.4), kDetailColor,
		video.channel.length ? [@"by " stringByAppendingString:video.channel] : nil);
	by.lineBreakMode = NSLineBreakByTruncatingTail;
	[self addSubview:by];
	[self addSubview:MakeLabel(CGRectMake(24, 402.28, 432, 32), Roboto(26.4), kDetailColor, video.views)];
	[self addSubview:MakeLabel(CGRectMake(24, 434.28, 432, 32), Roboto(26.4), kDetailColor, video.age)];

	__weak UIImageView *thumb = _thumb;
	YTImage(video.thumbnailURL, ^(UIImage *image) { thumb.image = image; });
	return self;
}

- (void)setFocused:(BOOL)focused animated:(BOOL)animated
{
	if(focused == _focused) return;
	_focused = focused;
	NSMutableAttributedString *t = [_title.attributedText mutableCopy];
	[t addAttribute:NSForegroundColorAttributeName value:focused ? kTitleFocusedColor : kTitleColor range:NSMakeRange(0, t.length)];
	_title.attributedText = t;
}

@end
