#import "BufferLimit.h"
#import "Player.h"
#import <AVFoundation/AVFoundation.h>
#import "Style.h"
#import "YTData.h"
#import "SabrStream.h"
#import "Pivot.h"
#import "StatsPanel.h"
#import "QualityDialog.h"
#import "SabrServer.h"
#import "EndScreen.h"
#import "SeekPreview.h"
#import "Log.h"

// Measures (measure, run "esc,down,enter": state_2_enter.json, the watch page of the February
// 2018 build with its controls present but hidden, and app-prod.css):
//   page black; the loading spinner (div#spinner.bed-spinner): 8 dots 28.08 (1.17em) rgb(203,203,203), round, in a
//   128x128 box at (896, 412); each dot fades on a 0.72 s cycle ("fade1".."fade8", ease), one eighth apart;
//   title card (div.title-card.watch-title-tray): 1920x388 at the top, gradient rgba(0,0,0,.75) to transparent
//   downwards, shown and hidden by opacity over 0.25 s ("transition: transform 0.25s, opacity 0.25s");
//     avatar 132x132 at (84, 62.4), round; text from x 258, 1555 wide; title (.player-video-title) Roboto 46.46px
//     (1.936em of 24px) white, one line with ellipsis; details (.player-video-details) Roboto 34.92px
//     rgba(255,255,255,.7), the parts inline with 1em right margin;
//   transport controls (div#transport-controls.fresh-transport-controls): 1920x714 at y 390, gradient black at
//   the bottom to transparent at the top, same 0.25 s fade;
//     elapsed time 145.9x38 at (96, 712.8), total at (1650.1, 712.8): Roboto 31.2px white, centred;
//     progress bar line 1396.3x5.8 at (247.9, 730.8): background rgba(255,255,255,.45), played rgb(223,35,35)
//     (#df2323), loaded rgb(185,185,185); disc 24x24 rgb(250,250,250), round, centred on the played end (its
//     left edge 6 before the line's start at 0:00, y 721.7);
//     buttons 77.3x80.6 at y 774.3: previous x 776.9, play/pause x 921.4, next x 1065.8; glyph (youtube-icons)
//     33.6px rgba(255,255,255,.7) 23.52 below the top, centred; radius 2; disabled ones opacity .45; the focused
//     one rgba(255,255,255,.5) behind a white glyph, with its name under it (span: Roboto 23.52px white, 164.6
//     wide; its place comes from the CSS margins, not measured: no button had the focus in the measuring run);
//     "More Options" 176.8x70.5 at (139.2, 780.1), its label Roboto 23.28px white at (157.7, 803.2) 139.8x40.3.
// The second button row (measure_2017_player, the October 2017 build signed in with a TV's
// account, run "home,enter,wait,down,left,left,enter,right...": state_3_down, state_6_enter, state_7_right,
// state_8_right; app-prod.css):
//   Down from the video focuses the buttons (Play); disabled buttons are skipped; Left from Play reaches "More
//   Options", whose Select swaps the row for: captions x 415.78, like 560.23, dislike 704.69, subscribe
//   (icon-logo-lozenge) 849.14, report (flag) 993.59, send feedback 1138.05, audio channels 1282.5, stats for nerds
//   (bug_report) 1426.95, all 77.27x80.62 at y 774.31 like the first row; "More Options" itself gets the focused
//   look (rgba(255,255,255,.5) behind it) when focused;
//   a focused button's name (span) is 164.62x52.41 at (button x - 42.33, 866.09), Roboto 23.52px white; disabled
//   buttons hide it;
//   a selected like, dislike or captions glyph is #2793e6, a selected subscribe glyph #f00 (these rules come after
//   the focused colour in the CSS, so they stay when focused); subscribe's name is then "Subscribed".
//   Signed in, like, dislike and subscribe are enabled (the measuring run had them disabled only because its video
//   had not loaded); signed out this port leaves them disabled (not measured). Captions, report and audio channels
//   were disabled in the run and stay disabled here.
// Here the second row holds only what works: Quality and Stats for nerds, placed under Play. Previous is left out,
// and Next (the video YouTube would play next) shows once it is known.
// The February 2018 build (17499bfb) puts a Quality button first in that row when its enable_quality_selector flag is
// on (measure_2018_quality, state_7_right: then every button sits 72.22 further right: quality 343.55, captions 488,
// like 632.45, dislike 776.91, subscribe 921.36, report 1065.81, feedback 1210.27, audio channels 1354.72, stats
// 1499.17). Its glyph is icon-hd (\e993); it is drawn selected (#2793e6) while the picture is at the video's best
// quality and that is 720p or more (17499bfb app-prod.js, vS.t4). Select pauses and opens QualityDialog; a choice
// reloads the stream at the same time with a master for that quality (YTMasterFor), and the video plays on.
// Auto is AVPlayer's own switching. As YouTube's player keeps its bandwidth estimate between videos, the last
// measured throughput (the access log's observedBitrate, kept in the defaults) picks the variant AVPlayer starts on,
// so a fast connection starts high instead of on 360p (AVPlayer buffers minutes ahead on a fast line, so a late
// switch up shows only after that buffer); the first video ever starts on what 3 Mbit/s allows. The estimate kept is
// the mean of the old one and the new measure, so one slow server does not start the next video low.
// Catching up (Auto): iOS 8's AVPlayer buffers without a limit (a soak test, 2026-12-07, saw 900 s of 240p ahead
// after a slow start and 160 s of 720p while it was already loading 1080p), so a switch up it makes shows only
// minutes later. Every 10 s, when AVPlayer is loading a higher variant than the picture shows and 20 s or more is
// buffered, the stream is reloaded from the same time with that variant first (a second or two of loading), at most
// once every 30 s. Not measured: whether the row swap animates (instant here).
// Not measured: the title's and details' exact y (the measuring run had no video data, so the title was empty;
// placed from the CSS: title from y 57.8, details one line lower), how long the controls stay up (the 2018 code
// keeps it in a timer this port could not read out of the minified script; 5 s here), and how far a seek goes (10 s
// here). As in the 2018 client, seeking is after moving up to the progress bar (see below).
static const CGFloat kLineX = 247.9, kLineY = 730.8, kLineW = 1396.3, kLineH = 5.8;
// Two layers, so it is always clear what Left and Right do: the buttons (the default; Left/Right move the focus) and,
// Up from them, the progress bar (Left/Right seek). On the bar the buttons lose their focus look and the bar takes the
// 2017 client's focused look (24139dc7 app-prod.css ".progress-bar.focused"): the line 0.5em (12) high, 0.2em (4.8)
// higher; the disc 1.75em (42) white with a 1em (24) #b9b9b9 disc inside, 0.85em (20.4) above the line's top. Not
// measured (no run focused the bar): the disc's left edge; it is kept centred where the small disc's centre is.
// Arrows pressed while the controls are hidden only bring them up, and they come back on the buttons layer.
// A third layer, Down from the buttons: the suggestions (Pivot.m, measured from the October 2017 client); the
// controls fade out, Left/Right move along the row, Select plays the tile, Up goes back to the buttons. Not
// measured: how long the controls stay while on the suggestions (they stay until Up here).
// Resume: a video starts where the account left it (YTVideo startSeconds), sought once the item is ready, as the
// 2018 client started its watch at the endpoint's start time.
// Seeking on the bar shows the storyboard's frames over it (SeekPreview) until the bar or the controls go.
// The end (autoplay on in Settings, and a next video): the 2018 client's end screen instead of closing (EndScreen):
// the last frame stays under it, the suggestions row under it half see-through; "Up next in N" counts down and plays
// the next video at 0 (YouTube's autoplay video and countdown, else the first suggestion and 5 s). Select or Play
// plays it now; Left, Right and Up stop the countdown; Down stops it and goes to the suggestions (Up back to the
// tile); Menu closes the player. Autoplay off: the player closes at the end, as before.
static const CGFloat kBarLineH = 12, kBarDisc = 42;
static const NSTimeInterval kControlsTime = 5, kSeekStep = 10;
static const double kBufferMost = 60;   // see BufferLimit.h

