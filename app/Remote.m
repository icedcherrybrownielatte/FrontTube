#import "Remote.h"
#import "Log.h"
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <errno.h>

static RemoteHandler gHandler;

// Arrow buttons behave as on tvOS 10 with the IR remote (recordings in ref/tvos10/rapid and ref/tvos10/anim):
// - IR codes of the same arrow up to about 0.151 s apart are one held press on tvOS: traced in HeadBoard
//   (ref/tvos10/trace/rapid015, rapid017; tools/tvprobe/rapid_both.py at 0.12-0.2 s), codes 0.120-0.150 s apart came
//   as one press held to 0.15 s after the last, codes 0.152 s or more apart as separate presses, each moving at once. iOS 8 here reports every code as its own press and release
//   (0.14 s later), with press times as sent (0.120 / 0.150 / 0.171 / 0.200 s apart), so the merging is here, from
//   press to press; the repeat schedule runs on across the merged codes.
// - Held, it moves once on the press, then after 0.5 s, 0.2 s, 0.167 s, and every 0.107 s after that
//   (the Settings list, 9 steps; the home row in trace/holdrel: 0.5, 0.2, 0.152). iOS reports a held IR button as
//   one press and one release, so the repeat is here.
// - Let go after the first repeat and before the second, it moves once more at the release (trace/holdrel: repeat at
//   0.505 s, release 0.520, move 0.525; rapid015: repeat 0.506, release 0.598, move 0.601). Let go later, it does not
//   (holdrel: last repeat 0.859, release 0.954, no move).
static const CFTimeInterval kRepeatWindow = 0.151;
static const CFTimeInterval kRepeatDelays[] = {0.5, 0.2, 0.167};
static const CFTimeInterval kRepeatEvery = 0.107;
// Other buttons: the release passed on no sooner than this after the press. tvOS 10 opens Settings, closes it or
// starts the screen saver 0.24 s after an IR press registers (ref/tvos10/anim); iOS 8 here reports the release
// after 0.14 s.
static const CFTimeInterval kReleaseAfter = 0.24;
static CFTimeInterval gPressTime[16];

static RemoteButton gLastArrow;
static CFTimeInterval gLastArrowTime;
static NSTimer *gRepeatTimer;
static CFTimeInterval gNextRepeat;   // when the next repeat is due (CACurrentMediaTime clock)
static int gRepeats = -1;   // repeats done for the press held now; -1: no press held
static BOOL gReleased;      // its last code was released (it may still go on, see kRepeatWindow)

@interface RemoteRepeater : NSObject
@end

static void stopRepeat(void)
{
	[gRepeatTimer invalidate];
	gRepeatTimer = nil;
}

static void scheduleRepeat(void)
{
	// Due times come from the press time, so a busy main thread delays a step but does not slow the rate.
	CFTimeInterval wait = MAX(0, gNextRepeat - CACurrentMediaTime());
	gRepeatTimer = [NSTimer timerWithTimeInterval:wait target:[RemoteRepeater class] selector:@selector(fire:)
		userInfo:nil repeats:NO];
	[[NSRunLoop mainRunLoop] addTimer:gRepeatTimer forMode:NSRunLoopCommonModes];
}

@implementation RemoteRepeater
+ (void)fire:(NSTimer *)timer
{
	gRepeatTimer = nil;
	gRepeats++;
	gNextRepeat += gRepeats < (int)(sizeof(kRepeatDelays) / sizeof(kRepeatDelays[0])) ? kRepeatDelays[gRepeats] : kRepeatEvery;
	scheduleRepeat();
	if(gHandler) gHandler(gLastArrow, NO);
}
@end

void RemoteSetHandler(RemoteHandler handler)
{
	stopRepeat();   // a held arrow does not carry over to another screen
	gRepeats = -1;
	gHandler = [handler copy];
}

// The Apple remote's Play/Pause comes as Play, then, at the very time of Play's release, a Select tap (pressed and
// released at once). That Select is not a press of its own: it is dropped.
static CFTimeInterval gPlayUpTime = -1;
static BOOL gSwallowSelect;

static BOOL isArrow(int type)
{
	return type == RemoteUp || type == RemoteDown || type == RemoteLeft || type == RemoteRight;
}

static void handleButton(int type, int phase, CFTimeInterval now);

// One button message on kRemoteSocket.
struct RemoteMessage { int type, phase; double time; };
static BOOL gForward;
static int gForwardSocket = -1;

void RemoteSetForwarding(BOOL on) { gForward = on; }

