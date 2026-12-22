#import "SettingsPage.h"
#import "Style.h"
#import "YTData.h"
#import "Log.h"
#import "Update.h"

// Measures (measure_2018_settings: the Feb 2018 build's settings page, fed by serve.py
// YT_SETTINGS_2018=1 with tiles of the kinds the client draws; the tile list itself is not from 2018, see Tiles()):
//   tiles (.action-tile, tiles/action.html) 473.98x487.27 at x 192 + 511.92 * i, y 205.19, rgb(63,63,63) (.apple
//   .action-tile .content), no border; title Roboto 36.024px white, upper case, centred, from 18.01 down (padding
//   0.5em) in a box 466.8 wide at x +3.59; an action tile's icon youtube-icons 208.56px, centred in a box 209 high at
//   y +149.54 (the title's min-height 27%); a toggle's title box is 120.31 high (min-height 21%), then its state
//   ("Enabled" / "Disabled", Roboto 34.128px, centred, at y +120.31, 41 high) and its icon (check e96d or uncheck
//   e978) at y +161.31;
//   focused: the tile (.tilt-container) scaled 1.1 about its centre over 150 ms ease-out, shadows 0 0 14.22px
//   rgba(0,0,0,.24) and 0 14.22px 14.22px rgba(0,0,0,.48), sheen.png (contain) over it at opacity .7 in a box 136% x
//   132% from (-18%, -67%), clipped to the tile; its description shows under it (Roboto 26.544px white, centred,
//   padding 0.5em and 1.7em on top, from the tile's bottom);
//   moving right past the screen, the row jumps (no animation) so the focused tile's right edge is at 1800
//   (anim_13_right.json). Moving left the same was not measured: the tile's left edge is kept at 120 or more.
static const CGFloat kTileW = 473.98, kTileH = 487.27, kTileY = 205.19, kPitch = 511.92, kStartX = 192;

