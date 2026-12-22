// YTData: videos from YouTube's data API (innertube, www.youtube.com/youtubei/v1), as today's TV client asks for
// them, and their thumbnails. The 2018 client's home feed is not available signed out any more, so the home page is
// built from searches, one shelf each (as serve.py does for the PC copy of the web app).
#import <UIKit/UIKit.h>

@interface YTVideo : NSObject
@property (nonatomic, copy) NSString *videoID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *channel;   // without the client's "by "
@property (nonatomic, copy) NSString *views;     // "88M views", "1.2K watching"; may be empty
@property (nonatomic, copy) NSString *age;       // "1 month ago", "Streamed 6 hours ago"; may be empty
@property (nonatomic, copy) NSString *length;    // "3:50"; empty for live videos
@property (nonatomic) NSInteger watched;         // percent of it the account has watched (0-100); 0 when none or signed out
// Where playback starts (resume, as the 2018 client did: its watch call took a start time): the watch endpoint's
// startTimeSeconds, else the share watched of its length; 0 from the start (not watched, nearly all watched, signed out).
@property (nonatomic) double startSeconds;
@property (nonatomic, readonly) NSString *thumbnailURL;   // mqdefault (320x180), what the 2018 client shows
@end

@interface YTShelf : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSArray *videos;   // YTVideo
// The row's next page, as the 2018 client loaded it at the row's end (its horizontalList continuations): the token
// and the call it goes to ("search" or "browse"); nil at the row's end.
@property (nonatomic, copy) NSString *continuation;
@property (nonatomic, copy) NSString *endpoint;
@end

// The home page's shelves: (title, search) pairs.
extern NSArray *YTHomeShelves(void);

// One search: the videos it finds (shorts, playlists and channels left out), YouTube's first page (20), with the token
// for the next. results is never nil (its videos may be empty). Called on the main thread.
void YTSearch(NSString *query, void (^done)(YTShelf *results, NSError *error));
// A row's next page (YTShelf continuation and endpoint): its videos and the token after them (nil at the end; videos
// empty on failure). Called on the main thread.
void YTMoreVideos(NSString *endpoint, NSString *token, void (^done)(NSArray *videos, NSString *next));

// Search suggestions for what is typed so far, as the 2018 client asked for them (clients1.google.com/complete/search,
// client youtube-lr, ds yt; it still answers): at most 10, in order; empty on failure. Called on the main thread.
void YTSuggestions(NSString *query, void (^done)(NSArray *suggestions));

// The signed-in home's topic row: title and today's browse id of each topic. Today's signed-in TV home has no category
// row; the 2017/2018 client drew one (topics_header.html) from header.topicsHeaderRenderer. These are the pages
// today's signed-in guide lists (FEwhat_to_watch is the home itself).
extern NSArray *YTTopics(void);
// A signed-in browse page (one of YTTopics) as shelves of videos, and the token for the shelves below them (the 2018
// client's sectionList continuation, loaded as the last shelves come up; nil when none). Called on the main thread.
void YTLoadBrowse(NSString *browseId, void (^done)(NSArray *shelves, NSString *more, NSError *error));
// The next shelves of a browse page and the token after them (nil at the end). Called on the main thread.
void YTMoreShelves(NSString *token, void (^done)(NSArray *shelves, NSString *more));

// The signed-in account's name and picture URL (either may be nil), for the guide's account header: today's
// account/accounts_list, its selected accountItem (the 2018 guide had them at accountListHeader.activeAccountHeaderRenderer).
// Called on the main thread.
void YTAccount(void (^done)(NSString *name, NSString *photoURL));

// The home page: one shelf per YTHomeShelves entry, in that order, empty ones left out. Called on the main thread.
void YTLoadHome(void (^done)(NSArray *shelves, NSError *error));

// A thumbnail, decoded off the main thread and kept in a small cache. Called on the main thread (nil on failure).
void YTImage(NSString *url, void (^done)(UIImage *image));

// A video for playback. YouTube streams only over SABR now (see SabrStream), so this builds a SabrStream that POSTs the
// SABR protobuf, transmuxes to MPEG-TS and serves local HLS. `done` gets the live SabrStream (retain it for the whole
// of playback — releasing it stops the local server), the local master.m3u8 URL to hand AVPlayer, the length in
// seconds, or a problem string. Called on the main thread.
void YTStream(NSString *videoID, void (^done)(id sabrStream, NSURL *url, double seconds, NSString *problem));
// The heights of an HLS master's video variants, highest first.
NSArray *YTMasterHeights(NSString *master);
// The master for one quality: height > 0, only that height's variants; 0 (Auto), every variant, the first being the
// best that the bandwidth estimate (bits/s) allows, since AVPlayer starts on the first and switches from there.
NSString *YTMasterFor(NSString *master, int height, double bitsPerSecond);
// The height and BANDWIDTH (bits/s) of the master's variant whose playlist is at uri; 0 when it is not one of them.
int YTMasterVariantHeight(NSString *master, NSString *uri, double *bandwidth);

// From the watch-next answer: the picture of a video's channel (or nil), the suggested videos (Shorts left out;
// may be empty), the video autoplay goes to (autoplay.autoplay.sets[0], one of related; nil when none) and its countdown
// in seconds (autoplay.countDownSecs, the field the 2018 client read; 0 when none). Called on the main thread.
void YTWatchNext(NSString *videoID, void (^done)(NSString *avatarURL, NSArray *related, YTVideo *autoplay, NSInteger countDown));

// A video's storyboard: the small frames YouTube keeps for seeking, in sheets of cols x rows (the player answer's
// storyboards.playerStoryboardSpecRenderer.spec, the largest level). Asked as the iOS client, whose sheets are JPEG
// (the Android client's are WebP, which iOS 8 cannot read; the TV and visionOS answers have none; tested 2026-12-20).
@interface YTStoryboard : NSObject
@property (nonatomic, readonly) NSUInteger count;   // frames
- (NSUInteger)frameAt:(double)seconds length:(double)length;
// The sheet a frame is on, and the frame's rectangle in that sheet in pixels.
- (NSString *)sheetURLFor:(NSUInteger)frame rect:(CGRect *)rect;
@end
void YTLoadStoryboard(NSString *videoID, void (^done)(YTStoryboard *storyboard));   // nil when there is none

// Kept on the TV (user defaults). Autoplay: the settings page's toggle (the 2018 client's "autoplay-enabled"), on by
// default. Recent searches: what the 2018 client kept in its "recent-searches" (searchHistoryService): the last 10
// queries a result was chosen for, newest first, each at most 100 characters.
BOOL YTAutoplay(void);
void YTSetAutoplay(BOOL on);
NSArray *YTRecentSearches(void);
void YTAddRecentSearch(NSString *query);
void YTClearRecentSearches(void);

// The TV client's current player script and its signatureTimestamp (0 if not found). Called on the main thread.
void YTPlayerScript(void (^done)(NSString *script, NSInteger sts));
