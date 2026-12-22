// Icons: Material Icons (Apache-2.0, fonts/), or a custom icon font when there is one (Assets.h). The code names glyphs
// by the 2018 TV client's private-use codes; for Material Icons they are translated here, and a custom font must use
// them itself (the table below, also in docs/ASSETS.md). The background and the sheen are drawn unless replaced.
#import "Style.h"
#import "Log.h"
#import <objc/runtime.h>
#import "Assets.h"
#import <CoreText/CoreText.h>

static NSString *const kMaterialIcons = @"MaterialIcons-Regular";

// A custom icon font (Assets.h, icons.ttf), registered once; nil without one.
static NSString *customFont(void)
{
	static NSString *name;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ name = AssetFontName(@"icons.ttf"); });
	return name;
}

UIFont *Icons(CGFloat size)
{
	UIFont *f = customFont() ? [UIFont fontWithName:customFont() size:size] : nil;
	return f ?: [UIFont fontWithName:kMaterialIcons size:size];
}

// The 2018 font has no glyph for these, so a custom font made like it has none either.
NSString *IconsExtra(NSString *glyph) { return customFont() ? @"" : glyph; }

BOOL IconsHaveLogo(void)
{
	if(!customFont()) return NO;
	CTFontRef f = CTFontCreateWithName((__bridge CFStringRef)customFont(), 48, NULL);
	if(!f) return NO;
	UniChar c = 0xE98D;
	CGGlyph g = 0;
	BOOL has = CTFontGetGlyphsForCharacters(f, &c, &g, 1) && g;
	CFRelease(f);
	return has;
}

// The glyphs (private-use codes, as written in Style.h, Player.m, SettingsPage.m, QualityDialog.m) and
// the Material Icons glyph of the same meaning (font/MaterialIcons-Regular.codepoints). The logo (e98d) has none:
// logo.png stands for it.
static NSDictionary *materialGlyphs(void)
{
	static NSDictionary *map;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		map = @{
			@0xE96B: @0xE8B6,   // search
			@0xE927: @0xE88A,   // home (what to watch)
			@0xE952: @0xE8B8,   // settings
			@0xE91A: @0xE5D3,   // ellipsis: more_horiz
			@0xE930: @0xE14A,   // key delete: backspace
			@0xE924: @0xE064,   // my subscriptions
			@0xE920: @0xE2C7,   // folder (library)
			@0xE923: @0xE889,   // history
			@0xE92D: @0xE889,   // recent search (icon-history of the February 2018 CSS): history
			@0xE900: @0xE853,   // account glyph of the sign-out toast (icon-account-circle): account_circle
			@0xE93D: @0xE405,   // music: music_note
			@0xE93F: @0xE7FD,   // people (sign in): person
			@0xE908: @0xE5CA,   // check (quality dialog)
			@0xE94E: @0xE037,   // player play: play_arrow
			@0xE94D: @0xE034,   // player pause
			@0xE94F: @0xE045,   // player previous: skip_previous
			@0xE94C: @0xE044,   // player next: skip_next
			@0xE993: @0xE052,   // hd
			@0xE943: @0xE01C,   // closed captions
			@0xE934: @0xE8DC,   // like: thumb_up
			@0xE916: @0xE8DB,   // dislike: thumb_down
			@0xE936: @0xE064,   // subscribe (logo lozenge): subscriptions
			@0xE91F: @0xE153,   // flag (report)
			@0xE970: @0xE87F,   // settings feedback: feedback
			@0xE93C: @0xE3A1,   // multiaudio: audiotrack
			@0xE904: @0xE868,   // bug_report (stats for nerds)
			@0xE969: @0xE8FA,   // clear search history: youtube_searched_for
			@0xE972: @0xE333,   // link with TV code: tv
			@0xE971: @0xE887,   // help
			@0xE977: @0xE32A,   // privacy & terms: security
			@0xE96D: @0xE834,   // settings check: check_box
			@0xF100: @0xE30F,   // gaming: gamepad (FrontTube's own codes, see IconsExtra)
			@0xF101: @0xE80B,   // news: public
			@0xE978: @0xE835,   // settings uncheck: check_box_outline_blank
		};
	});
	return map;
}

