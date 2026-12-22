// Toaster: the 2018 client's notices (div.toaster with toasts/*.html) at the top of the screen, over everything, one
// at a time, each gone after its time. The ones the February 2018 client showed on the Apple TV and that apply here:
//   signed out at start (once per TV): "You're signed out" + "All users of this TV influence ..." (sharedDeviceToast,
//   a default toast, 15 s);
//   signed in (after signing in, and at each start with an account): "Welcome!" + "You're signed in to YouTube as
//   <name>" with the account's picture (signInToast, 5 s);
//   signed out (after signing out): "You're signed out" + "Sign in for a personalized experience" with the account
//   glyph (signOutToast, 5 s).
#import <UIKit/UIKit.h>

@interface Toaster : UIView
// The default toast without its icon: a white card at the top right (measured).
- (void)showMessage:(NSString *)message detail:(NSString *)detail seconds:(NSTimeInterval)seconds;
// The sign in / sign out toast (auth-action): the picture (nil: the account glyph) left of the two lines.
- (void)showAccountMessage:(NSString *)message detail:(NSString *)detail photo:(UIImage *)photo seconds:(NSTimeInterval)seconds;
@end
