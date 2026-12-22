// Assets: the app's pictures and icon font, each of which can be replaced (docs/ASSETS.md). Looked for in this order,
// file by file; a missing or broken one falls through to the next:
//   1. /var/mobile/Library/FrontTube/assets/               the user's: unpacked from assets.zip next to it
//   2. /Library/Application Support/FrontTube/Assets/      an installed asset package's
//   3. FrontTube.app/Assets/                               given to build.sh --assets
//   4. FrontTube.app/                                      FrontTube's own
#import <UIKit/UIKit.h>

UIImage *AssetImage(NSString *name);          // nil when there is none
NSString *AssetFontName(NSString *name);      // registers the font; its PostScript name, or nil

// At start: unpacks assets.zip when it is new or changed, and removes the unpacked files when it is gone.
void AssetsPrepare(void);
// In the background: fetches the zip named by AssetsURL in settings.plist, if any, for the next start.
void AssetsRefresh(void);

// A value from /var/mobile/Library/FrontTube/settings.plist (which the user may write); nil when absent or no string.
NSString *SettingString(NSString *key);
#define kDataDir @"/var/mobile/Library/FrontTube"
