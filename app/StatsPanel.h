// StatsPanel: "Stats for nerds", the October 2017 player's video info panel (tv-player-en_US-vflH3FMIz, class
// html5-video-info-panel), filled from AVPlayer: its access log (bitrate, bytes, dropped frames, server) and the
// HLS master the stream was played from (codecs, resolution).
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

@interface StatsPanel : UIView
- (instancetype)initWithVideoID:(NSString *)videoID;
@property (nonatomic, weak) AVPlayer *player;
@property (nonatomic, copy) NSString *master;   // the HLS master AVPlayer was given, if known
// Shown: refreshed every 0.5 s, as the original. Hidden: stopped.
- (void)setShown:(BOOL)shown;
@property (nonatomic, readonly) BOOL shown;
@end
