// Update: looks for a newer FrontTube on the repo (update.signed), fetches it and leaves it for the root helper
// (helper/main.m), which checks everything again and installs it once the app is closed.
#import <Foundation/Foundation.h>
void UpdateCheck(void);
BOOL UpdateEnabled(void);          // Settings, "Automatic updates"; on by default
void UpdateSetEnabled(BOOL on);
