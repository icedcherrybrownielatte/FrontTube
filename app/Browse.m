#import "Browse.h"
#import "Style.h"
#import "Remote.h"
#import "Log.h"
#import "YTData.h"
#import "Shelf.h"
#import "Guide.h"
#import "Search.h"
#import "SettingsPage.h"
#import "Player.h"
#import "SignIn.h"
#import "Account.h"
#import "TopicRow.h"
#import "Toast.h"
#import "App.h"
#import "Assets.h"
#import "ConfirmDialog.h"
#import "LogExport.h"

// Measures (measure/home.json, state_0_up.json):
//   background: the October 2017 build's img/default_bg.png (1152x648 grey radial gradient) stretched over the
//   1920x1080 page (div#background, measure_2017/state_1_right.json);
//   search bar 1272x84 at (192, 60), rgba(153,153,153,.2); focused white, its icon and text rgb(34,34,34);
//   its icon 48px at (204, 79.2) rgba(255,255,255,.87); "Search" Roboto 36px at (277, 81), 43 high, rgb(229,229,229);
//   logo glyph e98d 48px, 240x48 at (1512, 81.4), rgba(255,255,255,.2);
//   the shelves under a clip from y 194 (div.browse-content); the focused shelf's title at y 202, each further one
//   600 lower ("transition: -webkit-transform 0.15s ease-out" on the shelves).
// Signed in, the topic row (TopicRow) sits between the search bar and the shelves, which move down: the content from
// y 262.98, the focused shelf's title at 308.57 (measure_2017_topics/home.json: div.browse-content, div.shelf).
// Up from the first shelf and Down from the search bar reach the row; moving along it loads that topic's page.
static const CGFloat kShelfPitch = 600;

typedef NS_ENUM(int, Place) { PlaceShelves, PlaceSearchBar, PlaceGuide, PlaceSearch, PlacePlayer, PlaceSignIn, PlaceTopics, PlaceSettings, PlaceConfirm, PlaceLogs };

@implementation Browse {
	UIView *_stage;        // 1920x1080, scaled to the screen
	UIView *_home;         // search bar, logo, shelves
	UIView *_searchBar;
	UILabel *_searchIcon, *_searchLabel;
	UIView *_shelfClip, *_shelfHolder;
	NSArray *_shelves;     // Shelf
	NSInteger _row;
	CGFloat _contentTop, _shelfTop;
	TopicRow *_topics;     // signed in only
	NSInteger _load;       // counts page loads, so only the latest one is shown
	NSString *_page;       // the browse id shown (nil: the signed-out home)
	Guide *_guide;
	NSArray *_guideItems;
	Search *_search;
	SettingsPage *_settings;
	UILabel *_message;
	Place _place, _beforeGuide, _beforePlayer;
	Player *_player;
	SignIn *_signIn;
	UIView *_splash;       // until the first page is in
	Toaster *_toaster;     // over everything
	BOOL _started;         // the first page is in (the start toast is shown then)
	NSString *_more;       // the page's next shelves (signed in); nil when none
	BOOL _loadingMore;
	ConfirmDialog *_confirm;
	LogExport *_logs;      // over the settings page
}

