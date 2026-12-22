// LogExport: Settings, "Export logs". Shows a QR code and an address under which the TV itself hands out a cleaned copy
// of the logs (LogClean) to a phone or computer on the same network, until the page is closed. Nothing is uploaded.
#import <UIKit/UIKit.h>
#import "Remote.h"

@interface LogExport : UIView
@property (nonatomic, copy) void (^onClose)(void);
- (void)press:(RemoteButton)button;
@end
