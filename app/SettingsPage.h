// SettingsPage: the Settings page (the client's div#settings), one row of large action tiles. Autoplay is kept (the
// player reads it) and "Clear search history" empties the recent searches; the other tiles are for looks only (the
// toggles flip their state on Select). Remote presses come from the browse screen;
// NO from press: means the press leaves the page (Left on the first tile, Menu).
#import <UIKit/UIKit.h>
#import "Remote.h"

@interface SettingsPage : UIView
- (BOOL)press:(RemoteButton)button;
@property (nonatomic, copy) void (^onExportLogs)(void);
@property (nonatomic) BOOL active;   // draws the focused tile (off while the guide is open)
- (void)reset;                      // focus on the first tile, the row at its start
@end