- (void)loadView
{
	self.view = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
	self.view.backgroundColor = [UIColor blackColor];
	_stage = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1920, 1080)];
	_stage.backgroundColor = kBackground;   // under the picture until it loads
	UIImageView *background = [[UIImageView alloc] initWithFrame:_stage.bounds];
	background.image = YTBackground();
	[_stage addSubview:background];
	[self.view addSubview:_stage];

	_home = [[UIView alloc] initWithFrame:_stage.bounds];
	[_stage addSubview:_home];
	_searchBar = [[UIView alloc] initWithFrame:CGRectMake(192, 60, 1272, 84)];
	[_home addSubview:_searchBar];
	_searchIcon = MakeLabel(CGRectMake(12, 19.2, 72, 48), Icons(48), nil, kIconSearch);
	[_searchBar addSubview:_searchIcon];
	_searchLabel = MakeLabel(CGRectMake(85, 21, 400, 43), Roboto(36), nil, @"Search");
	[_searchBar addSubview:_searchLabel];
	[self paintSearchBar:NO];
	// The logo: FrontTube's own (a white 5:1 picture), or a custom icon font's logo glyph.
	if(IconsHaveLogo()) [_home addSubview:MakeLabel(CGRectMake(1512, 81.4, 240, 48), Icons(48), RGBA(255, 255, 255, 0.2), kIconLogo)];
	else
	{
		UIImageView *logo = [[UIImageView alloc] initWithFrame:CGRectMake(1512, 78, 240, 48)];
		logo.image = AssetImage(@"logo.png");
		logo.contentMode = UIViewContentModeScaleAspectFit;
		logo.alpha = 0.35;
		[_home addSubview:logo];
	}

	_shelfClip = [[UIView alloc] init];
	_shelfClip.clipsToBounds = YES;
	[_home addSubview:_shelfClip];
	_shelfHolder = [[UIView alloc] init];
	[_shelfClip addSubview:_shelfHolder];
	_message = MakeLabel(CGRectMake(192, 400, 1536, 50), Roboto(36), RGB(153, 153, 153), nil);
	_message.textAlignment = NSTextAlignmentCenter;
	[_home addSubview:_message];

	_search = [[Search alloc] initWithFrame:_stage.bounds];
	_search.hidden = YES;
	[_stage addSubview:_search];
	_settings = [[SettingsPage alloc] initWithFrame:_stage.bounds];
	_settings.hidden = YES;
	__weak Browse *weakBrowse = self;
	_settings.onExportLogs = ^{ [weakBrowse showLogs]; };
	_settings.backgroundColor = RGB(47, 47, 47);   // the Feb 2018 page: flat #background rgb(47,47,47)
	[_stage addSubview:_settings];
	_search.onPlay = ^(YTVideo *video) { [weakBrowse play:video]; };

	// The signed-out guide of today's TV client, less what needs an account (Shorts, Subscriptions, Library).
	// Live is left out too: its page is not done.
	[self buildGuide];
	_toaster = [[Toaster alloc] initWithFrame:_stage.bounds];
	[_stage addSubview:_toaster];

	// The 2018 client's splash (tv_20180225.html, #loader: #282828 over the whole page, its logo picture centred at
	// 60% of the width, so 1152x257.81 at (384, 411.1)), over everything until the first page is in, as the web
	// client's app drew over it once loaded. The tile shows the same splash before the app is up (tile/Tile.m).
	// Not imageNamed: the 1984x444 picture is not kept in UIKit's cache once the splash is gone.
	UIImage *logo = AssetImage(@"splash.png");
	if(logo)
	{
		_splash = [[UIView alloc] initWithFrame:_stage.bounds];
		_splash.backgroundColor = RGB(40, 40, 40);
		UIImageView *picture = [[UIImageView alloc] initWithFrame:CGRectMake(384, 411.1, 1152, 1152 * logo.size.height / logo.size.width)];
		picture.image = logo;
		[_splash addSubview:picture];
		[_stage addSubview:_splash];
		// Taken off by the first answer (loadPage); this only in case none ever comes.
		__weak Browse *weakSelf = self;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf hideSplash]; });
	}
}