// One transport button: glyph (the bundled February 2018 icon font), name under it when focused, x in the page.
typedef struct { __unsafe_unretained NSString *glyph, *name, *selectedName; CGFloat x; BOOL enabled; } ButtonSpec;
enum { kQuality = 0, kStats = 1 };   // indexes in the second row (only what works here: no like, captions, report ...)
static NSString *const kBandwidthKey = @"BandwidthEstimate";
static const double kFirstEstimate = 3e6;

static NSString *firstMatchIn(NSString *text, NSString *pattern)
{
	if(!text) return nil;
	NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
	NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
	return m ? [text substringWithRange:[m rangeAtIndex:1]] : nil;
}

static NSString *timeText(double t)
{
	if(!isfinite(t) || t < 0) t = 0;
	long s = (long)t;
	return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60]
		: [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

@implementation Player {
	YTVideo *_video;
	AVPlayer *_player;
	AVPlayerLayer *_layer;
	SabrStream *_sabr;   // the live stream (its local HTTP server), or a SabrServer alone; retained for the whole of playback
	double _seconds;     // length from the player response, a fallback while the HLS duration is unknown
	UIView *_spinner;
	UIView *_titleCard, *_transport;
	UIImageView *_avatar;
	UILabel *_elapsed, *_total, *_message;
	UIView *_line, *_loaded, *_played, *_disc, *_discInner;
	CGFloat _playedW, _loadedW;
	UIView *_playButton, *_moreButton;
	UILabel *_playGlyph, *_buttonName;
	NSArray *_rows[2];       // the buttons of each row (first: previous, play/pause, next; second: under "More Options")
	ButtonSpec _specs[2][3]; // their strings are literals, so not retained
	int _rowCount[2], _row, _focus;   // _focus: index in the row, -1 for "More Options"
	BOOL _onBar;                      // Left and Right seek (after Up) instead of moving the button focus
	BOOL _onPivot;                    // on the suggestions (after Down from the buttons)
	Pivot *_pivot;
	BOOL _selected[3];                // second row: quality is drawn selected at the video's best
	NSTimer *_tick;
	StatsPanel *_stats;   // Stats for nerds
	NSString *_fullMaster;    // the visionOS route's whole master (all qualities); nil on SABR
	int _quality;             // the chosen height, 0 for Auto
	double _resumeAt;         // after a quality change: where to seek once the new item is ready; -1 none
	int _reloads;             // items made after the first (each gets its own master URL)
	NSDate *_lastCatchUp;
	int _recoveries;          // on the SABR route: 12 s without progress, so many times
	__weak AVPlayerItem *_limited;   // the item whose buffer has its limit
	QualityDialog *_qualityDialog;
	__weak AVPlayerItem *_loggedItem;   // the item whose access log _events counts
	NSUInteger _events; int _shownHeight;   // access log events and picture height already logged
	int _ticks;               // update calls, for the playback line every 10 s
	NSDate *_hideAt;          // when the controls go away; nil while they stay (paused, loading)
	BOOL _controlsShown, _started, _ended, _paused;
	SeekPreview *_preview;
	YTVideo *_autoplay;       // the video the end screen offers; nil until /next answers
	NSInteger _countDown;
	EndScreen *_endScreen;    // at the end, while autoplay is on
	BOOL _leaving;            // the next video was asked for
	double _lastNow;          // the time at the last update, and how many updates in a row it stood still
	int _stuckTicks;
	double _seekTo;           // where the bar is being moved to, sought once the presses stop; -1 none
	NSUInteger _seekPress;
}

static UIView *gradient(CGRect frame, BOOL downwards, CGFloat alpha)
{
	UIView *v = [[UIView alloc] initWithFrame:frame];
	CAGradientLayer *g = [CAGradientLayer layer];
	g.frame = v.bounds;
	UIColor *dark = [UIColor colorWithWhite:0 alpha:alpha], *clear = [UIColor colorWithWhite:0 alpha:0];
	g.colors = downwards ? @[(id)dark.CGColor, (id)clear.CGColor] : @[(id)clear.CGColor, (id)dark.CGColor];
	[v.layer addSublayer:g];
	return v;
}

- (UIView *)spinnerView
{
	// The CSS's eight dot positions (em of 24px) in the 128x128 box; dot N fades with fade(9-N), and fadeK is fade1
	// started (K-1)/8 of the cycle later.
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(896, 412, 128, 128)];
	CGFloat d = 28.08, a = 14.64, m = 50.16, far = 128 - d - a, end = 128 - d;
	CGPoint at[8] = {{0, m}, {a, a}, {m, 0}, {far, a}, {end, m}, {far, far}, {m, end}, {a, far}};
	for(int i = 0; i < 8; i++)
	{
		UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(at[i].x, at[i].y, d, d)];
		dot.backgroundColor = RGB(203, 203, 203);
		dot.layer.cornerRadius = d / 2;
		CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
		fade.values = @[@0, @1, @0];
		fade.keyTimes = @[@0, @0.5, @1];
		CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionDefault];
		fade.timingFunctions = @[ease, ease];
		fade.duration = 0.72;
		fade.repeatCount = HUGE_VALF;
		fade.timeOffset = (8 - i - 1) * 0.72 / 8;   // dot i+1 uses fade(8-i)
		[dot.layer addAnimation:fade forKey:@"fade"];
		[box addSubview:dot];
	}
	return box;
}

