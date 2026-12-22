// FrontTubeTile: the FrontTube app's tile on the Apple TV's own home screen (lowtide), so the app needs nothing
// but the jailbreak (MobileSubstrate): no ATVHome, no iOS2TV, no launcher tweak.
//  - The tile is /Applications/AppleTV.app/FrontTube.appliance, a COMPUTERSAppliance with its own identifier, as the
//    old Files and aesTVus tiles were; this dylib answers for that one instance and passes every other one on.
//  - Selecting it starts /Applications/FrontTube.app through LaunchServices. lowtide's ATVProcessManager refuses
//    third-party apps (_applicationSafeForUseOnline:), so that check is let through for this one bundle id.
//  - For a minute or so after the home screen starts (as after installing), Apple's mobileassetd can take the whole
//    processor. An app opened then may get none, hang until the system ends it, and leave a black screen when opened
//    again at once (seen 2026-12-21 and 22). So the app is opened when the processor has time again (calm), and if it is
//    not on the screen (kStarted) kStartTicks later, it is ended and opened again, kRetries times, then given up.
//  - Meanwhile a "Starting" screen stays up, covered by the 2018 client's splash; it goes away when the app's process
//    ends, which brings the home screen back.
// The app reads the remote itself and exits on Menu in its guide (app/main.m, AppClose).
// Built without ARC, like the other lowtide tweaks.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#include <sys/sysctl.h>
#include <string.h>
#include <sys/stat.h>
#include <signal.h>
#include <notify.h>
#include <mach/mach.h>

#define kBundleID @"com.atv.fronttube"
#define kAppPath @"/Applications/FrontTube.app"
#define kProcessName "FrontTube"
#define kStarted "com.atv.fronttube.started"   // posted by app/main.m
// In ticks of half a second:
#define kStartTicks 50      // for the app to be on the screen
#define kCalmTicks 3        // so long with time to spare before it is opened
#define kMostWait 140       // opened then in any case
#define kRetryPause 8       // for the system to be done with the one that ended
#define kRetries 2
#define kFreshSeconds 180   // the home screen counts as just started
#define kTileID "com.atv.frontrow.appliance.fronttube"

static void logline(NSString *s)
{
	const char *path = "/var/mobile/Library/FrontTube/tile.txt";
	struct stat st;
	FILE *f = fopen(path, stat(path, &st) == 0 && st.st_size > 65536 ? "w" : "a");   // capped
	if(f) { fprintf(f, "%.3f %s\n", CFAbsoluteTimeGetCurrent(), [s UTF8String]); fclose(f); }
}

static id msg(id o, const char *sel) { return o ? ((id (*)(id, SEL))objc_msgSend)(o, sel_registerName(sel)) : nil; }

// The app's process, found by name (the kernel's p_comm holds the first 16 characters of the executable's name).
static pid_t appProcess(void)
{
	int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
	size_t size = 0;
	if(sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || !size) return 0;
	size += size / 4;
	struct kinfo_proc *procs = malloc(size);
	pid_t found = 0;
	if(procs && sysctl(mib, 4, procs, &size, NULL, 0) == 0)
		for(size_t i = 0; i < size / sizeof(struct kinfo_proc) && !found; i++)
			if(strcmp(procs[i].kp_proc.p_comm, kProcessName) == 0) found = procs[i].kp_proc.p_pid;
	free(procs);
	return found;
}

static BOOL isOurs(id appliance)
{
	id info = [appliance respondsToSelector:sel_registerName("applianceInfo")] ? msg(appliance, "applianceInfo") : nil;
	const char *c = info ? [[info description] UTF8String] : NULL;
	return c && strstr(c, kTileID) != NULL;
}

// ---------------------------------------------------------------- starting the app

static CFTimeInterval gHomeStarted;

static id workspace(void)
{
	Class W = objc_getClass("LSApplicationWorkspace");
	return W ? msg((id)W, "defaultWorkspace") : nil;
}

// Known to LaunchServices once uicache has run; registering again, once, does no harm and covers a missed uicache.
// YES if it was done now: that takes a moment to reach FrontBoard (seen with the old launcher tile).
static BOOL registerApp(void)
{
	static BOOL registered;
	if(registered) return NO;
	registered = YES;
	BOOL r = ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace(), sel_registerName("registerApplication:"), [NSURL fileURLWithPath:kAppPath]);
	logline([NSString stringWithFormat:@"register %@ -> %d", kAppPath, r]);
	return YES;
}

static void openApp(void)
{
	BOOL r = ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace(), sel_registerName("openApplicationWithBundleID:"), kBundleID);
	logline([NSString stringWithFormat:@"open %@ -> %d", kBundleID, r]);
}

// YES if the processor had a fifth of its time to spare since the last call.
static BOOL timeToSpare(void)
{
	static host_cpu_load_info_data_t last;
	host_cpu_load_info_data_t now;
	mach_msg_type_number_t n = HOST_CPU_LOAD_INFO_COUNT;
	if(host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, (host_info_t)&now, &n) != KERN_SUCCESS) return YES;
	natural_t all = 0, idle = now.cpu_ticks[CPU_STATE_IDLE] - last.cpu_ticks[CPU_STATE_IDLE];
	for(int i = 0; i < CPU_STATE_MAX; i++) all += now.cpu_ticks[i] - last.cpu_ticks[i];
	last = now;
	return all > 0 && idle * 5 >= all;
}