- (void)hideSplash
{
	if(_splash)
	{
		[_splash removeFromSuperview];
		_splash = nil;
		LogLine(@"splash off");
	}
	if(_started) return;
	_started = YES;
	// The 2018 client's notice at start: signed in, the sign-in toast (its accountService on start with credentials);
	// signed out, the shared-device notice on the home, once per TV (its localStorage "shared-device-toast-shown").
	if(AccountSignedIn()) [self showSignedInToast];
	else if(![[NSUserDefaults standardUserDefaults] boolForKey:@"SharedDeviceToastShown"])
	{
		[[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"SharedDeviceToastShown"];
		[_toaster showMessage:@"You're signed out"
			detail:@"All users of this TV influence what videos appear here. Sign in for a personalized experience. More info: youtube.com/tvrecs."
			seconds:15];
		LogLine(@"toast: shared device");
	}
}

// "Welcome!" with the account's name and picture, once both are in (the picture may not come: shown without it).
- (void)showSignedInToast
{
	Toaster *toaster = _toaster;
	YTAccount(^(NSString *name, NSString *photoURL) {
		void (^show)(UIImage *) = ^(UIImage *photo) {
			[toaster showAccountMessage:@"Welcome!" detail:[NSString stringWithFormat:@"You're signed in to YouTube as %@", name ?: @""]
				photo:photo seconds:5];
			LogLine(@"toast: signed in%@", photo ? @" with picture" : @"");
		};
		if(photoURL) YTImage(photoURL, show); else show(nil);
	});
}

// The guide's rows. Signed in, the Feb 2018 guide's (photo of the app; measure_2018_guide): Search, Home,
// Subscriptions, Library, History, Settings under the account header, whose Select signs out (in 2018 it opened the
// account switcher, which had Sign out). Signed out: Search, Home, the home's topic shelves and "Sign in" last
// (today's signed-out guide has a sign-in entry; the 2018 one reached it through Settings, whose page is not done).
- (void)buildGuide
{
	[_guide removeFromSuperview];
	BOOL signedIn = AccountSignedIn();
	_guideItems = signedIn
		? @[@[@"Search", kIconSearch], @[@"Home", kIconHome], @[@"Subscriptions", kIconSubscriptions],
			@[@"Library", kIconLibrary], @[@"History", kIconHistory], @[@"Settings", kIconSettings]]
		: @[@[@"Search", kIconSearch], @[@"Home", kIconHome], @[@"Music", kIconMusic], @[@"Gaming", kIconGaming], @[@"News", kIconNews],
			@[@"Settings", kIconSettings], @[@"Sign in", kIconPeople]];
	_guide = [[Guide alloc] initWithItems:_guideItems signedIn:signedIn];
	[_stage addSubview:_guide];
	[_guide select:1];
	if(!signedIn) return;
	Guide *guide = _guide;
	YTAccount(^(NSString *name, NSString *photoURL) {
		[guide setAccountName:name];
		if(photoURL) YTImage(photoURL, ^(UIImage *image) { [guide setAccountPhoto:image]; });
	});
}

- (void)showSignIn
{
	_signIn = [[SignIn alloc] initWithFrame:_stage.bounds];
	__weak Browse *weakSelf = self;
	_signIn.onClose = ^(BOOL signedIn) { [weakSelf signInClosed:signedIn]; };
	[_stage addSubview:_signIn];
	_place = PlaceSignIn;
}

- (void)showLogs
{
	_logs = [[LogExport alloc] initWithFrame:_stage.bounds];
	__weak Browse *weakSelf = self;
	_logs.onClose = ^{ [weakSelf logsClosed]; };
	[_stage addSubview:_logs];
	_place = PlaceLogs;
}

- (void)logsClosed
{
	[_logs removeFromSuperview];
	_logs = nil;
	_place = PlaceSettings;
}

- (void)signInClosed:(BOOL)signedIn
{
	[_signIn removeFromSuperview];
	_signIn = nil;
	if(signedIn) { [self buildGuide]; [self loadHome]; [self showSignedInToast]; }   // the signed-in home, with its topic row
	_place = _shelves.count ? PlaceShelves : PlaceSearchBar;
	if(_place == PlaceShelves) [_shelves[_row] setActive:YES]; else [self paintSearchBar:YES];
}

// UIKit lays the app's view out inset 5% on each side for TV overscan (logged: view {{96, 54}, {1728, 972}} in a
// 1920x1080 screen); the 2018 client fills the whole screen, so the stage covers the inset too.
- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	CGRect f = self.view.frame;
	CGSize full = CGSizeMake(f.size.width + 2 * f.origin.x, f.size.height + 2 * f.origin.y);
	CGFloat scale = MIN(full.width / 1920, full.height / 1080);
	_stage.transform = CGAffineTransformMakeScale(scale, scale);
	_stage.center = CGPointMake(f.size.width / 2, f.size.height / 2);
	LogLine(@"layout: view %@ screen %@ scale %.3f", NSStringFromCGRect(f), NSStringFromCGRect([UIScreen mainScreen].bounds), scale);
}

- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }

- (void)viewDidLoad
{
	[super viewDidLoad];
	__weak Browse *weakSelf = self;
	RemoteSetHandler(^(RemoteButton button, BOOL released) { [weakSelf press:button released:released]; });
	[self loadHome];
}

// Signed out: the shelves under the search bar, built from searches. Signed in: the topic row and the selected topic's
// page (Recommended first).
- (void)loadHome
{
	BOOL account = AccountSignedIn();
	if(account && !_topics)
	{
		NSMutableArray *titles = [NSMutableArray array];
		for(NSArray *t in YTTopics()) [titles addObject:t[0]];
		_topics = [[TopicRow alloc] initWithTitles:titles];
		[_home insertSubview:_topics belowSubview:_shelfClip];
	}
	else if(!account && _topics) { [_topics removeFromSuperview]; _topics = nil; }
	if(_place == PlaceTopics && !_topics) _place = PlaceSearchBar;
	_contentTop = _topics ? 262.98 : 194;
	_shelfTop = _topics ? 308.57 : 202;
	_shelfClip.frame = CGRectMake(0, _contentTop, 1920, 1080 - _contentTop);
	_shelfHolder.frame = _shelfClip.bounds;
	if(_topics) [self loadTopic]; else [self loadPage:nil];
}

- (void)loadTopic
{
	[self loadPage:YTTopics()[_topics.selected][1]];
}

// browseId nil: the signed-out home.
- (void)loadPage:(NSString *)browseId
{
	_message.text = nil;
	NSInteger load = ++_load;
	_page = browseId;
	_more = nil;
	_loadingMore = NO;
	void (^show)(NSArray *, NSString *, NSError *) = ^(NSArray *shelves, NSString *more, NSError *error) {
		[self hideSplash];
		if(load != _load) return;   // another topic was chosen meanwhile
		_more = more;
		if(!shelves.count)
		{
			[self showShelves:@[]];
			_message.text = error ? [NSString stringWithFormat:@"Couldn't reach YouTube (%@). Select to try again.", error.localizedDescription]
				: @"No videos are available";
			return;
		}
		[self showShelves:shelves];
	};
	if(browseId) YTLoadBrowse(browseId, show);
	else YTLoadHome(^(NSArray *shelves, NSError *error) { show(shelves, nil, error); });
}

- (Shelf *)shelfFor:(YTShelf *)d at:(NSUInteger)i
{
	Shelf *s = [[Shelf alloc] initWithTitle:d.title videos:d.videos];
	[s setContinuation:d.continuation endpoint:d.endpoint];   // the row grows as its end comes up
	s.frame = CGRectMake(0, _shelfTop - _contentTop + kShelfPitch * i, 1920, 576);
	[_shelfHolder addSubview:s];
	return s;
}

- (void)showShelves:(NSArray *)data
{
	for(Shelf *s in _shelves) [s removeFromSuperview];
	NSMutableArray *shelves = [NSMutableArray array];
	for(NSUInteger i = 0; i < data.count; i++) [shelves addObject:[self shelfFor:data[i] at:i]];
	_shelves = shelves;
	_row = 0;
	[self scrollToRow:0 animated:NO];
	if(_place == PlaceShelves && !_shelves.count) { _place = _topics ? PlaceTopics : PlaceSearchBar; if(_topics) _topics.hasFocus = YES; else [self paintSearchBar:YES]; }
	if(_place == PlaceShelves) [_shelves[0] setActive:YES];
}

// The page's next shelves, asked for when the focus is on its last two (the 2018 sectionList loaded its continuation
// as its end came up), added below the others. Signed out the home is a fixed list of searches: no more.
- (void)loadMoreShelvesIfNearEnd
{
	if(!_more || _loadingMore || _row < (NSInteger)_shelves.count - 2) return;
	_loadingMore = YES;
	NSInteger load = _load;
	__weak Browse *weakSelf = self;
	YTMoreShelves(_more, ^(NSArray *data, NSString *more) {
		Browse *b = weakSelf;
		if(!b || load != b->_load) return;
		b->_loadingMore = NO;
		b->_more = data.count ? more : nil;
		NSMutableArray *shelves = [b->_shelves mutableCopy];
		for(YTShelf *d in data) [shelves addObject:[b shelfFor:d at:shelves.count]];
		b->_shelves = shelves;
		[b updateLive];
	});
}

