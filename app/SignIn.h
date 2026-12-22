// SignIn: the 2018 client's "Use a web browser to sign in" dialog (div#dialog-stage.sign-in), showing the code to
// enter at youtube.com/activate until the account is signed in, the code runs out, or Cancel.
#import <UIKit/UIKit.h>
#import "Remote.h"

@interface SignIn : UIView
@property (nonatomic, copy) void (^onClose)(BOOL signedIn);
- (void)press:(RemoteButton)button released:(BOOL)released;
@end
