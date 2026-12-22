#import "StatsPanel.h"
#import "Style.h"

// From the October 2017 client (24139dc7/app-prod.css) and its player script (tv-player-en_US-vflH3FMIz, B6 and z6):
//   .html5-video-info-panel{background-color:rgba(0,0,0,.7);color:#f1f1f1;margin:20%;position:absolute;top:0}: at
//   (384, 384) on the 1920 wide page (a % margin is of the width), as wide as its widest row; the font is the watch
//   page's (#watch: roboto-regular 24px, measure_2017_player), rows one Roboto line (28.125) high;
//   .html5-video-info-panel-content>div>div{display:inline-block;font-weight:bold;padding:0 .5em;text-align:right;
//   width:10em}: the label, 240 wide plus 12 each side, the value right after it;
//   rows: Video ID / CPN, Viewport, Current / Optimal Res, Volume / Normalized, Codecs, Host, Connection Speed,
//   Network Activity, Buffer Health, Dropped Frames (Shader Info, Color, Protected and the live rows are hidden
//   for a plain video); refreshed every 500 ms;
//   charts (.ytp-horizonchart{display:inline-block;margin:2px;vertical-align:bottom}): 150 columns 2 px wide, 1em
//   high, one sample per refresh, the next column left empty; a sample is drawn in two colours of its band: the
//   band's lower colour over the whole column, the upper one from the bottom as far as the sample is into the band.
//   Bands: Connection Speed and Network Activity (bytes/s; a quarter of these for activity)
//   0 18750 37500 81250 128000 256000 512000 2048000 8192000 32768000 131072000,
//   #000 #d53e4f #f46d43 #fdae61 #fee08b #e6f598 #abdda4 #66c2a5 #3288bd #124588 #fff;
//   Buffer Health (s) 0 15 30 60 90 120, #000 #fdae61 #e6f598 #66c2a5 #3288bd #fff.
//   Values: "<id> / <cpn>", "<w>x<h>", "<current w>x<h>@<fps> / <format's w>x<h>@<fps>", "<v>% / <v>%",
//   "<video codecs> (<itag>) / <audio codecs> (<itag>)", "<host>", "<n> Kbps", "<n> KB", "<n.nn> s",
//   "<dropped>/<total>".
// Not available from AVPlayer, so made from what is: the total frame count (time watched times the frame rate), the
// host (the media server's address from the access log).
static const CGFloat kX = 384, kY = 384, kRow = 28.125, kLabel = 264, kChartW = 300;
#define kColumns 150

@interface HorizonChart : UIView
- (instancetype)initWithBands:(NSArray *)bands colors:(NSArray *)colors;
- (void)add:(double)value;
@end

@implementation HorizonChart {
	NSArray *_bands, *_colors;
	double _values[kColumns];
	int _next;
}

- (instancetype)initWithBands:(NSArray *)bands colors:(NSArray *)colors
{
	if(!(self = [super initWithFrame:CGRectMake(0, 0, kChartW, 24)])) return nil;
	_bands = bands;
	_colors = colors;
	for(int i = 0; i < kColumns; i++) _values[i] = NAN;
	self.opaque = NO;
	self.backgroundColor = [UIColor clearColor];
	return self;
}