// The 2018 client's splash (tv_20180225.html, #loader; the app shows the same one until its first page is in):
// #282828 over the whole screen, its logo picture centred at 60% of the screen's width (1152x258 at 1920x1080).
// Laid over the stock alert, which keeps doing the screen's work (Menu, being taken off, the message when the app does
// not start), as Core Animation layers on the alert's layer, not as views: BackRow calls its own methods on every
// subview of a control while laying it out, and a plain UIView there crashed lowtide (doesNotRecognizeSelector:,
// 2026-12-20; likely also why a full-screen BRImageControl did, FilesTab.inc). It never looks at sublayers.
static void fitSplash(CALayer *splash, UIView *over)
{
	// The whole screen in the alert's coordinates once it is shown; before that BackRow's 1920x1080.
	CGRect b = over.window ? [over convertRect:over.window.bounds fromView:over.window] : CGRectMake(0, 0, 1920, 1080);
	if(b.size.width < b.size.height) b = CGRectMake(b.origin.x, b.origin.y, b.size.height, b.size.width);
	CALayer *picture = [splash.sublayers count] ? [splash.sublayers objectAtIndex:0] : nil;
	CGImageRef image = (CGImageRef)picture.contents;
	CGFloat w = b.size.width * 0.6, iw = image ? CGImageGetWidth(image) : 0;
	CGFloat h = iw > 0 ? w * CGImageGetHeight(image) / iw : 0;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];   // no implicit animation of the frames
	splash.frame = b;
	picture.frame = CGRectMake((b.size.width - w) / 2, (b.size.height - h) / 2, w, h);
	[CATransaction commit];
}

// nil when the alert is not a view or the picture is missing (a build without the archive): "Starting..." shows.
static CALayer *addSplash(id alert)
{
	// The app's order (app/Assets.h): the user's, an installed asset package's, the build's, the default.
	UIImage *logo = nil;
	for(NSString *dir in [NSArray arrayWithObjects:@"/var/mobile/Library/FrontTube/assets", @"/Library/Application Support/FrontTube/Assets",
		kAppPath @"/Assets", kAppPath, nil])
		if((logo = [UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:@"splash.png"]])) break;
	if(!logo || ![alert isKindOfClass:[UIView class]]) { logline(logo ? @"splash: the alert is not a view" : @"splash: no picture"); return nil; }
	CALayer *splash = [CALayer layer];   // autoreleased: the alert's layer keeps it
	splash.backgroundColor = [UIColor colorWithRed:40 / 255.0 green:40 / 255.0 blue:40 / 255.0 alpha:1].CGColor;
	splash.zPosition = 1000;             // over the alert's own controls
	CALayer *picture = [CALayer layer];
	picture.contents = (id)logo.CGImage;
	[splash addSublayer:picture];
	[[(UIView *)alert layer] addSublayer:splash];
	fitSplash(splash, alert);
	logline(@"splash shown");
	return splash;
}