- (UIView *)button:(NSString *)glyph x:(CGFloat)x enabled:(BOOL)enabled
{
	UIView *b = [[UIView alloc] initWithFrame:CGRectMake(x, 774.3 - 390, 77.3, 80.6)];   // in the transport view, which starts at y 390
	b.layer.cornerRadius = 2;
	b.alpha = enabled ? 1 : 0;   // what cannot be used is not shown
	UILabel *g = MakeLabel(CGRectMake(0, 23.52, 77.3, 40), Icons(33.6), RGBA(255, 255, 255, 0.7), glyph);
	g.textAlignment = NSTextAlignmentCenter;
	[b addSubview:g];
	[_transport addSubview:b];
	return b;
}

- (void)makeRow:(int)row specs:(const ButtonSpec *)specs count:(int)count
{
	NSMutableArray *views = [NSMutableArray array];
	for(int i = 0; i < count; i++)
	{
		_specs[row][i] = specs[i];
		[views addObject:[self button:specs[i].glyph x:specs[i].x enabled:specs[i].enabled]];
	}
	_rows[row] = views;
	_rowCount[row] = count;
}

// Draws the shown row, the focus, the selected toggles and the focused button's name.
- (void)drawButtons
{
	for(int r = 0; r < 2; r++)
		for(int i = 0; i < _rowCount[r]; i++)
		{
			UIView *b = _rows[r][i];
			b.hidden = r != _row;
			BOOL focused = r == _row && i == _focus && !_onBar;
			UIColor *color = focused ? [UIColor whiteColor] : RGBA(255, 255, 255, 0.7);
			if(r == 1 && _selected[i]) color = RGB(39, 147, 230);
			((UILabel *)b.subviews[0]).textColor = color;
			b.backgroundColor = focused ? RGBA(255, 255, 255, 0.5) : nil;
		}
	_moreButton.backgroundColor = _focus < 0 && !_onBar ? RGBA(255, 255, 255, 0.5) : nil;
	_buttonName.hidden = _focus < 0 || _onBar;
	if(!_onBar) [_preview hide];
	[self drawBar];
	if(_focus < 0) return;
	ButtonSpec s = _specs[_row][_focus];
	_buttonName.text = _row == 1 && _selected[_focus] && s.selectedName ? s.selectedName : s.name;
	if(_row == 0 && _focus == 1) _buttonName.text = _paused ? @"Play" : @"Pause";
	_buttonName.frame = CGRectMake(s.x - 42.33, 866.09 - 390, 164.62, 52.41);
}

// The progress bar, focused (on the bar layer) or not.
- (void)drawBar
{
	CGFloat top = 390, h = _onBar ? kBarLineH : kLineH, y = kLineY - top - (_onBar ? 4.8 : 0);
	_line.frame = CGRectMake(kLineX, y, kLineW, h);
	_loaded.frame = CGRectMake(kLineX, y, _loadedW, h);
	_played.frame = CGRectMake(kLineX, y, _playedW, h);
	CGFloat d = _onBar ? kBarDisc : 24, centre = kLineX + 6 + _playedW;
	_disc.frame = CGRectMake(centre - d / 2, _onBar ? kLineY - top - 20.4 : 721.7 - top, d, d);
	_disc.layer.cornerRadius = d / 2;
	_discInner.hidden = !_onBar;
	_discInner.frame = CGRectMake(9, 9, 24, 24);
}

// Moves the focus to the next enabled button left or right; "More Options" is left of every row.
- (void)moveFocus:(int)step
{
	int i = _focus;
	do {
		i += step;
		if(i < -1 || i >= _rowCount[_row]) return;
	} while(i >= 0 && !_specs[_row][i].enabled);
	_focus = i;
	[self drawButtons];
}

