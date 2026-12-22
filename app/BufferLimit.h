// How far ahead the player loads. iOS 8 has no public setting, and on a low bitrate its player keeps 800 s and more, in
// mediaserverd: 70 MB more memory, enough for the system to end the app (seen 2026-12-21).
#import <AVFoundation/AVFoundation.h>

// Sets the limit on the item. NO if it cannot be set yet (or at all); ask again later. Harmless on other systems.
BOOL LimitBuffer(AVPlayerItem *item, double seconds);