// Tiles for the focused row and its neighbours only.
- (void)updateLive
{
	for(NSInteger i = 0; i < (NSInteger)_shelves.count; i++) [_shelves[i] setLive:labs(i - _row) <= 1];
}

- (void)scrollToRow:(NSInteger)row animated:(BOOL)animated
{
	_row = row;
	[self updateLive];
	CGRect b = _shelfHolder.bounds;
	b.origin.y = kShelfPitch * row;
	// Moved through the holder's frame so the clip view's own bounds stay at 0.
	CGRect f = _shelfHolder.frame;
	f.origin.y = -b.origin.y;
	if(!animated) { _shelfHolder.frame = f; return; }
	[UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
		animations:^{ _shelfHolder.frame = f; } completion:nil];
}

- (void)paintSearchBar:(BOOL)focused
{
	_searchBar.backgroundColor = focused ? [UIColor whiteColor] : RGBA(153, 153, 153, 0.2);
	_searchIcon.textColor = focused ? RGB(34, 34, 34) : RGBA(255, 255, 255, 0.87);
	_searchLabel.textColor = focused ? RGB(34, 34, 34) : RGB(229, 229, 229);
}

// ---------------------------------------------------------------- focus moves

- (void)moveRow:(NSInteger)step
{
	NSInteger to = _row + step;
	if(to < 0)
	{
		[_shelves[_row] setActive:NO];
		if(_topics) { _place = PlaceTopics; _topics.hasFocus = YES; }
		else { _place = PlaceSearchBar; [self paintSearchBar:YES]; }
		return;
	}
	if(to >= (NSInteger)_shelves.count) return;
	// The October 2017 build enters a row at the column it had (the first, the first time: measure_2017/state_3_down),
	// not at the tile nearest the one left.
	[_shelves[_row] setActive:NO];
	[self scrollToRow:to animated:YES];
	[_shelves[to] setActive:YES];
	[self loadMoreShelvesIfNearEnd];
}

- (void)openGuide
{
	_beforeGuide = _place;
	if(_place == PlaceShelves && _shelves.count) [_shelves[_row] setActive:NO];
	if(_place == PlaceSearchBar) [self paintSearchBar:NO];
	if(_place == PlaceTopics) _topics.hasFocus = NO;
	if(_place == PlaceSettings) _settings.active = NO;
	_place = PlaceGuide;
	// The row of what is shown: Search, Home, or (signed in) the guide's own page.
	NSInteger row = 1;
	if(!_search.hidden) row = 0;
	else if(!_settings.hidden) row = [_guideItems indexOfObjectPassingTest:^BOOL(NSArray *item, NSUInteger i, BOOL *stop) {
		return [item[0] isEqualToString:@"Settings"]; }];
	else if(_guide.signedIn)
	{
		NSUInteger i = [@[@"", @"", @"FEsubscriptions", @"FElibrary", @"FEhistory"] indexOfObject:_page ?: @"-"];
		if(i != NSNotFound && i >= 2) row = i;
	}
	[_guide select:row];
	[_guide setOpen:YES];
}

- (void)closeGuideTo:(Place)place
{
	[_guide setOpen:NO];
	_place = place;
	if(place == PlaceShelves && _shelves.count) [_shelves[_row] setActive:YES];
	if(place == PlaceSearchBar) [self paintSearchBar:YES];
	if(place == PlaceTopics) _topics.hasFocus = YES;
	if(place == PlaceSettings) _settings.active = YES;
}

- (void)showSearch:(BOOL)show
{
	_settings.hidden = YES;
	_search.hidden = !show;
	_home.hidden = show;
	if(show) [_search reset];
}