- (void)selectFocused
{
	if(_focus < 0) _row = 1 - _row;   // "More Options" swaps the rows and keeps the focus
	else if(_row == 0) { if(_focus == 2) [self playNext:_autoplay]; else [self setPaused:!_paused]; return; }
	else if(_focus == kStats) [_stats setShown:!_stats.shown];
	else if(_focus == kQuality) { [self openQuality]; return; }
	[self drawButtons];
}

// The height on the screen now.
- (int)playingHeight
{
	return (int)lround(_player.currentItem.presentationSize.height);
}

- (void)openQuality
{
	if(!_fullMaster || _qualityDialog) return;
	BOOL wasPaused = _paused;
	[_player pause];
	_hideAt = nil;
	[self setControlsShown:NO];
	_qualityDialog = [[QualityDialog alloc] initWithHeights:YTMasterHeights(_fullMaster) chosen:_quality playing:[self playingHeight]];
	__weak Player *weakSelf = self;
	_qualityDialog.onClose = ^(int height) { [weakSelf closeQuality:height wasPaused:wasPaused]; };
	[self addSubview:_qualityDialog];
}

- (void)closeQuality:(int)height wasPaused:(BOOL)wasPaused
{
	_qualityDialog = nil;
	if(height >= 0 && height != _quality) [self setQuality:height];
	[self setPaused:NO];   // the client plays on after the dialog
	[self showControls];
}

// The last throughput AVPlayer measured, kept for the next video's start.
- (void)saveBandwidth
{
	double bitrate = 0;
	for(AVPlayerItemAccessLogEvent *e in _player.currentItem.accessLog.events) if(e.observedBitrate > 0) bitrate = e.observedBitrate;
	double old = [[NSUserDefaults standardUserDefaults] doubleForKey:kBandwidthKey];
	if(bitrate > 0) [[NSUserDefaults standardUserDefaults] setDouble:old > 0 ? (old + bitrate) / 2 : bitrate forKey:kBandwidthKey];
}

- (double)bandwidthEstimate
{
	double b = [[NSUserDefaults standardUserDefaults] doubleForKey:kBandwidthKey];
	return b > 0 ? b : kFirstEstimate;
}

// A new item on a master for the quality, from the same time.
- (void)setQuality:(int)height
{
	SabrServer *server = (SabrServer *)_sabr;
	if(![server isKindOfClass:[SabrServer class]] || !_player.currentItem) return;
	[self saveBandwidth];
	_quality = height;
	LogLine(@"quality %@: %@ from %.0fs", _video.videoID, height ? [NSString stringWithFormat:@"%dp", height] : @"Auto",
		CMTimeGetSeconds(_player.currentItem.currentTime));
	[self reloadWithMaster:YTMasterFor(_fullMaster, height, [self bandwidthEstimate])];
}

// A new item on the master, from the current time (sought once it is ready).
- (void)reloadWithMaster:(NSString *)master
{
	SabrServer *server = (SabrServer *)_sabr;
	_resumeAt = CMTimeGetSeconds(_player.currentItem.currentTime);
	_lastCatchUp = [NSDate date];
	server.master = master;
	NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/master.m3u8?r=%d", server.port, ++_reloads]];
	[_player replaceCurrentItemWithPlayerItem:[AVPlayerItem playerItemWithURL:url]];
}

// See "Catching up" at the top.
- (void)catchUp:(AVPlayerItem *)item at:(double)now
{
	if(_quality || !_fullMaster || _paused || _resumeAt >= 0 || item.status != AVPlayerItemStatusReadyToPlay) return;
	if(_lastCatchUp && [_lastCatchUp timeIntervalSinceNow] > -30) return;
	double bandwidth = 0;
	int loading = YTMasterVariantHeight(_fullMaster, [item.accessLog.events.lastObject URI], &bandwidth);
	int shown = [self playingHeight], ahead = (int)[self bufferedAhead:item at:now];
	if(loading <= shown || ahead < 20) return;
	LogLine(@"catch up %@ t=%.0f: picture %dp, loading %dp, %ds buffered", _video.videoID, now, shown, loading, ahead);
	// the variant AVPlayer is loading first: what fits in 3/4 of a little over its BANDWIDTH
	[self reloadWithMaster:YTMasterFor(_fullMaster, 0, bandwidth / 0.75 + 1)];
}

- (double)bufferedAhead:(AVPlayerItem *)item at:(double)now
{
	double ahead = 0;
	for(NSValue *v in item.loadedTimeRanges)
	{
		CMTimeRange r = v.CMTimeRangeValue;
		double s = CMTimeGetSeconds(r.start), e = s + CMTimeGetSeconds(r.duration);
		if(now >= s - 0.5 && now <= e) ahead = MAX(ahead, e - now);
	}
	return ahead;
}

