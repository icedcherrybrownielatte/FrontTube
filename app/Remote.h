// Remote: the Apple TV remote's buttons, as UIKit delivers them to the app in front (UIPhysicalButtonsEvent).
#import <UIKit/UIKit.h>

typedef NS_ENUM(int, RemoteButton) {
	RemoteSelect = 1,
	RemoteMenu = 3,
	RemotePlay = 4,
	RemoteUp = 5,
	RemoteDown = 6,
	RemoteLeft = 7,
	RemoteRight = 8,
};

// Receives the remote's buttons. Set by whatever screen is in front.
// Arrows: called with released NO on the press and on each repeat while held (see Remote.m); never with YES.
// Other buttons: called with NO on the press and YES on the release. tvOS 10 acts on these at the release, which it
// sees about 0.24 s after an IR press; the release is passed on no sooner than that, so actions start as on tvOS.
typedef void (^RemoteHandler)(RemoteButton button, BOOL released);
void RemoteSetHandler(RemoteHandler handler);

// Called from -[HomeApplication sendEvent:].
void RemoteHandleEvent(UIEvent *event);

// Passing the buttons on to an app. The system app (ATVHome) gets the remote's buttons, the app it shows does not:
// for a native app that reads the remote itself (Info.plist ATVHandlesMenu) ATVHome sends every button, as it comes,
// to that app over a datagram socket, and the app handles it as its own (RemoteListen).
#define kRemoteSocket "/var/mobile/Library/ATVHome/remote.sock"
void RemoteSetForwarding(BOOL on);   // ATVHome: send the buttons to kRemoteSocket too
void RemoteListen(void);             // a native app: take the buttons from kRemoteSocket
