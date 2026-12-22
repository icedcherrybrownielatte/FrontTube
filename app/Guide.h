// Guide: the menu on the left (the client's div#guide). Closed, its right 120 px show as a dark rail with the Home,
// Settings and "more" icons; open, it slides in over the page, 672 wide and red, a list of rows with the current one
// white.
#import <UIKit/UIKit.h>

@interface Guide : UIView
// items: (title, icon glyph or "") pairs. Signed in, the rail has the subscriptions icon and the open guide an
// account header above the rows (focused with Up from the first row).
- (instancetype)initWithItems:(NSArray *)items signedIn:(BOOL)signedIn;
@property (nonatomic, readonly) BOOL signedIn;
@property (nonatomic) BOOL headerFocused;
- (void)setAccountName:(NSString *)name;
- (void)setAccountPhoto:(UIImage *)photo;
@property (nonatomic, readonly) BOOL open;
@property (nonatomic, readonly) NSInteger selected;
- (void)setOpen:(BOOL)open;
- (void)select:(NSInteger)row;
- (BOOL)moveBy:(NSInteger)step;   // NO at either end
@end