- (instancetype)initWithFrame:(CGRect)frame video:(YTVideo *)video
{
	if(!(self = [super initWithFrame:frame])) return nil;
	_video = video;
	_seekTo = -1;
	_resumeAt = video.startSeconds > 0 ? video.startSeconds : -1;
	if(_resumeAt > 0) LogLine(@"resume %@ at %.0fs (watched %ld%%)", video.videoID, _resumeAt, (long)video.watched);
	self.backgroundColor = [UIColor blackColor];
	_layer = [AVPlayerLayer layer];
	_layer.frame = self.bounds;
	_layer.videoGravity = AVLayerVideoGravityResizeAspect;
	[self.layer addSublayer:_layer];
	_spinner = [self spinnerView];
	[self addSubview:_spinner];
	_stats = [[StatsPanel alloc] initWithVideoID:video.videoID];   // over the video, under the controls (z-index 1)
	[self addSubview:_stats];
	_message = MakeLabel(CGRectMake(192, 500, 1536, 50), Roboto(36), RGB(241, 241, 241), nil);
	_message.textAlignment = NSTextAlignmentCenter;
	[self addSubview:_message];

	_titleCard = gradient(CGRectMake(0, 0, 1920, 388), YES, 0.75);
	[self addSubview:_titleCard];
	_avatar = [[UIImageView alloc] initWithFrame:CGRectMake(84, 62.4, 132, 132)];
	_avatar.layer.cornerRadius = 66;
	_avatar.clipsToBounds = YES;
	[_titleCard addSubview:_avatar];
	UILabel *title = MakeLabel(CGRectMake(258, 57.8, 1555, 56), Roboto(46.46), [UIColor whiteColor], video.title);
	title.lineBreakMode = NSLineBreakByTruncatingTail;
	[_titleCard addSubview:title];
	// The details: each part inline, 1em (34.92) apart.
	CGFloat x = 258;
	for(NSString *part in @[video.channel ?: @"", video.views ?: @"", video.age ?: @""])
	{
		if(!part.length) continue;
		UILabel *l = MakeLabel(CGRectZero, Roboto(34.92), RGBA(255, 255, 255, 0.7), part);
		[l sizeToFit];
		l.frame = CGRectMake(x, 120, MIN(l.bounds.size.width, 1813 - x), 42);
		[_titleCard addSubview:l];
		x += l.bounds.size.width + 34.92;
	}
	_pivot = [[Pivot alloc] initWithFrame:CGRectMake(0, 0, 1920, 1080)];
	YTWatchNext(video.videoID, ^(NSString *url, NSArray *related, YTVideo *autoplay, NSInteger countDown) {
		if(url) YTImage(url, ^(UIImage *img) { _avatar.image = img; });
		_pivot.videos = related;
		_autoplay = autoplay ?: related.firstObject;
		_countDown = countDown > 0 ? countDown : 5;
		if(_autoplay) { _specs[0][2].enabled = YES; [_rows[0][2] setAlpha:1]; }   // Next plays it
		LogLine(@"next %@: %lu suggestions, autoplay %@ (%@) in %lds", video.videoID, (unsigned long)related.count,
			_autoplay.videoID, autoplay ? @"YouTube's" : @"first suggestion", (long)_countDown);
		if(!_endScreen) [self showLayers:NO];
	});

	// Children of the transport view are placed in page coordinates, less its own top (390).
	_transport = gradient(CGRectMake(0, 390, 1920, 714), NO, 1);
	[self addSubview:_transport];
	CGFloat top = 390;
	_elapsed = MakeLabel(CGRectMake(96, 712.8 - top, 145.9, 38), Roboto(31.2), [UIColor whiteColor], @"0:00");
	_total = MakeLabel(CGRectMake(1650.1, 712.8 - top, 145.9, 38), Roboto(31.2), [UIColor whiteColor], @"0:00");
	_elapsed.textAlignment = _total.textAlignment = NSTextAlignmentCenter;
	[_transport addSubview:_elapsed];
	[_transport addSubview:_total];
	_line = [[UIView alloc] initWithFrame:CGRectMake(kLineX, kLineY - top, kLineW, kLineH)];
	_line.backgroundColor = RGBA(255, 255, 255, 0.45);
	[_transport addSubview:_line];
	_loaded = [[UIView alloc] initWithFrame:CGRectMake(kLineX, kLineY - top, 0, kLineH)];
	_loaded.backgroundColor = RGB(185, 185, 185);
	[_transport addSubview:_loaded];
	_played = [[UIView alloc] initWithFrame:CGRectMake(kLineX, kLineY - top, 0, kLineH)];
	_played.backgroundColor = RGB(223, 35, 35);
	[_transport addSubview:_played];
	_disc = [[UIView alloc] initWithFrame:CGRectMake(kLineX - 6, 721.7 - top, 24, 24)];
	_disc.backgroundColor = RGB(250, 250, 250);
	_disc.layer.cornerRadius = 12;
	[_transport addSubview:_disc];
	_discInner = [[UIView alloc] init];
	_discInner.backgroundColor = RGB(185, 185, 185);
	_discInner.layer.cornerRadius = 12;
	[_disc addSubview:_discInner];
	ButtonSpec first[] = {
		{@"\ue94f", @"Previous", nil, 776.91, NO},   // icon-player-prev
		{@"\ue94d", @"Pause", nil, 921.36, YES},     // icon-player-pause (play when paused)
		{@"\ue94c", @"Next", nil, 1065.81, NO},      // icon-player-next
	};
	ButtonSpec second[] = {
		{@"\ue993", @"Quality", nil, 776.91, YES},          // icon-hd
		{@"\ue904", @"Stats for nerds", nil, 921.36, YES},  // icon-bug_report
	};
	_moreButton = [[UIView alloc] initWithFrame:CGRectMake(139.19, 780.08 - top, 176.75, 70.53)];
	_moreButton.layer.cornerRadius = 2;
	[_transport addSubview:_moreButton];
	[self makeRow:0 specs:first count:3];
	[self makeRow:1 specs:second count:2];
	_playButton = _rows[0][1];
	_playGlyph = _playButton.subviews[0];
	_buttonName = MakeLabel(CGRectZero, Roboto(23.52), [UIColor whiteColor], nil);
	_buttonName.textAlignment = NSTextAlignmentCenter;
	[_transport addSubview:_buttonName];
	UILabel *more = MakeLabel(CGRectMake(157.7, 803.2 - top, 139.8, 40.3), Roboto(23.28), [UIColor whiteColor], @"More Options");
	more.textAlignment = NSTextAlignmentCenter;
	more.lineBreakMode = NSLineBreakByClipping;   // the measured box is a few pixels narrower than UIKit's Roboto
	[_transport addSubview:more];
	_focus = 1;   // Play
	[self drawButtons];
	_titleCard.alpha = _transport.alpha = 0;
	_preview = [[SeekPreview alloc] initWithVideoID:video.videoID];   // over the transport controls
	[self addSubview:_preview];
	[self addSubview:_pivot];

	[[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
	[[AVAudioSession sharedInstance] setActive:YES error:nil];
	YTStream(video.videoID, ^(id sabrStream, NSURL *url, double seconds, NSString *problem) {
		if(_ended) { [sabrStream declareStreamBad]; return; }   // closed while asking: tear the stream down
		if(!url) { [self fail:problem]; return; }
		[self playURL:url stream:sabrStream seconds:seconds];
	});
	_tick = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(update) userInfo:nil repeats:YES];
	[self showControls];
	return self;
}

// SabrStream serves the video as local HLS (separate audio and video renditions it transmuxed to MPEG-TS), so this is
// just an ordinary AVPlayer on a local master.m3u8. The SabrStream is retained for the whole of playback: releasing it
// stops its HTTP server and the stream. The length comes from the player response as a fallback; the HLS playlists are
// VOD (EXT-X-ENDLIST) so AVPlayer learns the real duration once it loads them.
- (void)playURL:(NSURL *)url stream:(SabrStream *)stream seconds:(double)seconds
{
	_sabr = stream;
	_seconds = seconds;
	__weak Player *weakSelf = self;
	stream.onFailure = ^{ [weakSelf fail:@"This video can't be played."]; };
	if([stream isKindOfClass:[SabrServer class]])
	{
		SabrServer *server = (SabrServer *)stream;
		_fullMaster = server.master;
		server.master = YTMasterFor(_fullMaster, _quality, [self bandwidthEstimate]);
		_stats.master = _fullMaster;
	}
	LogLine(@"play %@: %@ (%.0fs)", _video.videoID, url, seconds);
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	_player = [AVPlayer playerWithPlayerItem:item];
	_layer.player = _player;
	_stats.player = _player;
	[_player play];
}

- (void)fail:(NSString *)problem
{
	if(_endScreen) return;   // the stream was let go at the end on purpose
	LogLine(@"playback %@: %@", _video.videoID, problem);
	_spinner.hidden = YES;
	_message.text = problem;
}

- (void)setControlsShown:(BOOL)shown
{
	if(shown == _controlsShown) return;
	_controlsShown = shown;
	if(!shown) [_preview hide];
	[self showLayers:YES];
}

// The title card, the transport controls and the suggestions as the controls and the layer say.
- (void)showLayers:(BOOL)animated
{
	CGFloat alpha = _controlsShown && !_onPivot ? 1 : 0;
	[_pivot setState:!_controlsShown ? PivotHidden : _onPivot ? PivotFocused : PivotPeek animated:animated];
	if(!animated) { _titleCard.alpha = _transport.alpha = alpha; return; }
	[UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
		_titleCard.alpha = _transport.alpha = alpha;
	} completion:nil];
}