static NSString *toMaterial(NSString *text)
{
	NSDictionary *map = materialGlyphs();
	NSMutableString *out = [NSMutableString stringWithCapacity:text.length];
	BOOL changed = NO;
	for(NSUInteger i = 0; i < text.length; i++)
	{
		unichar c = [text characterAtIndex:i];
		if(c < 0xE000 || c > 0xF8FF) { [out appendFormat:@"%C", c]; continue; }
		changed = YES;
		NSNumber *m = map[@(c)];
		if(m) [out appendFormat:@"%C", (unichar)m.unsignedShortValue];
	}
	return changed ? out : text;
}

// Every label that shows an icon is given its font first and its glyph after (MakeLabel, and the places that change
// a glyph later), so the glyph is translated where the text is set: one place instead of every call site.
static IMP gSetText;
static void setTextMapped(UILabel *self, SEL _cmd, NSString *text)
{
	if(text.length && [self.font.fontName isEqualToString:kMaterialIcons]) text = toMaterial(text);
	((void (*)(id, SEL, NSString *))gSetText)(self, _cmd, text);
}

@implementation UILabel (YTIcons)
+ (void)load
{
	Method m = class_getInstanceMethod([UILabel class], @selector(setText:));
	gSetText = method_setImplementation(m, (IMP)setTextMapped);
}
@end

// The October 2017 build's img/default_bg.png is a soft grey radial gradient, 1152x648: about 60 near the top middle,
// 40 in the centre, 17-21 at the edges (measured). Drawn here at a quarter of the page and stretched.
UIImage *YTBackground(void)
{
	UIImage *custom = AssetImage(@"background.png");
	if(custom) return custom;
	CGSize size = CGSizeMake(960, 540);
	UIGraphicsBeginImageContextWithOptions(size, YES, 1);
	CGContextRef c = UIGraphicsGetCurrentContext();
	CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
	CGFloat comps[] = {60 / 255.0, 1, 50 / 255.0, 1, 40 / 255.0, 1, 22 / 255.0, 1, 17 / 255.0, 1};
	CGFloat locs[] = {0, 0.18, 0.36, 0.65, 1};
	CGGradientRef g = CGGradientCreateWithColorComponents(gray, comps, locs, 5);
	CGPoint centre = CGPointMake(size.width * 0.5, size.height * 0.17);
	CGContextDrawRadialGradient(c, g, centre, 0, centre, size.width * 0.52, kCGGradientDrawsAfterEndLocation);
	CGGradientRelease(g);
	CGColorSpaceRelease(gray);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

// The settings tiles' sheen (a light sweep over the focused tile): a diagonal white band, transparent at its edges.
UIImage *YTSheen(void)
{
	UIImage *custom = AssetImage(@"sheen.png");
	if(custom) return custom;
	CGSize size = CGSizeMake(256, 256);
	UIGraphicsBeginImageContextWithOptions(size, NO, 1);
	CGContextRef c = UIGraphicsGetCurrentContext();
	CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
	CGFloat comps[] = {1, 1, 1, 0, 1, 1, 1, 0.28, 1, 1, 1, 0};
	CGFloat locs[] = {0.25, 0.5, 0.75};
	CGGradientRef g = CGGradientCreateWithColorComponents(rgb, comps, locs, 3);
	CGContextDrawLinearGradient(c, g, CGPointZero, CGPointMake(size.width, size.height), 0);
	CGGradientRelease(g);
	// Faded out towards the bottom: the picture ends inside the tile.
	CGFloat fade[] = {0, 0, 0, 1, 0, 0, 0, 0}, fadeAt[] = {0.45, 1};
	g = CGGradientCreateWithColorComponents(rgb, fade, fadeAt, 2);
	CGContextSetBlendMode(c, kCGBlendModeDestinationIn);
	CGContextDrawLinearGradient(c, g, CGPointZero, CGPointMake(0, size.height), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
	CGGradientRelease(g);
	CGColorSpaceRelease(rgb);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

void IconsLogFonts(void)
{
	LogLine(@"fonts: icons %@, Roboto %@", customFont() ?: [UIFont fontWithName:kMaterialIcons size:12] ? @"Material Icons" : @"MISSING",
		[UIFont fontWithName:@"Roboto-Regular" size:12] ? @"yes" : @"no (Helvetica Neue)");
}
