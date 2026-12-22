#import "Assets.h"
#import "AssetZip.h"
#import "Fetch.h"
#import "Log.h"
#import <CoreText/CoreText.h>

#define kUserDir kDataDir @"/assets"
#define kZip kDataDir @"/assets.zip"
#define kState kDataDir @"/assets.plist"       // the zip last unpacked, and the address it came from
static const NSUInteger kMaxZip = 16 << 20, kMaxFile = 4 << 20;
static const uint32_t kMaxSide = 2048;         // pixels; the TV has 512 MB for everything

static NSArray *dirs(void)
{
	NSString *bundle = [NSBundle mainBundle].bundlePath;
	return @[kUserDir, @"/Library/Application Support/FrontTube/Assets", [bundle stringByAppendingPathComponent:@"Assets"], bundle];
}

NSString *SettingString(NSString *key)
{
	id v = [NSDictionary dictionaryWithContentsOfFile:kDataDir @"/settings.plist"][key];
	return [v isKindOfClass:[NSString class]] && [v length] ? v : nil;
}

static BOOL usablePNG(NSData *d)
{
	uint32_t w, h;
	return d.length <= kMaxFile && AssetPNGSize(d.bytes, d.length, &w, &h) == 0 && w <= kMaxSide && h <= kMaxSide;
}

static CGFontRef copyFont(NSData *d)
{
	if(!d.length || d.length > kMaxFile) return NULL;
	CGDataProviderRef p = CGDataProviderCreateWithCFData((__bridge CFDataRef)d);
	CGFontRef f = CGFontCreateWithDataProvider(p);
	CGDataProviderRelease(p);
	return f;
}

UIImage *AssetImage(NSString *name)
{
	for(NSString *dir in dirs())
	{
		NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:name]];
		if(!d) continue;
		UIImage *image = usablePNG(d) ? [UIImage imageWithData:d] : nil;
		if(image) return image;
		LogLine(@"asset %@ in %@ is not usable", name, dir);
	}
	return nil;
}

NSString *AssetFontName(NSString *name)
{
	// The app once hung in the calls below at start (2026-12-21), while mobileassetd kept the processor busy (see
	// tile/Tile.m). Asking for the families first loads the system's list; whether it helps is not certain.
	[UIFont familyNames];
	for(NSString *dir in dirs())
	{
		NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:name]];
		if(!d) continue;
		CGFontRef f = copyFont(d);
		CFErrorRef error = NULL;
		// Not registered is no failure by itself: a font of that name may be there already (Material Icons in a zip).
		if(f) CTFontManagerRegisterGraphicsFont(f, &error);
		NSString *postScript = f ? (__bridge_transfer NSString *)CGFontCopyPostScriptName(f) : nil;
		if(f) CGFontRelease(f);
		if(error) CFRelease(error);
		if(postScript.length && [UIFont fontWithName:postScript size:12]) return postScript;
		LogLine(@"asset %@ in %@ is not usable", name, dir);
	}
	return nil;
}

static NSString *stampOf(NSDictionary *attributes)
{
	return attributes ? [NSString stringWithFormat:@"%llu %.0f", attributes.fileSize, attributes.fileModificationDate.timeIntervalSince1970] : nil;
}

void AssetsPrepare(void)
{
	[UIFont familyNames];   // before a font from the zip is tried (see AssetFontName)
	NSFileManager *fm = [NSFileManager defaultManager];
	NSMutableDictionary *state = [NSMutableDictionary dictionaryWithContentsOfFile:kState] ?: [NSMutableDictionary dictionary];
	NSString *url = SettingString(@"AssetsURL");
	// A zip fetched from an address goes when the address is taken out of the settings or changed; one the user put in
	// its place (another stamp) stays.
	if(state[@"url"] && ![state[@"url"] isEqual:url ?: @""])
	{
		if([stampOf([fm attributesOfItemAtPath:kZip error:nil]) isEqual:state[@"fetched"]]) [fm removeItemAtPath:kZip error:nil];
		[state removeObjectsForKeys:@[@"url", @"etag", @"fetched"]];
		[state writeToFile:kState atomically:YES];
	}
	NSDictionary *attributes = [fm attributesOfItemAtPath:kZip error:nil];
	if(!attributes)
	{
		if([fm fileExistsAtPath:kUserDir]) { [fm removeItemAtPath:kUserDir error:nil]; LogLine(@"assets: no zip any more, the defaults are back"); }
		[state removeObjectForKey:@"stamp"];
		if(state.count) [state writeToFile:kState atomically:YES]; else [fm removeItemAtPath:kState error:nil];
		return;
	}
	NSString *stamp = stampOf(attributes);
	if([stamp isEqual:state[@"stamp"]]) return;

	// Written before the work: a zip that ends the app is not tried again at every start.
	state[@"stamp"] = stamp;
	[state writeToFile:kState atomically:YES];
	[fm removeItemAtPath:kUserDir error:nil];
	NSData *zip = attributes.fileSize <= kMaxZip ? [NSData dataWithContentsOfFile:kZip] : nil;
	[fm createDirectoryAtPath:kUserDir withIntermediateDirectories:YES attributes:nil error:nil];
	NSMutableArray *used = [NSMutableArray array];
	for(NSString *name in @[@"icons.ttf", @"background.png", @"sheen.png", @"splash.png", @"logo.png"])
	{
		uint8_t *bytes;
		size_t length;
		if(AssetZipRead(zip.bytes, zip.length, name.UTF8String, kMaxFile, &bytes, &length)) continue;
		NSData *d = [NSData dataWithBytesNoCopy:bytes length:length freeWhenDone:YES];
		BOOL ok;
		if([name hasSuffix:@".png"]) ok = usablePNG(d) && [UIImage imageWithData:d];
		else { CGFontRef f = copyFont(d); ok = f != NULL; if(f) CGFontRelease(f); }
		if(ok && [d writeToFile:[kUserDir stringByAppendingPathComponent:name] atomically:YES]) [used addObject:name];
		else LogLine(@"assets: %@ is not usable, left out", name);
	}
	LogLine(@"assets: from the zip: %@", used.count ? [used componentsJoinedByString:@", "] : @"nothing usable");
}

void AssetsRefresh(void)
{
	NSString *url = SettingString(@"AssetsURL");
	if(!url) return;
	NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:kState];
	NSString *etag = [state[@"url"] isEqual:url] && [[NSFileManager defaultManager] fileExistsAtPath:kZip] ? state[@"etag"] : nil;
	Fetch(url, kMaxZip, etag, ^(NSData *data, NSString *newTag) {
		if(!data) return;   // failed, or unchanged
		if(data.length < 22 || memcmp(data.bytes, "PK", 2)) { LogLine(@"assets: %@ is no zip", url); return; }
		if([[NSData dataWithContentsOfFile:kZip] isEqualToData:data]) return;
		if(![data writeToFile:kZip atomically:YES]) return;
		NSMutableDictionary *s = [NSMutableDictionary dictionaryWithContentsOfFile:kState] ?: [NSMutableDictionary dictionary];
		s[@"url"] = url;
		s[@"fetched"] = stampOf([[NSFileManager defaultManager] attributesOfItemAtPath:kZip error:nil]) ?: @"";
		if(newTag) s[@"etag"] = newTag; else [s removeObjectForKey:@"etag"];
		[s writeToFile:kState atomically:YES];
		LogLine(@"assets: fetched %lu bytes, used from the next start", (unsigned long)data.length);
	});
}