// Shown on a press; hidden kControlsTime later if the video is playing then.
- (void)showControls
{
	[self setControlsShown:YES];
	_hideAt = [NSDate dateWithTimeIntervalSinceNow:kControlsTime];
}

- (void)update
{
	AVPlayerItem *item = _player.currentItem;
	if(!item) return;
	if(item.status == AVPlayerItemStatusFailed)
	{
		[_tick invalidate];
		[self fail:item.error.localizedDescription ?: @"This video can't be played."];
		return;
	}
	if(_limited != item && LimitBuffer(item, kBufferMost)) _limited = item;
	if(_resumeAt >= 0 && item.status == AVPlayerItemStatusReadyToPlay)
	{
		[_player seekToTime:CMTimeMakeWithSeconds(_resumeAt, 600)];
		_resumeAt = -1;
	}
	double now = CMTimeGetSeconds(item.currentTime), length = CMTimeGetSeconds(item.duration);
	if(!isfinite(length) || length <= 0) length = _seconds;   // fallback until the HLS duration is known
	if(!_started && item.status == AVPlayerItemStatusReadyToPlay && now > 0)
	{
		_started = YES;
		int audio = 0;
		for(AVPlayerItemTrack *t in item.tracks) if([t.assetTrack.mediaType isEqualToString:AVMediaTypeAudio]) audio++;
		LogLine(@"playing %@ (%@, %d audio track%@)", _video.videoID, NSStringFromCGSize(item.presentationSize), audio, audio == 1 ? @"" : @"s");
	}
	if(_started && ++_ticks % 40 == 0) { [self logPlayback:item at:now]; [self catchUp:item at:now]; }
	[self logChanges:item at:now];
	// Quality drawn selected at the video's best quality, if that is 720p or more.
	int best = [YTMasterHeights(_fullMaster).firstObject intValue];
	BOOL atBest = best >= 720 && [self playingHeight] >= best;
	if(atBest != _selected[kQuality]) { _selected[kQuality] = atBest; [self drawButtons]; }
	// The spinner while the picture has not started or the buffer ran dry; not over a "can't be played" message.
	_spinner.hidden = _message.text.length || (_started && (item.playbackLikelyToKeepUp || _paused || _player.rate > 0));
	if(isfinite(length) && length > 0)
	{
		double loaded = 0;
		for(NSValue *v in item.loadedTimeRanges)
		{
			CMTimeRange r = v.CMTimeRangeValue;
			loaded = MAX(loaded, CMTimeGetSeconds(CMTimeRangeGetEnd(r)));
		}
		double shownAt = _seekTo >= 0 ? _seekTo : now;
		_playedW = kLineW * MIN(1, shownAt / length);
		_loadedW = kLineW * MIN(1, loaded / length);
		[self drawBar];
		_elapsed.text = timeText(shownAt);
		_total.text = timeText(length);
		// The end: AVPlayer stops at the length; or it waits at the last second for data the stream never sends (seen
		// 2026-12-20 on the SabrServer route: 525 of 526 s, rate 1, nothing ahead): then no progress for 2 s near the end.
		_stuckTicks = fabs(now - _lastNow) < 0.01 && !_paused && _seekTo < 0 ? _stuckTicks + 1 : 0;
		_lastNow = now;
		BOOL atEnd = (now >= length - 0.5 && _player.rate == 0) || (now >= length - 2 && _stuckTicks >= 8);
		if(_started && !atEnd && _stuckTicks >= 48) { _stuckTicks = 0; [self recoverAt:now]; }
		if(_started && atEnd && !_paused && !_ended)
		{
			LogLine(@"ended %@", _video.videoID);
			if(YTAutoplay() && _autoplay) { [self showEndScreen]; return; }
			[self stop];
			if(self.onEnd) self.onEnd();
			return;
		}
	}
	if(_controlsShown && _hideAt && !_paused && _started && !_onPivot && [_hideAt timeIntervalSinceNow] <= 0)
	{
		_hideAt = nil;
		[self setControlsShown:NO];
		_onBar = NO;   // back on the buttons next time
		[self drawButtons];
	}
}