- (void)add:(double)value
{
	_values[_next] = value;
	_next = (_next + 1) % kColumns;
	_values[_next] = NAN;   // the gap that shows where the chart is writing
	[self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect
{
	CGContextRef c = UIGraphicsGetCurrentContext();
	CGFloat w = kChartW / kColumns, h = self.bounds.size.height;
	for(int i = 0; i < kColumns; i++)
	{
		double v = _values[i];
		if(isnan(v)) continue;
		NSUInteger e = 0;
		while(e + 2 < _bands.count && [_bands[e + 1] doubleValue] < v) e++;
		double lo = [_bands[e] doubleValue], hi = [_bands[e + 1] doubleValue];
		double f = MIN(1, MAX(0, (v - lo) / (hi - lo)));
		CGContextSetFillColorWithColor(c, [_colors[e] CGColor]);
		CGContextFillRect(c, CGRectMake(i * w, 0, w, h));
		CGContextSetFillColorWithColor(c, [_colors[e + 1] CGColor]);
		CGContextFillRect(c, CGRectMake(i * w, h * (1 - f), w, h * f));
	}
}
@end

static UIColor *hex(NSString *s)
{
	unsigned v = 0;
	[[NSScanner scannerWithString:[s substringFromIndex:1]] scanHexInt:&v];
	if(s.length == 4) return RGB(((v >> 8) & 15) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17);
	return RGB((v >> 16) & 255, (v >> 8) & 255, v & 255);
}

static NSArray *colors(NSString *list)
{
	NSMutableArray *out = [NSMutableArray array];
	for(NSString *s in [list componentsSeparatedByString:@" "]) [out addObject:hex(s)];
	return out;
}

static NSString *attribute(NSString *line, NSString *name)
{
	NSRange r = [line rangeOfString:[name stringByAppendingString:@"="]];
	if(r.location == NSNotFound) return nil;
	NSString *rest = [line substringFromIndex:NSMaxRange(r)];
	if([rest hasPrefix:@"\""])
	{
		NSRange end = [rest rangeOfString:@"\"" options:0 range:NSMakeRange(1, rest.length - 1)];
		return end.location == NSNotFound ? nil : [rest substringWithRange:NSMakeRange(1, end.location - 1)];
	}
	NSRange comma = [rest rangeOfString:@","];
	return comma.location == NSNotFound ? rest : [rest substringToIndex:comma.location];
}

static NSString *itagOf(NSString *url)
{
	NSRange r = [url rangeOfString:@"/itag/"];
	if(r.location == NSNotFound) return nil;
	NSString *rest = [url substringFromIndex:NSMaxRange(r)];
	return [rest componentsSeparatedByString:@"/"][0];
}

@implementation StatsPanel {
	NSString *_videoID, *_cpn;
	NSMutableArray *_values;   // UILabel per row
	HorizonChart *_speed, *_activity, *_buffer;
	NSTimer *_timer;
	long long _lastBytes;
}

- (instancetype)initWithVideoID:(NSString *)videoID
{
	if(!(self = [super initWithFrame:CGRectMake(kX, kY, 0, 0)])) return nil;
	_videoID = [videoID copy];
	// A client playback nonce like the player's: 16 characters of the URL-safe base64 alphabet.
	NSString *abc = @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
	NSMutableString *cpn = [NSMutableString string];
	for(int i = 0; i < 16; i++) [cpn appendFormat:@"%C", [abc characterAtIndex:arc4random_uniform(64)]];
	_cpn = cpn;
	self.backgroundColor = RGBA(0, 0, 0, 0.7);
	self.userInteractionEnabled = NO;
	self.hidden = YES;
	_lastBytes = -1;

	NSArray *labels = @[@"Video ID / CPN", @"Viewport", @"Current / Optimal Res", @"Volume / Normalized", @"Codecs", @"Host",
		@"Connection Speed", @"Network Activity", @"Buffer Health", @"Dropped Frames"];
	NSArray *speedBands = @[@0, @18750, @37500, @81250, @128000, @256000, @512000, @2048000, @8192000, @32768000, @131072000];
	NSMutableArray *activityBands = [NSMutableArray array];
	for(NSNumber *b in speedBands) [activityBands addObject:@(b.doubleValue / 4)];
	NSArray *rateColors = colors(@"#000 #d53e4f #f46d43 #fdae61 #fee08b #e6f598 #abdda4 #66c2a5 #3288bd #124588 #fff");
	_speed = [[HorizonChart alloc] initWithBands:speedBands colors:rateColors];
	_activity = [[HorizonChart alloc] initWithBands:activityBands colors:rateColors];
	_buffer = [[HorizonChart alloc] initWithBands:@[@0, @15, @30, @60, @90, @120] colors:colors(@"#000 #fdae61 #e6f598 #66c2a5 #3288bd #fff")];
	_values = [NSMutableArray array];
	for(NSUInteger i = 0; i < labels.count; i++)
	{
		UILabel *l = MakeLabel(CGRectMake(12, i * kRow, 240, kRow), RobotoBold(24), RGB(241, 241, 241), labels[i]);
		l.textAlignment = NSTextAlignmentRight;
		[self addSubview:l];
		UILabel *v = MakeLabel(CGRectMake(kLabel, i * kRow, 0, kRow), Roboto(24), RGB(241, 241, 241), nil);
		[self addSubview:v];
		[_values addObject:v];
		HorizonChart *chart = i == 6 ? _speed : i == 7 ? _activity : i == 8 ? _buffer : nil;
		if(chart)
		{
			// inline-block, margin 2, its bottom on the line's
			chart.frame = CGRectMake(kLabel + 2, (i + 1) * kRow - 2 - 24, kChartW, 24);
			[self addSubview:chart];
		}
	}
	return self;
}

- (BOOL)shown { return !self.hidden; }

- (void)setShown:(BOOL)shown
{
	self.hidden = !shown;
	[_timer invalidate];
	_timer = nil;
	if(!shown) return;
	[self refresh];
	_timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
}

- (void)removeFromSuperview
{
	[_timer invalidate];
	_timer = nil;
	[super removeFromSuperview];
}

// The master's variant whose playlist AVPlayer is reading (by its url), and the audio rendition it names.
- (void)variantFor:(NSString *)uri line:(NSString **)line audioURL:(NSString **)audioURL
{
	NSArray *lines = [self.master componentsSeparatedByString:@"\n"];
	for(NSUInteger i = 0; i + 1 < lines.count; i++)
		if([lines[i] hasPrefix:@"#EXT-X-STREAM-INF"] && [lines[i + 1] isEqualToString:uri]) { *line = lines[i]; break; }
	NSString *group = *line ? attribute(*line, @"AUDIO") : nil;
	for(NSString *l in lines)
		if(group && [l hasPrefix:@"#EXT-X-MEDIA"] && [attribute(l, @"GROUP-ID") isEqualToString:group]) { *audioURL = attribute(l, @"URI"); break; }
}

- (void)refresh
{
	AVPlayerItem *item = self.player.currentItem;
	NSArray *events = item.accessLog.events;
	AVPlayerItemAccessLogEvent *last = events.lastObject;

	long long bytes = 0, dropped = 0; double watched = 0;
	for(AVPlayerItemAccessLogEvent *e in events)
	{
		if(e.numberOfBytesTransferred > 0) bytes += e.numberOfBytesTransferred;
		if(e.numberOfDroppedVideoFrames > 0) dropped += e.numberOfDroppedVideoFrames;
		if(e.durationWatched > 0) watched += e.durationWatched;
	}
	long long delta = _lastBytes >= 0 ? MAX(0, bytes - _lastBytes) : 0;
	_lastBytes = bytes;

	NSString *line = nil, *audioURL = nil;
	if(last.URI) [self variantFor:last.URI line:&line audioURL:&audioURL];
	double fps = [attribute(line, @"FRAME-RATE") doubleValue];
	NSString *fpsText = fps > 1 ? [NSString stringWithFormat:@"@%.0f", fps] : @"";

	CGSize size = item.presentationSize;
	NSString *res = [NSString stringWithFormat:@"%.0fx%.0f%@", size.width, size.height, fpsText];
	if(attribute(line, @"RESOLUTION")) res = [res stringByAppendingFormat:@" / %@%@", attribute(line, @"RESOLUTION"), fpsText];

	NSString *codecs = @"";
	NSArray *cs = [attribute(line, @"CODECS") componentsSeparatedByString:@","];
	if(cs.count)
	{
		NSString *v = itagOf(last.URI), *a = itagOf(audioURL);
		codecs = [NSString stringWithFormat:@"%@%@", cs[0], v ? [NSString stringWithFormat:@" (%@)", v] : @""];
		if(cs.count > 1) codecs = [codecs stringByAppendingFormat:@" / %@%@", cs[1], a ? [NSString stringWithFormat:@" (%@)", a] : @""];
	}

	double now = CMTimeGetSeconds(item.currentTime), buffered = 0;
	for(NSValue *r in item.loadedTimeRanges)
	{
		CMTimeRange t = r.CMTimeRangeValue;
		double s = CMTimeGetSeconds(t.start), e = s + CMTimeGetSeconds(t.duration);
		if(now >= s - 0.5 && now <= e) buffered = MAX(buffered, e - now);
	}
	double bitrate = last.observedBitrate > 0 ? last.observedBitrate : 0;   // bits/s
	long long total = fps > 1 ? (long long)llround(watched * fps) : 0;
	int volume = (int)lround(self.player.volume * 100);

	NSArray *texts = @[
		[NSString stringWithFormat:@"%@ / %@", _videoID, _cpn],
		[NSString stringWithFormat:@"%.0fx%.0f", self.superview.bounds.size.width, self.superview.bounds.size.height],
		res,
		[NSString stringWithFormat:@"%d%% / %d%%", volume, volume],
		codecs,
		last.serverAddress ?: @"",
		[NSString stringWithFormat:@"%.0f Kbps", bitrate / 1024],
		[NSString stringWithFormat:@"%.0f KB", delta / 1024.0],
		[NSString stringWithFormat:@"%.2f s", buffered],
		total ? [NSString stringWithFormat:@"%lld/%lld", dropped, total] : @"-",
	];
	[_speed add:bitrate / 8];
	[_activity add:delta / 0.5];
	[_buffer add:buffered];

	CGFloat width = 0;
	for(NSUInteger i = 0; i < texts.count; i++)
	{
		UILabel *v = _values[i];
		v.text = texts[i];
		CGFloat x = kLabel + (i >= 6 && i <= 8 ? kChartW + 4 : 0);
		CGFloat w = ceil([v sizeThatFits:CGSizeMake(2000, kRow)].width);
		v.frame = CGRectMake(x, i * kRow, w, kRow);
		width = MAX(width, x + w);
	}
	// Shrink to fit, as wide as the page leaves between the 20 % margins at most.
	self.frame = CGRectMake(kX, kY, MIN(width, 1920 - 2 * kX), texts.count * kRow);
}

@end