// Signing out gives the token back to Google, so it cannot be undone: asked first, with Cancel focused.
- (void)askSignOut
{
	__weak Browse *weakSelf = self;
	_confirm = [[ConfirmDialog alloc] initWithFrame:_stage.bounds title:@"Sign out?"
		detail:@"You will need a phone or computer to sign in again." action:@"Sign out"];
	_confirm.onClose = ^(BOOL confirmed) { [weakSelf signOutAnswered:confirmed]; };
	[_stage addSubview:_confirm];
	_place = PlaceConfirm;
}

- (void)signOutAnswered:(BOOL)confirmed
{
	[_confirm removeFromSuperview];
	_confirm = nil;
	_place = PlaceGuide;
	if(!confirmed) { LogLine(@"sign out: cancelled"); return; }
	AccountSignOut();
	[_toaster showAccountMessage:@"You're signed out" detail:@"Sign in for a personalized experience" photo:nil seconds:5];
	[self buildGuide];
	if(_beforeGuide == PlaceTopics || _beforeGuide == PlaceShelves) _beforeGuide = PlaceSearchBar;
	[self showSearch:NO];
	[self closeGuideTo:PlaceSearchBar];
	[self loadHome];   // the signed-out home, without the topic row
}

- (void)chooseGuideRow
{
	NSString *title = _guideItems[_guide.selected][0];
	if([title isEqualToString:@"Sign in"]) { [self closeGuideTo:_beforeGuide]; [self showSignIn]; return; }
	if(_guide.headerFocused)
	{
		[self askSignOut];
		return;
	}
	if([title isEqualToString:@"Search"]) { [self showSearch:YES]; [self closeGuideTo:PlaceSearch]; return; }
	if([title isEqualToString:@"Settings"])
	{
		// The settings page over the home (SettingsPage.m).
		if(_settings.hidden) { [self showSearch:NO]; _home.hidden = YES; _settings.hidden = NO; [_settings reset]; }
		[self closeGuideTo:PlaceSettings];
		return;
	}
	[self showSearch:NO];
	NSString *page = [title isEqualToString:@"Library"] ? @"FElibrary" : [title isEqualToString:@"History"] ? @"FEhistory" : nil;
	if(page && _topics)
	{
		// Not topics: their pages under the topic row, as they were in 2018.
		if(![_page isEqualToString:page] || !_shelves.count) [self loadPage:page];
		[self closeGuideTo:PlaceTopics];
		return;
	}
	if(_topics)
	{
		// Signed in: Home is Recommended, Music and the others their topics.
		NSInteger topic = 0;
		NSArray *topics = YTTopics();
		for(NSInteger i = 0; i < (NSInteger)topics.count; i++) if([topics[i][0] isEqualToString:title]) topic = i;
		if(topic != _topics.selected || !_shelves.count || ![_page isEqualToString:YTTopics()[topic][1]])
			{ _topics.selected = topic; [self loadTopic]; }
		[self closeGuideTo:PlaceTopics];
		return;
	}
	// Home, or a topic that is one of the home page's shelves: that shelf.
	NSInteger row = 0;
	for(NSInteger i = 0; i < (NSInteger)_shelves.count; i++)
		if([[_shelves[i] title] isEqualToString:title]) row = i;
	if(_shelves.count) [self scrollToRow:row animated:NO];
	[self closeGuideTo:_shelves.count ? PlaceShelves : PlaceSearchBar];
}

// ---------------------------------------------------------------- remote

// Arrows act on the press (and its repeats), Select and Menu on the release, as the client does with keys.
// The watch page over everything, until Menu or the video's end.
- (void)play:(YTVideo *)video
{
	if(_player) return;
	LogLine(@"play %@ \"%@\"", video.videoID, video.title);
	_player = [[Player alloc] initWithFrame:_stage.bounds video:video];
	__weak Browse *weakSelf = self;
	_player.onEnd = ^{ [weakSelf closePlayer]; };
	// Not inside the player's own press handling: closing it releases it.
	_player.onPlay = ^(YTVideo *next) {
		dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf closePlayer]; [weakSelf play:next]; });
	};
	[_stage addSubview:_player];
	_beforePlayer = _place;
	_place = PlacePlayer;
}