// Every 10 s while playing, for unattended tests: the picture's height, the variant AVPlayer is loading, the buffer
// ahead, the measured throughput, and the access log's stalls and dropped frames so far.
- (void)logPlayback:(AVPlayerItem *)item at:(double)now
{
	double ahead = [self bufferedAhead:item at:now];
	AVPlayerItemAccessLogEvent *last = item.accessLog.events.lastObject;
	long long stalls = 0, dropped = 0;
	for(AVPlayerItemAccessLogEvent *e in item.accessLog.events)
	{
		if(e.numberOfStalls > 0) stalls += e.numberOfStalls;
		if(e.numberOfDroppedVideoFrames > 0) dropped += e.numberOfDroppedVideoFrames;
	}
	LogLine(@"stats %@ t=%.0f %dp variant=%.0fk ahead=%.0fs observed=%.0fk stalls=%lld dropped=%lld rate=%.0f", _video.videoID, now,
		[self playingHeight], last.indicatedBitrate / 1000, ahead, last.observedBitrate / 1000, stalls, dropped, _player.rate);
}

// Each new access log event (AVPlayer moved to another variant) and each change of the picture's height.
- (void)logChanges:(AVPlayerItem *)item at:(double)now
{
	if(item != _loggedItem) { _loggedItem = item; _events = 0; }   // a reload: a new access log
	NSArray *events = item.accessLog.events;
	for(NSUInteger i = _events; i < events.count; i++)
	{
		AVPlayerItemAccessLogEvent *e = events[i];
		NSString *itag = firstMatchIn(e.URI, @"/itag/(\\d+)");
		LogLine(@"variant %@ t=%.1f itag %@ %.0fk", _video.videoID, now, itag ?: @"?", e.indicatedBitrate / 1000);
	}
	_events = events.count;
	int h = [self playingHeight];
	if(h != _shownHeight) { LogLine(@"picture %@ t=%.1f %dp", _video.videoID, now, h); _shownHeight = h; }
}

- (void)setPaused:(BOOL)paused
{
	_paused = paused;
	if(paused) [_player pause]; else [_player play];
	_playGlyph.text = paused ? @"" : @"";   // icon-player-play, icon-player-pause
	[self drawButtons];
}

// Presses are gathered: the bar and the preview move at once, the stream is asked only 0.6 s after the last press (a held IR button repeats about every 0.5 s). A
// seek per press (about 50 in a row) used to leave AVPlayer waiting for ever.
- (void)seekBy:(double)step
{
	AVPlayerItem *item = _player.currentItem;
	double length = CMTimeGetSeconds(item.duration);
	if(!item || !isfinite(length) || length <= 0) return;
	double from = _seekTo >= 0 ? _seekTo : CMTimeGetSeconds(item.currentTime);
	if(!isfinite(from)) return;
	_seekTo = MAX(0, MIN(length - 1, from + step));
	[_preview showAt:_seekTo length:length];
	[self update];
	NSUInteger press = ++_seekPress;
	__weak Player *weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf seekNow:press]; });
}

- (void)seekNow:(NSUInteger)press
{
	if(press != _seekPress || _seekTo < 0) return;   // another press came
	double to = _seekTo;
	_stuckTicks = 0;
	if(_ended || !_player.currentItem) { _seekTo = -1; return; }
	if(_resumeAt >= 0) { _resumeAt = to; _seekTo = -1; return; }   // a new item is loading: it starts there
	// The bar keeps showing the new place until the player is there (or 5 s, should it never say so).
	__weak Player *weakSelf = self;
	void (^there)(void) = ^{ [weakSelf seekDone:press]; };
	[_player seekToTime:CMTimeMakeWithSeconds(to, 600) completionHandler:^(BOOL finished) { dispatch_async(dispatch_get_main_queue(), there); }];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), there);
}

- (void)seekDone:(NSUInteger)press
{
	if(press == _seekPress) _seekTo = -1;
}

