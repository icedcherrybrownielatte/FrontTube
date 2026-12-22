// ConfirmDialog: a question over the page with two buttons, Cancel (focused first) and the action. Menu cancels.
#import <UIKit/UIKit.h>
#import "Remote.h"

@interface ConfirmDialog : UIView
@property (nonatomic, copy) void (^onClose)(BOOL confirmed);
- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title detail:(NSString *)detail action:(NSString *)action;
- (void)press:(RemoteButton)button;
@end
