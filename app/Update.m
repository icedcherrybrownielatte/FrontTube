#import "Update.h"
#import "Assets.h"
#import "Config.h"
#import "Fetch.h"
#import "Signed.h"
#import "Log.h"

// The helper's inbox (helper/main.m has the same names). "request" is written last: launchd starts the helper on it.
#define kInbox kDataDir @"/update"
static const NSUInteger kMaxPackage = 32 << 20;
static NSString *const kKey = @"AutomaticUpdates";

BOOL UpdateEnabled(void)
{
	id v = [[NSUserDefaults standardUserDefaults] objectForKey:kKey];
	return v ? [v boolValue] : YES;
}

void UpdateSetEnabled(BOOL on)
{
	[[NSUserDefaults standardUserDefaults] setBool:on forKey:kKey];
	// One that waits for the app to close is taken back.
	if(!on) [[NSFileManager defaultManager] removeItemAtPath:kInbox @"/request" error:nil];
}

void UpdateCheck(void)
{
	NSString *url = RepoFile(@"update.signed");
	if(!url || !UpdateEnabled()) return;
	Fetch(url, 64 << 10, nil, ^(NSData *file, NSString *etag) {
		if(!file) return;
		NSDictionary *u = SignedPayload(file, @"update");
		NSString *version = u[@"version"], *name = u[@"file"];
		NSString *mine = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
		if(![version isKindOfClass:[NSString class]] || ![name isKindOfClass:[NSString class]] || [name rangeOfString:@"/"].location != NSNotFound)
			{ LogLine(@"update: the repo's notice is refused"); return; }
		if([version compare:mine options:NSNumericSearch] != NSOrderedDescending) { LogLine(@"update: %@ is the newest", mine); return; }
		LogLine(@"update: %@ -> %@", mine, version);
		Fetch(RepoFile(name), kMaxPackage, nil, ^(NSData *package, NSString *etag) {
			if(!package || !UpdateEnabled()) return;
			if(package.length != [u[@"size"] unsignedIntegerValue]) { LogLine(@"update: the package has the wrong size"); return; }
			[[NSFileManager defaultManager] createDirectoryAtPath:kInbox withIntermediateDirectories:YES attributes:nil error:nil];
			BOOL ok = [package writeToFile:kInbox @"/package.deb" atomically:YES] && [file writeToFile:kInbox @"/update.signed" atomically:YES]
				&& [[version dataUsingEncoding:NSUTF8StringEncoding] writeToFile:kInbox @"/request" atomically:YES];
			LogLine(@"update: %@", ok ? @"ready, installed when the app closes" : @"could not be kept");
		});
	});
}