// The picture has stood still for 12 s although it should play: the stream is asked again from the same place (at most
// every 30 s). Only on the HLS route; SABR has no second master.
- (void)recoverAt:(double)now
{
	if(!_fullMaster)   // the SABR route asks again by itself (SabrServer); after three of these (36 s) it is over
	{
		if(++_recoveries < 3) return;
		[_player pause];
		[self fail:@"YouTube stopped sending this video. Press Menu to go back."];
		[_tick invalidate];
		((SabrStream *)_sabr).onFailure = nil;
		[_sabr declareStreamBad];   // no more requests
		return;
	}
	if(_lastCatchUp && [_lastCatchUp timeIntervalSinceNow] > -30) return;
	LogLine(@"stalled %@ t=%.0f: loading again", _video.videoID, now);
	[self reloadWithMaster:YTMasterFor(_fullMaster, _quality, [self bandwidthEstimate])];
}

// The end with autoplay on: the stream is let go (the paused player keeps the last frame on the layer), the controls
// go, and the end screen counts down over the suggestions.
- (void)showEndScreen
{
	_ended = YES;
	[_tick invalidate];
	_tick = nil;
	[_stats setShown:NO];
	[_player pause];
	((SabrStream *)_sabr).onFailure = nil;   // stopping it on purpose; not a failure to show
	[_sabr declareStreamBad];
	_sabr = nil;
	_spinner.hidden = YES;
	[_preview hide];
	_onBar = _onPivot = NO;
	_controlsShown = NO;
	[UIView animateWithDuration:0.25 animations:^{ _titleCard.alpha = _transport.alpha = 0; }];
	YTVideo *next = _autoplay;
	_endScreen = [[EndScreen alloc] initWithFrame:self.bounds video:next countDown:_countDown];
	__weak Player *weakSelf = self;
	_endScreen.onCountdownEnd = ^{ [weakSelf playNext:next]; };
	[self insertSubview:_endScreen belowSubview:_pivot];
	[_pivot setState:PivotPostPlay animated:YES];
	LogLine(@"end screen %@: up next %@ in %lds", _video.videoID, next.videoID, (long)_countDown);
}

- (void)playNext:(YTVideo *)video
{
	if(_leaving || !video) return;
	_leaving = YES;
	[_endScreen stopCountdown];
	LogLine(@"autoplay: playing %@", video.videoID);
	if(self.onPlay) self.onPlay(video);
}

- (void)endScreenPress:(RemoteButton)button
{
	if(_onPivot)
	{
		if(button == RemoteUp) { _onPivot = NO; _endScreen.tileFocused = YES; [_pivot setState:PivotPostPlay animated:YES]; }
		else if(button == RemoteLeft || button == RemoteRight) [_pivot moveBy:button == RemoteLeft ? -1 : 1];
		else if(button == RemoteSelect) [self playNext:_pivot.selectedVideo];
		return;
	}
	if(button == RemoteSelect || button == RemotePlay) { [self playNext:_endScreen.video]; return; }
	[_endScreen stopCountdown];
	if(button == RemoteDown && _pivot.videos.count)
	{
		_onPivot = YES;
		_endScreen.tileFocused = NO;
		[_pivot setState:PivotFocused animated:YES];
	}
}

- (BOOL)press:(RemoteButton)button released:(BOOL)released
{
	BOOL arrow = button == RemoteUp || button == RemoteDown || button == RemoteLeft || button == RemoteRight;
	if(_qualityDialog) { [_qualityDialog press:button released:released]; return YES; }
	if(!arrow && !released) return YES;
	if(button == RemoteMenu) return NO;
	if(_endScreen) { [self endScreenPress:button]; return YES; }
	BOOL wasShown = _controlsShown;
	[self showControls];
	if(arrow && !wasShown) return YES;   // hidden controls: the press only brings them up
	if(_onPivot)
	{
		// On the suggestions: Up back to the buttons, Left/Right along the row, Select plays the tile.
		if(button == RemoteUp) { _onPivot = NO; [self showLayers:YES]; }
		else if(button == RemoteLeft || button == RemoteRight) [_pivot moveBy:button == RemoteLeft ? -1 : 1];
		else if(button == RemotePlay) [self setPaused:!_paused];
		else if(button == RemoteSelect && _pivot.selectedVideo && self.onPlay) self.onPlay(_pivot.selectedVideo);
		return YES;
	}
	// Down from the buttons onto the suggestions (when there are any).
	if(button == RemoteDown && !_onBar && _pivot.videos.count) { _onPivot = YES; [self showLayers:YES]; }
	// Up onto the progress bar (Left and Right then seek 10 s), Down back to the buttons (they move the focus).
	else if(button == RemoteUp || button == RemoteDown) { _onBar = button == RemoteUp; [self drawButtons]; }
	else if((button == RemoteLeft || button == RemoteRight) && !_onBar) [self moveFocus:button == RemoteLeft ? -1 : 1];
	else if(button == RemoteLeft) [self seekBy:-kSeekStep];
	else if(button == RemoteRight) [self seekBy:kSeekStep];
	// Select acts on the focused button; the first press only brings the controls up, as on the 2018 client.
	// Play/Pause toggles at once.
	else if(button == RemotePlay) [self setPaused:!_paused];
	else if(button == RemoteSelect && wasShown && _onBar) [self setPaused:!_paused];   // on the bar: play/pause
	else if(button == RemoteSelect && wasShown) [self selectFocused];
	return YES;
}

- (void)stop
{
	_ended = YES;
	[_tick invalidate];
	_tick = nil;
	[_stats setShown:NO];
	[self saveBandwidth];
	[_player pause];
	_layer.player = nil;
	_player = nil;
	[_sabr declareStreamBad];   // stops the local HTTP server
	_sabr = nil;
}

- (void)dealloc
{
	[_tick invalidate];
}
@end
