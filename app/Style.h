// Style: the 2018 YouTube TV client's look, as its February 2018 build (17499bfb) draws it in a 1920x1080 window
// with the Apple TV look on (supportsAppleTvUx); the browse page (background, tiles, shelves) has since been moved to
// the October 2017 build 24139dc7's look (measure_2017/*.json). Every value here was measured from those builds in Chrome
// (serve.py with YT_MEASURE=1 and tools/measure.js; boxes and computed styles in measure/*.json).
// Layout is in those 1920x1080 units; the root view is scaled to the screen.
#import <UIKit/UIKit.h>

static inline UIColor *RGB(int r, int g, int b) { return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1]; }
static inline UIColor *RGBA(int r, int g, int b, CGFloat a) { return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:a]; }

// Fonts. Roboto: the package carries Google's Apache-2.0 release (fonts/); without it, Helvetica Neue at the same size.
// Icons: Material Icons (Apache-2.0, fonts/), the glyphs below translated to it, or a custom icon font (Icons.m).
static inline UIFont *Roboto(CGFloat size) { return [UIFont fontWithName:@"Roboto-Regular" size:size] ?: [UIFont fontWithName:@"HelveticaNeue" size:size]; }
static inline UIFont *RobotoBold(CGFloat size) { return [UIFont fontWithName:@"Roboto-Bold" size:size] ?: [UIFont fontWithName:@"HelveticaNeue-Bold" size:size]; }
UIFont *Icons(CGFloat size);
#define kIconGaming IconsExtra(@"\uf100")
#define kIconNews IconsExtra(@"\uf101")
NSString *IconsExtra(NSString *glyph);
BOOL IconsHaveLogo(void);   // a custom icon font with the logo glyph
void IconsLogFonts(void);
// The page background and the settings tiles' sheen: drawn, or custom pictures (Icons.m).
UIImage *YTBackground(void);
UIImage *YTSheen(void);

// Glyphs of the icon font (the CSS ::before contents).
#define kIconSearch @""
#define kIconLogo @""
#define kIconHome @""        // icon-guide-what-to-watch
#define kIconSettings @""    // icon-player-settings
#define kIconEllipsis @""
#define kIconDelete @""      // icon-key-delete
#define kIconSubscriptions @""   // icon-guide-my-subs
#define kIconLibrary @""         // icon-folder (the guide's TAB_LIBRARY)
#define kIconHistory @""         // icon-guide-history
#define kIconMusic @""           // icon-music
#define kIconPeople @""          // icon-people (SIGN_IN)

#define kBackground RGB(47, 47, 47)
#define kRed RGB(223, 35, 35)

// A label in one of the fonts above.
static inline UILabel *MakeLabel(CGRect frame, UIFont *font, UIColor *color, NSString *text)
{
	UILabel *l = [[UILabel alloc] initWithFrame:frame];
	l.font = font;
	l.textColor = color;
	l.text = text;
	l.backgroundColor = [UIColor clearColor];
	return l;
}