- (void)closePlayer
{
	[_player stop];
	[_player removeFromSuperview];
	_player = nil;
	_place = _beforePlayer;
}

- (void)press:(RemoteButton)button released:(BOOL)released
{
	if(_splash) return;   // as the web client: no keys until the first page is in
	BOOL arrow = button == RemoteUp || button == RemoteDown || button == RemoteLeft || button == RemoteRight;
	if(_place == PlacePlayer)
	{
		if(![_player press:button released:released]) [self closePlayer];
		return;
	}
	if(!arrow && !released) return;
	switch(_place)
	{
		case PlacePlayer: return;
		case PlaceConfirm: [_confirm press:button]; return;
		case PlaceLogs: [_logs press:button]; return;
		case PlaceSignIn: [_signIn press:button released:released]; return;
		case PlaceGuide:
			if(button == RemoteUp) [_guide moveBy:-1];
			else if(button == RemoteDown) [_guide moveBy:1];
			else if(button == RemoteRight) [self closeGuideTo:_beforeGuide];
			else if(button == RemoteSelect) [self chooseGuideRow];
			else if(button == RemoteMenu)
			{
				// Back from the guide leaves the app (to the home screen it was opened from).
				LogLine(@"menu in the guide: closing");
				AppClose();
			}
			return;
		case PlaceSearch:
			if(![_search press:button])
			{
				if(button == RemoteMenu) { [self showSearch:NO]; [self closeGuideTo:_shelves.count ? PlaceShelves : PlaceSearchBar]; }
				else [self openGuide];
			}
			return;
		case PlaceSettings:
			if(![_settings press:button])
			{
				if(button == RemoteMenu) { [self showSearch:NO]; [self closeGuideTo:_topics ? PlaceTopics : _shelves.count ? PlaceShelves : PlaceSearchBar]; }
				else [self openGuide];
			}
			return;
		case PlaceTopics:
			if(button == RemoteUp) { _topics.hasFocus = NO; _place = PlaceSearchBar; [self paintSearchBar:YES]; }
			else if(button == RemoteDown && _shelves.count) { _topics.hasFocus = NO; _place = PlaceShelves; [self scrollToRow:0 animated:YES]; [_shelves[0] setActive:YES]; }
			else if(button == RemoteLeft || button == RemoteRight)
			{
				if([_topics moveBy:button == RemoteLeft ? -1 : 1]) [self loadTopic];
				else if(button == RemoteLeft) [self openGuide];
			}
			else if(button == RemoteMenu) [self openGuide];
			else if(button == RemoteSelect && !_shelves.count) [self loadPage:_page];
			return;
		case PlaceSearchBar:
			if(button == RemoteDown && _topics) { [self paintSearchBar:NO]; _place = PlaceTopics; _topics.hasFocus = YES; }
			else if(button == RemoteDown && _shelves.count) { [self paintSearchBar:NO]; _place = PlaceShelves; [_shelves[_row] setActive:YES]; }
			else if(button == RemoteLeft || button == RemoteMenu) [self openGuide];
			else if(button == RemoteSelect) { [self paintSearchBar:NO]; [self showSearch:YES]; _place = PlaceSearch; }
			return;
		case PlaceShelves:
			if(!_shelves.count)
			{
				if(button == RemoteSelect) [self loadHome];
				else if(button == RemoteUp && _topics) { _place = PlaceTopics; _topics.hasFocus = YES; }
				else if(button == RemoteUp) { _place = PlaceSearchBar; [self paintSearchBar:YES]; }
				else if(button == RemoteLeft || button == RemoteMenu) [self openGuide];
				return;
			}
			if(button == RemoteUp) [self moveRow:-1];
			else if(button == RemoteDown) [self moveRow:1];
			else if(button == RemoteRight) [_shelves[_row] moveBy:1];
			else if(button == RemoteLeft) { if(![_shelves[_row] moveBy:-1]) [self openGuide]; }
			else if(button == RemoteMenu) [self openGuide];
			else if(button == RemoteSelect) [self play:[_shelves[_row] videos][[_shelves[_row] column]]];
			return;
	}
}

- (BOOL)prefersStatusBarHidden { return YES; }

@end
