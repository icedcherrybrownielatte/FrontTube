#import "EndScreen.h"
#import "Style.h"
#import "Log.h"

// Measures (worked out from the February 2018 app-prod.css at the page's font size, 26.4px; no run reached a video's
// end, so not measured on screen): the autoplay tile 18.5em x 10.625em (488.4x280.5) at (146.64, 240), its thumbnail
// filling it; focused (the .apple look) it grows 1.15 times about its centre with a #f0f0f0 frame 103% x 105% of it
// behind it; not focused a rgba(0,0,0,.4) mask over it. Right of it from x 735.9: "Up next in N" Roboto 47.52px white
// on a line at y 240, 831 wide; the title Roboto 36.96px white at y 321.3, 739 wide, two lines at most (92.4 high);
// the details Roboto 29.04px white at y 414.2, "by <channel>" and the views 20.3 apart. The countdown's seconds come
// from YouTube (autoplay countDownSecs, 5 today). The duration badge is the browse tile's (Tile.m), as the end screen
// built its tile with the same renderer. Not worked out: what lies behind the end screen; the last frame of the video
// stays, dimmed with rgba(0,0,0,.56) (the cast interstitial's gradient top in the same CSS) so the text reads.
static const CGFloat kTileX = 146.64, kTileY = 240, kTileW = 488.4, kTileH = 280.5;

@implementation EndScreen {
	UIView *_tile, *_frame, *_mask;
	UILabel *_upNext;
	NSInteger _left;      // seconds; -1 once stopped
	NSUInteger _run;      // counts countdowns, so a stopped one's pending tick does nothing
}

- (instancetype)initWithFrame:(CGRect)frame video:(YTVideo *)next countDown:(NSInteger)seconds
{
	if(!(self = [super initWithFrame:frame])) return nil;
	_video = next;
	self.userInteractionEnabled = NO;
	self.backgroundColor = RGBA(0, 0, 0, 0.56);

	_tile = [[UIView alloc] initWithFrame:CGRectMake(kTileX, kTileY, kTileW, kTileH)];
	_frame = [[UIView alloc] initWithFrame:CGRectMake(-kTileW * 0.015, -kTileH * 0.025, kTileW * 1.03, kTileH * 1.05)];
	_frame.backgroundColor = RGB(240, 240, 240);
	[_tile addSubview:_frame];
	UIImageView *thumb = [[UIImageView alloc] initWithFrame:_tile.bounds];
	thumb.backgroundColor = [UIColor blackColor];
	thumb.contentMode = UIViewContentModeScaleAspectFill;
	thumb.clipsToBounds = YES;
	[_tile addSubview:thumb];
	YTImage(next.thumbnailURL, ^(UIImage *image) { thumb.image = image; });
	if(next.length.length)
	{
		UILabel *badge = MakeLabel(CGRectZero, Roboto(26.4), [UIColor whiteColor], next.length.uppercaseString);
		badge.backgroundColor = RGBA(0, 0, 0, 0.7);
		badge.textAlignment = NSTextAlignmentCenter;
		CGFloat w = ceil([badge sizeThatFits:CGSizeMake(400, 32)].width) + 2 * 2.64;
		badge.frame = CGRectMake(kTileW - 12.31 - w, kTileH - 12.31 - 32, w, 32);
		[_tile addSubview:badge];
	}
	_mask = [[UIView alloc] initWithFrame:_tile.bounds];
	_mask.backgroundColor = RGBA(0, 0, 0, 0.4);
	[_tile addSubview:_mask];
	[self addSubview:_tile];

	_upNext = MakeLabel(CGRectMake(735.9, kTileY, 831, 57), Roboto(47.52), [UIColor whiteColor], nil);
	[self addSubview:_upNext];
	UILabel *title = MakeLabel(CGRectZero, Roboto(36.96), [UIColor whiteColor], next.title);
	title.numberOfLines = 2;
	title.lineBreakMode = NSLineBreakByTruncatingTail;
	title.frame = CGRectMake(738, 321.3, 739, MIN(92.4, ceil([title sizeThatFits:CGSizeMake(739, 200)].height)));
	[self addSubview:title];
	CGFloat x = 739;
	for(NSString *part in @[next.channel.length ? [@"by " stringByAppendingString:next.channel] : @"", next.views ?: @""])
	{
		if(!part.length) continue;
		UILabel *l = MakeLabel(CGRectZero, Roboto(29.04), [UIColor whiteColor], part);
		[l sizeToFit];
		l.frame = CGRectMake(x, 414.2, MIN(l.bounds.size.width, 1477 - x), 35);
		[self addSubview:l];
		x += l.bounds.size.width + 20.3;
	}

	self.tileFocused = YES;
	_left = MAX(1, seconds);
	[self tick:++_run];
	return self;
}

- (void)setTileFocused:(BOOL)focused
{
	_tileFocused = focused;
	_frame.hidden = !focused;
	_mask.hidden = focused;
	_tile.transform = focused ? CGAffineTransformMakeScale(1.15, 1.15) : CGAffineTransformIdentity;
}

- (void)tick:(NSUInteger)run
{
	if(run != _run || _left < 0) return;
	if(_left == 0)
	{
		_left = -1;
		LogLine(@"autoplay: countdown over, %@", _video.videoID);
		if(self.onCountdownEnd) self.onCountdownEnd();
		return;
	}
	_upNext.text = [NSString stringWithFormat:@"Up next in %ld", (long)_left];
	_left--;
	__weak EndScreen *weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakSelf tick:run]; });
}

- (void)stopCountdown
{
	if(_left < 0) return;
	_left = -1;
	_run++;
	_upNext.text = @"Up next";
	LogLine(@"autoplay: countdown stopped");
}

@end