// The tiles: title, icon glyph (null: a toggle), description. Only settings that do something here.
static NSArray *Tiles(void)
{
	return @[@[@"Autoplay", [NSNull null], @"When you finish a video, another plays automatically."],
		@[@"Automatic updates", [NSNull null], [NSString stringWithFormat:@"New versions are installed after you close the app. This is FrontTube %@.",
			[[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"]]],
		@[@"Clear search history", @"", @"Forgets your recent searches on this TV."],
		@[@"Export logs", @"\ue904", @"For reporting a problem: save the log on your phone or computer."]];
}

@interface SettingsTile : UIView
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) UIView *tilt;
@property (nonatomic, strong) UIImageView *sheen;
@property (nonatomic, strong) UILabel *description_;
@property (nonatomic, strong) UILabel *state;
@property (nonatomic, strong) UILabel *icon;
@property (nonatomic) BOOL toggle, on;
@end
@implementation SettingsTile
@end

@implementation SettingsPage {
	UIView *_row;
	NSMutableArray *_tiles;
	NSInteger _focused;
	CGFloat _offset;
}

- (instancetype)initWithFrame:(CGRect)frame
{
	if(!(self = [super initWithFrame:frame])) return nil;
	_row = [[UIView alloc] initWithFrame:CGRectMake(kStartX, 0, 0, 1080)];
	[self addSubview:_row];
	_tiles = [NSMutableArray array];
	NSArray *tiles = Tiles();
	for(NSUInteger i = 0; i < tiles.count; i++)
	{
		NSArray *t = tiles[i];
		SettingsTile *tile = [[SettingsTile alloc] initWithFrame:CGRectMake(kPitch * i, kTileY, kTileW, kTileH)];
		tile.name = t[0];
		tile.toggle = t[1] == [NSNull null];
		tile.on = [tile.name isEqualToString:@"Autoplay"] ? YTAutoplay() : UpdateEnabled();

		tile.tilt = [[UIView alloc] initWithFrame:tile.bounds];
		tile.tilt.layer.shadowColor = [UIColor blackColor].CGColor;
		tile.tilt.layer.shadowOffset = CGSizeMake(0, 14.22);
		tile.tilt.layer.shadowRadius = 7.11;
		tile.tilt.layer.shadowOpacity = 0;
		tile.tilt.layer.shadowPath = [UIBezierPath bezierPathWithRect:tile.bounds].CGPath;
		[tile addSubview:tile.tilt];
		UIView *content = [[UIView alloc] initWithFrame:tile.bounds];
		content.backgroundColor = RGB(63, 63, 63);
		content.clipsToBounds = YES;
		[tile.tilt addSubview:content];

		UILabel *title = MakeLabel(CGRectZero, Roboto(36.024), [UIColor whiteColor], [t[0] uppercaseString]);
		title.numberOfLines = 0;
		title.textAlignment = NSTextAlignmentCenter;
		CGSize size = [title sizeThatFits:CGSizeMake(466.8, CGFLOAT_MAX)];
		title.frame = CGRectMake(3.59, 18.01, 466.8, ceil(size.height));
		[content addSubview:title];
		if(tile.toggle)
		{
			tile.state = MakeLabel(CGRectMake(0, 120.31, kTileW, 41), Roboto(34.128), [UIColor whiteColor], nil);
			tile.state.textAlignment = NSTextAlignmentCenter;
			[content addSubview:tile.state];
			tile.icon = MakeLabel(CGRectMake(0, 161.31, kTileW, 209), Icons(208.56), [UIColor whiteColor], nil);
		}
		else tile.icon = MakeLabel(CGRectMake(0, 149.54, kTileW, 209), Icons(208.56), [UIColor whiteColor], t[1]);
		tile.icon.textAlignment = NSTextAlignmentCenter;
		[content addSubview:tile.icon];
		tile.sheen = [[UIImageView alloc] initWithFrame:CGRectMake(-0.18 * kTileW, -0.67 * kTileH, 1.36 * kTileW, 1.32 * kTileH)];
		tile.sheen.image = YTSheen();
		tile.sheen.contentMode = UIViewContentModeScaleAspectFit;
		tile.sheen.alpha = 0;
		[content addSubview:tile.sheen];

		tile.description_ = MakeLabel(CGRectZero, Roboto(26.544), [UIColor whiteColor], t[2]);
		tile.description_.numberOfLines = 0;
		tile.description_.textAlignment = NSTextAlignmentCenter;
		size = [tile.description_ sizeThatFits:CGSizeMake(kTileW - 26.54, CGFLOAT_MAX)];
		tile.description_.frame = CGRectMake(13.27, kTileH + 45.12, kTileW - 26.54, ceil(size.height));
		tile.description_.alpha = 0;
		[tile addSubview:tile.description_];

		[self paintState:tile];
		[_row addSubview:tile];
		[_tiles addObject:tile];
	}
	_focused = 0;
	return self;
}

- (void)paintState:(SettingsTile *)tile
{
	if(!tile.toggle) return;
	tile.state.text = tile.on ? @"Enabled" : @"Disabled";
	tile.icon.text = tile.on ? @"" : @"";   // icon-settings-check, icon-settings-uncheck
}

- (void)paint:(SettingsTile *)tile focused:(BOOL)focused
{
	[UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
		tile.tilt.transform = focused ? CGAffineTransformMakeScale(1.1, 1.1) : CGAffineTransformIdentity;
	} completion:nil];
	tile.tilt.layer.shadowOpacity = focused ? 0.48 : 0;
	tile.sheen.alpha = focused ? 0.7 : 0;
	tile.description_.alpha = focused ? 1 : 0;
	if(focused) [_row bringSubviewToFront:tile];
}

- (void)setActive:(BOOL)active
{
	_active = active;
	[self paint:_tiles[_focused] focused:active];
}

- (void)reset
{
	[self paint:_tiles[_focused] focused:NO];
	_focused = 0;
	_offset = kStartX;
	_row.frame = CGRectMake(_offset, 0, 0, 1080);
	if(_active) [self paint:_tiles[0] focused:YES];
}

- (void)focus:(NSInteger)i
{
	[self paint:_tiles[_focused] focused:NO];
	_focused = i;
	CGFloat x = _offset + kPitch * i;
	if(x + kTileW > 1800) _offset = 1800 - kTileW - kPitch * i;
	else if(x < 120) _offset = MIN(kStartX, 120 - kPitch * i);
	_row.frame = CGRectMake(_offset, 0, 0, 1080);
	[self paint:_tiles[i] focused:YES];
}

- (BOOL)press:(RemoteButton)button
{
	switch(button)
	{
		case RemoteLeft:
			if(_focused == 0) return NO;
			[self focus:_focused - 1];
			return YES;
		case RemoteRight:
			if(_focused + 1 < (NSInteger)_tiles.count) [self focus:_focused + 1];
			return YES;
		case RemoteSelect:
		{
			SettingsTile *tile = _tiles[_focused];
			if(tile.toggle) { tile.on = !tile.on; [self paintState:tile]; }
			// Autoplay is kept and read by the player at a video's end; clearing the search history empties the
			// search page's recent searches (the 2018 client asked "Clear search history?" first; not done here).
			if([tile.name isEqualToString:@"Autoplay"]) { YTSetAutoplay(tile.on); LogLine(@"autoplay %@", tile.on ? @"on" : @"off"); }
			if([tile.name isEqualToString:@"Automatic updates"]) { UpdateSetEnabled(tile.on); LogLine(@"automatic updates %@", tile.on ? @"on" : @"off"); }
			if([tile.name isEqualToString:@"Export logs"] && self.onExportLogs) self.onExportLogs();
				if([tile.name isEqualToString:@"Clear search history"])
			{
				YTClearRecentSearches();
				tile.description_.text = @"Search history cleared.";
				LogLine(@"search history cleared");
			}
			return YES;
		}
		case RemoteMenu: return NO;
		default: return YES;
	}
}

@end