static void forward(int type, int phase, CFTimeInterval time)
{
	if(gForwardSocket < 0) gForwardSocket = socket(AF_UNIX, SOCK_DGRAM, 0);
	struct sockaddr_un to = {.sun_family = AF_UNIX};
	strlcpy(to.sun_path, kRemoteSocket, sizeof(to.sun_path));
	struct RemoteMessage m = {type, phase, time};
	if(sendto(gForwardSocket, &m, sizeof(m), 0, (struct sockaddr *)&to, sizeof(to)) < 0) LogLine(@"forward: %s", strerror(errno));
}

void RemoteListen(void)
{
	static dispatch_source_t source;
	if(source) return;
	int fd = socket(AF_UNIX, SOCK_DGRAM, 0);
	struct sockaddr_un at = {.sun_family = AF_UNIX};
	strlcpy(at.sun_path, kRemoteSocket, sizeof(at.sun_path));
	unlink(kRemoteSocket);   // left by an earlier run
	if(fd < 0 || bind(fd, (struct sockaddr *)&at, sizeof(at)) != 0) { LogLine(@"remote socket: %s", strerror(errno)); return; }
	source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, fd, 0, dispatch_get_main_queue());
	dispatch_source_set_event_handler(source, ^{
		struct RemoteMessage m;
		while(recv(fd, &m, sizeof(m), MSG_DONTWAIT) == sizeof(m))
		{
			LogLine(@"button type %d phase %d at %.3f (from ATVHome)", m.type, m.phase, m.time);
			handleButton(m.type, m.phase, m.time);
		}
	});
	dispatch_resume(source);
}

void RemoteHandleEvent(UIEvent *event)
{
	if(![NSStringFromClass([event class]) isEqualToString:@"UIPhysicalButtonsEvent"]) return;
	SEL trig = sel_registerName("_triggeringPhysicalButton");
	if(![event respondsToSelector:trig]) return;
	id button = ((id (*)(id, SEL))objc_msgSend)(event, trig);
	if(!button) return;
	int type = ((int (*)(id, SEL))objc_msgSend)(button, sel_registerName("type"));
	int phase = ((int (*)(id, SEL))objc_msgSend)(button, sel_registerName("phase"));
	LogLine(@"button type %d phase %d at %.3f", type, phase, event.timestamp);
	CFTimeInterval now = event.timestamp ?: CACurrentMediaTime();
	if(gForward) forward(type, phase, now);
	handleButton(type, phase, now);
}

// A button's press (phase 0) or release (3 ended, 4 cancelled) at time now (the event clock, CACurrentMediaTime's).
static void handleButton(int type, int phase, CFTimeInterval now)
{
	if(type == RemoteSelect)
	{
		if(phase == 0 && fabs(now - gPlayUpTime) < 0.02) { gSwallowSelect = YES; return; }
		if(gSwallowSelect && (phase == 3 || phase == 4)) { gSwallowSelect = NO; return; }
	}
	if(type == RemotePlay && (phase == 3 || phase == 4)) gPlayUpTime = now;
	if(phase == 3 || phase == 4)   // ended or cancelled
	{
		if(isArrow(type))
		{
			if(type != (int)gLastArrow) return;
			// Released, unless the next code of a held press follows (kRepeatWindow from the last press): known then.
			stopRepeat();
			gReleased = YES;
			CFTimeInterval press = gLastArrowTime;
			CFTimeInterval wait = MAX(0, press + kRepeatWindow - now);
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
				if(!gReleased || gLastArrowTime != press) return;   // pressed again: still held
				if(gRepeats == 1 && gHandler) gHandler(gLastArrow, NO);   // let go between the first and second repeat
				gRepeats = -1;   // done with this press
			});
			return;
		}
		CFTimeInterval wait = type >= 0 && type < 16 ? gPressTime[type] + kReleaseAfter - now : 0;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0, wait) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			if(gHandler) gHandler((RemoteButton)type, YES);
		});
		return;
	}
	if(phase != 0) return;   // 0 = began
	if(!isArrow(type))
	{
		stopRepeat();
		gRepeats = -1;
		if(type >= 0 && type < 16) gPressTime[type] = now;
		if(gHandler) gHandler((RemoteButton)type, NO);
		return;
	}
	// now is the press time from the event: when the main thread is busy, presses are handled late and bunched.
	BOOL held = type == (int)gLastArrow && gRepeats >= 0 && now - gLastArrowTime < kRepeatWindow;
	gLastArrow = (RemoteButton)type;
	gLastArrowTime = now;
	gReleased = NO;
	stopRepeat();
	if(held)   // the next code of a held press: the repeats go on from its first press (a step due meanwhile comes now)
	{
		scheduleRepeat();
		return;
	}
	gRepeats = 0;
	gNextRepeat = now + kRepeatDelays[0];
	scheduleRepeat();
	if(gHandler) gHandler((RemoteButton)type, NO);
}
