#import "SeekPreview.h"
#import "Style.h"
#import "YTData.h"
#import "Log.h"

// Measures (17499bfb app-prod.css, the storyboard list over the transport controls, at the player's 25.2px; not
// measured on screen, no run seeked): seven thumbnails in a row starting at x -48, bottoms on y 684, 10.08 apart on
// each side; each 250.08x140.88 with a 0 0 10px rgba(0,0,0,.35) shadow; the middle one (the seek time) 335.04x187.92
// inside a 4px white border with a 0 0 16px rgba(0,0,0,.75) shadow. So the boxes' left edges: -37.92, 232.32, 502.56,
// 772.8 (selected, with its border), 1136, 1406.24, 1676.48. The time above it, Roboto 31.92px white with a text
// shadow, centred on x 960, its bottom 10.08 above the selected box. The neighbours are the storyboard's frames next
// to the selected one. A frame is a piece of a sheet (cols x rows of 160x90 JPEG frames): drawn with contentsRect, so
// a sheet is decoded once for all its frames; the last 4 sheets are kept.
static const CGFloat kBottom = 684, kW = 250.08, kH = 140.88, kSelW = 335.04, kSelH = 187.92, kBorder = 4;
static const CGFloat kLefts[7] = {-37.92, 232.32, 502.56, 772.8, 1136.0, 1406.24, 1676.48};
static const NSUInteger kSheetsKept = 4;

static NSString *timeText(double t)
{
	if(!isfinite(t) || t < 0) t = 0;
	long s = (long)t;
	return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60]
		: [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

@implementation SeekPreview {
	YTStoryboard *_storyboard;
	NSMutableArray *_boxes;    // UIView per place, its picture layer as sublayer 0 of a clip view
	NSMutableArray *_pictures; // CALayer per place
	UILabel *_time;
	NSMutableDictionary *_sheets;   // url -> UIImage
	NSMutableArray *_sheetOrder;    // urls, oldest first
	NSMutableSet *_asked;
	double _seconds, _length;
	BOOL _shown;
}

- (instancetype)initWithVideoID:(NSString *)videoID
{
	if(!(self = [super initWithFrame:CGRectMake(0, 0, 1920, 1080)])) return nil;
	self.userInteractionEnabled = NO;
	self.hidden = YES;
	_boxes = [NSMutableArray array];
	_pictures = [NSMutableArray array];
	_sheets = [NSMutableDictionary dictionary];
	_sheetOrder = [NSMutableArray array];
	_asked = [NSMutableSet set];
	for(int i = 0; i < 7; i++)
	{
		BOOL sel = i == 3;
		CGFloat w = sel ? kSelW + 2 * kBorder : kW, h = sel ? kSelH + 2 * kBorder : kH;
		UIView *box = [[UIView alloc] initWithFrame:CGRectMake(kLefts[i], kBottom - h, w, h)];
		box.backgroundColor = sel ? [UIColor whiteColor] : [UIColor blackColor];
		box.layer.shadowColor = [UIColor blackColor].CGColor;
		box.layer.shadowOpacity = sel ? 0.75 : 0.35;
		box.layer.shadowRadius = sel ? 8 : 5;   // CSS blur 16 and 10
		box.layer.shadowOffset = CGSizeZero;
		box.layer.shadowPath = [UIBezierPath bezierPathWithRect:box.bounds].CGPath;
		CALayer *picture = [CALayer layer];
		picture.frame = sel ? CGRectMake(kBorder, kBorder, kSelW, kSelH) : box.bounds;
		picture.backgroundColor = [UIColor blackColor].CGColor;
		picture.masksToBounds = YES;
		[box.layer addSublayer:picture];
		[self addSubview:box];
		[_boxes addObject:box];
		[_pictures addObject:picture];
	}
	_time = MakeLabel(CGRectMake(960 - 200, kBottom - kSelH - 2 * kBorder - 10.08 - 38, 400, 38), Roboto(31.92), [UIColor whiteColor], nil);
	_time.textAlignment = NSTextAlignmentCenter;
	_time.layer.shadowColor = [UIColor blackColor].CGColor;
	_time.layer.shadowOpacity = 0.8;
	_time.layer.shadowRadius = 2;
	_time.layer.shadowOffset = CGSizeMake(0, 1);
	[self addSubview:_time];
	__weak SeekPreview *weakSelf = self;
	YTLoadStoryboard(videoID, ^(YTStoryboard *storyboard) {
		SeekPreview *p = weakSelf;
		if(!p) return;
		p->_storyboard = storyboard;
		if(p->_shown) [p showAt:p->_seconds length:p->_length];
	});
	return self;
}

- (void)showAt:(double)seconds length:(double)length
{
	_seconds = seconds;
	_length = length;
	_shown = YES;
	_time.text = timeText(seconds);
	if(!_storyboard) { self.hidden = YES; return; }   // not in yet, or none: the bar alone, as before
	self.hidden = NO;
	NSInteger middle = [_storyboard frameAt:seconds length:length];
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	for(NSInteger i = 0; i < 7; i++)
	{
		NSInteger frame = middle + i - 3;
		UIView *box = _boxes[i];
		box.hidden = frame < 0 || frame >= (NSInteger)_storyboard.count;
		if(box.hidden) continue;
		[self draw:(NSUInteger)frame into:_pictures[i]];
	}
	[CATransaction commit];
}

- (void)hide
{
	_shown = NO;
	self.hidden = YES;
}

- (void)draw:(NSUInteger)frame into:(CALayer *)picture
{
	CGRect rect;
	NSString *url = [_storyboard sheetURLFor:frame rect:&rect];
	UIImage *sheet = _sheets[url];
	picture.contents = nil;
	if(!sheet) { [self ask:url]; return; }
	CGSize size = sheet.size;
	picture.contents = (id)sheet.CGImage;
	picture.contentsRect = CGRectMake(rect.origin.x / size.width, rect.origin.y / size.height, rect.size.width / size.width, rect.size.height / size.height);
}

- (void)ask:(NSString *)url
{
	if([_asked containsObject:url]) return;
	[_asked addObject:url];
	__weak SeekPreview *weakSelf = self;
	[[[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:url] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		// Decoded here into a bitmap, off the main thread.
		UIImage *image = data ? [UIImage imageWithData:data] : nil;
		if(image)
		{
			UIGraphicsBeginImageContextWithOptions(image.size, YES, 1);
			[image drawAtPoint:CGPointZero];
			image = UIGraphicsGetImageFromCurrentImageContext();
			UIGraphicsEndImageContext();
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			SeekPreview *p = weakSelf;
			if(!p) return;
			[p->_asked removeObject:url];
			if(!image) { LogLine(@"storyboard sheet failed: %@", error.localizedDescription ?: @"not a picture"); return; }
			p->_sheets[url] = image;
			[p->_sheetOrder addObject:url];
			while(p->_sheetOrder.count > kSheetsKept) { [p->_sheets removeObjectForKey:p->_sheetOrder[0]]; [p->_sheetOrder removeObjectAtIndex:0]; }
			if(p->_shown) [p showAt:p->_seconds length:p->_length];
		});
	}] resume];
}

@end
