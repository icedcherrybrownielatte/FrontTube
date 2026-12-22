// FrontTube: a native copy of YouTube's February 2018 TV app (the youtube.com/tv client the Apple TV app used
// from its 2018 redesign) for the Apple TV 3. Opened from its tile on the Apple TV's own home screen (tile/Tile.m, needs
// nothing but the jailbreak's MobileSubstrate) or from ATVHome. Its Info.plist keeps iOS2TV out (ATVNativeUI) and
// tells ATVHome that the app uses Menu itself (ATVHandlesMenu).
#import <UIKit/UIKit.h>
#import <signal.h>
#import <notify.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import "Log.h"
#import "Remote.h"
#import "Browse.h"
#import "App.h"
#import "Style.h"
#import "Assets.h"
#import "Config.h"
#import "Update.h"

// Posted to be closed by ATVHome, which then does what Menu does for other apps (sysapp/app/Apps.h, same name).
#define kAppCloseNotification "com.atv.home.closeapp"

// The remote's buttons come straight to this app (UIPhysicalButtonsEvent), so no ATVHome is in front of it: the Apple
// TV's home screen started it and comes back when the process ends. ATVHome keeps the buttons and passes them on.
static BOOL gDirectButtons;

void AppClose(void)
{
	LogLine(@"closing (%@)", gDirectButtons ? @"exit, back to the Apple TV home screen" : @"asking ATVHome");
	if(gDirectButtons) exit(0);
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR(kAppCloseNotification), NULL, NULL, YES);
}

@interface YTApplication : UIApplication
@end

@implementation YTApplication
// The remote's buttons come as UIPhysicalButtonsEvent: read here, then handled by UIKit as usual.
- (void)sendEvent:(UIEvent *)event
{
	if([NSStringFromClass([event class]) isEqualToString:@"UIPhysicalButtonsEvent"]) gDirectButtons = YES;
	RemoteHandleEvent(event);
	[super sendEvent:event];
}
@end

@interface YTDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation YTDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options
{
	LogLine(@"started, screen %@ scale %.1f", NSStringFromCGRect([UIScreen mainScreen].bounds), [UIScreen mainScreen].scale);
	AssetsPrepare();
	ConfigLoad();
	IconsLogFonts();
	RemoteListen();   // the remote's buttons when ATVHome passes them on (without ATVHome nothing comes here)
	self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
	self.window.rootViewController = [Browse new];
	[self.window makeKeyAndVisible];
	ConfigFetch();
	// Later, so they do not compete with the first page on the one core.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ AssetsRefresh(); UpdateCheck(); });
	return YES;
}

// On the screen now: the tile waits for this (tile/Tile.m).
- (void)applicationDidBecomeActive:(UIApplication *)application { notify_post("com.atv.fronttube.started"); }
@end

// Older builds of iOS2TV do not know ATVNativeUI: they tell the app a small, upright screen, and everything came out tiny
// and sideways (seen on an AppleTV3,1, 2026-12-22). When a tweak has replaced the screen's size, the app starts itself
// again without tweaks: same process, before anything is shown. The tweak's name is logged by the second start.
#define kAlone "FRONTTUBE_ALONE"
static void startAlone(char *argv[])
{
	if(getenv(kAlone)) return;
	Method m = class_getInstanceMethod([UIScreen class], @selector(bounds));
	Dl_info by;
	if(!m || !dladdr((void *)method_getImplementation(m), &by) || !by.dli_fname || strstr(by.dli_fname, "/UIKit.framework/")) return;
	char path[1024];
	uint32_t size = sizeof(path);
	if(_NSGetExecutablePath(path, &size) != 0) return;
	setenv(kAlone, by.dli_fname, 1);
	setenv("_MSSafeMode", "1", 1);
	unsetenv("DYLD_INSERT_LIBRARIES");
	execv(path, argv);   // comes back only when it failed: then on as before
}

int main(int argc, char *argv[])
{
	@autoreleasepool {
		startAlone(argv);
		LogOpen();
		if(getenv(kAlone)) LogLine(@"started without tweaks: %s had changed the screen", getenv(kAlone));
		// The local stream servers write to sockets AVPlayer may close at any time (seeks, item changes): a write to a
		// closed one must return EPIPE instead of ending the app with SIGPIPE (silently: no crash report is written).
		signal(SIGPIPE, SIG_IGN);
		return UIApplicationMain(argc, argv, NSStringFromClass([YTApplication class]), NSStringFromClass([YTDelegate class]));
	}
}
