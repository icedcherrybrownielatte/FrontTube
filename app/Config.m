#import "Config.h"
#import "Assets.h"
#import "Fetch.h"
#import "Signed.h"
#import "Log.h"

#define kFile kDataDir @"/config.signed"

static NSDictionary *gValues;
static NSInteger gSerial;

static NSDictionary *defaults(void)
{
	static NSDictionary *d;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		d = @{
			@"tv_client_version": @"7.20261202.16.00",   // youtube.com/tv on 2026-12-07
			@"tv_user_agent": @"Mozilla/5.0 (Linux armeabi-v7a; Android 7.1.2; Fire OS 6.0) Cobalt/22.lts.3.306369-gold (unlike Gecko) v8/8.8.278.8-jit gles Starboard/13, Amazon_ATV_mediatek8695_2019/NS6294 (Amazon, AFTMM, Wireless) com.amazon.firetv.youtube/22.3.r2.v66.0",
			// The id YouTube's own TV web client signs in with; public, sent by every TV that uses it.
			@"oauth_client_id": @"861556708454-d6dlm3lh05idd8npek18k6be8ba3oc68.apps.googleusercontent.com",
			@"oauth_client_secret": @"SboVhoG9s0rNafixCSGGKXAT",
			@"vision_version": @"0.1",
			@"vision_user_agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15",
			@"android_version": @"20.10.38",
			@"android_user_agent": @"com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
			@"ios_version": @"20.10.4",
			@"ios_user_agent": @"com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
			@"web_version": @"2.20260623.01.00",
			@"nsig_url": @"https://preloading.dev/tweaks/tubereplacer/nsig_function.php",
			@"route_vision": @YES,   // the HLS route
			@"route_sabr": @YES,     // the fallback
		};
	});
	return d;
}

static id value(NSString *key)
{
	id base = defaults()[key], v = gValues[key];
	Class kind = [base isKindOfClass:[NSString class]] ? [NSString class] : [NSNumber class];
	return [v isKindOfClass:kind] && !([v isKindOfClass:[NSString class]] && ![v length]) ? v : base;
}

NSString *ConfigString(NSString *key) { return value(key); }
BOOL ConfigOn(NSString *key) { return [value(key) boolValue]; }

NSString *RepoFile(NSString *name)
{
	NSString *base = SettingString(@"RepoURL") ?: REPO_URL;
	if(!base.length) return nil;
	return [[base hasSuffix:@"/"] ? base : [base stringByAppendingString:@"/"] stringByAppendingString:name];
}

// Takes the file when its signature is right and it is not older than the one in use (an old file sent again).
static BOOL take(NSData *file)
{
	NSDictionary *d = SignedPayload(file, @"config");
	NSInteger serial = [d[@"serial"] isKindOfClass:[NSNumber class]] ? [d[@"serial"] integerValue] : 0;
	if(serial <= 0 || serial < gSerial || ![d[@"values"] isKindOfClass:[NSDictionary class]]) return NO;
	gSerial = serial;
	gValues = d[@"values"];
	return YES;
}

void ConfigLoad(void)
{
	NSData *file = [NSData dataWithContentsOfFile:kFile];
	if(!file) { LogLine(@"config: built in"); return; }
	if(take(file)) LogLine(@"config: kept copy, serial %ld", (long)gSerial);
	else { LogLine(@"config: the kept copy is bad: built in"); [[NSFileManager defaultManager] removeItemAtPath:kFile error:nil]; }
}

void ConfigFetch(void)
{
	NSString *url = RepoFile(@"config.signed");
	if(!url) return;
	Fetch(url, 64 << 10, nil, ^(NSData *data, NSString *etag) {
		if(!data) return;
		if(!take(data)) { LogLine(@"config: the repo's is refused (signature or age)"); return; }
		[data writeToFile:kFile atomically:YES];
		LogLine(@"config: from the repo, serial %ld", (long)gSerial);
	});
}