// The "Starting" screen, and the app's start (see the top): kept until the app has come and gone, then taken off the
// stack so the home screen shows. Menu takes it away earlier, as any screen.
static id openTile(void)
{
	logline(@"tile selected");
	Class A = objc_getClass("BRAlertController");
	// Autoreleased: the controller stack keeps it while it is shown, and the timer's block (which retains what it
	// captures when dispatch copies it, MRC included) until the block is released after the timer is cancelled. No
	// retain or release of our own: an extra release here crashed lowtide in the block's destroy helper (2026-12-20).
	id alert = ((id (*)(id, SEL, int, id, id, id))objc_msgSend)(A, sel_registerName("alertOfType:titled:primaryText:secondaryText:"),
		0, @"FrontTube", @"Starting...", @"");
	BOOL wasOpen = appProcess() != 0;
	if(!alert) { openApp(); return nil; }
	CALayer *splash = addSplash(alert);   // the alert's; the blocks below keep it while they live
	if(splash) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ fitSplash(splash, alert); });

	static int token = NOTIFY_TOKEN_INVALID;
	BOOL canTell = token != NOTIFY_TOKEN_INVALID || notify_register_check(kStarted, &token) == NOTIFY_STATUS_OK;
	int posted = 0;
	if(canTell) notify_check(token, &posted);   // forget earlier ones

	__block int ticks = 0, retries = 0, calm = 0;
	__block int asked = -1;                              // when the app was asked for; -1: still to be
	__block int from = registerApp() ? 3 : 0;            // not opened before
	__block BOOL wait = !wasOpen && CACurrentMediaTime() - gHomeStarted < kFreshSeconds;   // for time to spare
	__block BOOL seen = wasOpen, up = wasOpen || !canTell;
	__block pid_t ended = 0;
	timeToSpare();   // counts from here
	if(!wait && !from) { openApp(); asked = 0; }

	dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
	dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), 500 * NSEC_PER_MSEC, 100 * NSEC_PER_MSEC);
	dispatch_source_set_event_handler(t, ^{
		ticks++;
		id stack = [alert respondsToSelector:sel_registerName("stack")] ? msg(alert, "stack") : nil;
		pid_t running = appProcess();
		BOOL done = NO, giveUp = NO;
		int now = 0;
		if(splash) fitSplash(splash, alert);
		if(ticks > 2 && !stack) done = YES;   // taken off by Menu; an app not asked for yet is not opened then
		else if(asked < 0)
		{
			calm = timeToSpare() ? calm + 1 : 0;
			if(ticks >= from && (!wait || calm >= kCalmTicks || ticks - from >= kMostWait))
			{
				if(wait) logline([NSString stringWithFormat:@"waited %.1f s for the processor", ticks / 2.0]);
				openApp();
				asked = ticks;
			}
		}
		else
		{
			if(!up && notify_check(token, &now) == NOTIFY_STATUS_OK && now) up = YES;
			if(running)
			{
				seen = YES;
				if(!up && ticks - asked >= kStartTicks && ended != running)
				{
					logline(@"not on the screen: ending it");
					ended = running;
					kill(running, SIGKILL);
				}
			}
			else if(seen && !up && retries < kRetries)
			{
				logline(@"ended at start: opening it again");
				retries++;
				seen = NO;
				asked = -1;
				calm = 0;
				wait = YES;
				from = ticks + kRetryPause;
			}
			else if(seen)
			{
				logline(@"app ended: back to the home screen");
				if(up) { if(stack && msg(stack, "peekController") == alert) msg(stack, "popController"); done = YES; }
				else giveUp = YES;
			}
			else if(ticks - asked == 40) giveUp = YES;
		}
		if(giveUp)
		{
			logline(@"the app did not start");
			[splash removeFromSuperlayer];   // the alert's message shows, until Menu
			if([alert respondsToSelector:sel_registerName("setPrimaryText:")])
				((void (*)(id, SEL, id))objc_msgSend)(alert, sel_registerName("setPrimaryText:"), @"FrontTube could not be started.");
			done = YES;
		}
		if(done) { dispatch_source_cancel(t); dispatch_release(t); }   // the create's reference; the block holds its own
	});
	dispatch_resume(t);
	return alert;
}

// ---------------------------------------------------------------- the appliance

static id (*orig_loadCategories)(id, SEL);
static id my_loadCategories(id self, SEL _cmd)
{
	if(!isOurs(self)) return orig_loadCategories(self, _cmd);
	id one = ((id (*)(id, SEL, id, id, float))objc_msgSend)(objc_getClass("BRApplianceCategory"),
		sel_registerName("categoryWithName:identifier:preferredOrder:"), @"FrontTube", @"fronttube-main", 1.0f);
	return one ? [NSArray arrayWithObject:one] : [NSArray array];
}

static id (*orig_applianceController)(id, SEL);
static id my_applianceController(id self, SEL _cmd)
{
	if(!isOurs(self)) return orig_applianceController(self, _cmd);
	return openTile();
}

static id (*orig_controllerForIdentifier)(id, SEL, id, id);
static id my_controllerForIdentifier(id self, SEL _cmd, id ident, id args)
{
	if(!isOurs(self)) return orig_controllerForIdentifier(self, _cmd, ident, args);
	return openTile();
}

// ---------------------------------------------------------------- letting this one app start

static uintptr_t (*orig_safeOnline)(id, SEL, id);
static uintptr_t my_safeOnline(id self, SEL _cmd, id app)
{
	uintptr_t r = orig_safeOnline(self, _cmd, app);
	NSString *bid = [app respondsToSelector:@selector(bundleIdentifier)] ? [app performSelector:@selector(bundleIdentifier)] : nil;
	if(!r && [bid isEqualToString:kBundleID]) { logline(@"allowed to start (_applicationSafeForUseOnline: NO -> YES)"); return 1; }
	return r;
}

static void hook(int tries)
{
	Class c = objc_getClass("COMPUTERSAppliance");
	if(!c)
	{
		if(tries > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ hook(tries - 1); });
		else logline(@"no COMPUTERSAppliance: the tile cannot open");
		return;
	}
	MSHookMessageEx(c, sel_registerName("loadCategories"), (IMP)my_loadCategories, (IMP *)&orig_loadCategories);
	MSHookMessageEx(c, sel_registerName("applianceController"), (IMP)my_applianceController, (IMP *)&orig_applianceController);
	MSHookMessageEx(c, sel_registerName("controllerForIdentifier:args:"), (IMP)my_controllerForIdentifier, (IMP *)&orig_controllerForIdentifier);
	logline(@"hooked COMPUTERSAppliance");
}

__attribute__((constructor))
static void init(void)
{
	gHomeStarted = CACurrentMediaTime();
	Class pm = objc_getClass("ATVProcessManager");
	if(pm) MSHookMessageEx(pm, sel_registerName("_applicationSafeForUseOnline:"), (IMP)my_safeOnline, (IMP *)&orig_safeOnline);
	else logline(@"no ATVProcessManager");
	hook(60);
}
