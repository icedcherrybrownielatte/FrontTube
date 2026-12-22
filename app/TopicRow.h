// TopicRow: the signed-in home's category row under the search bar (the October 2017 client's div#topics-list of
// topic tiles, topics_header.html). The selected topic is red with a pointer under it; the focus is on the selected
// one while the row has it (choosing a topic is moving onto it). See TopicRow.m for the measures.
#import <UIKit/UIKit.h>

@interface TopicRow : UIView
- (instancetype)initWithTitles:(NSArray *)titles;   // placed at the top of the page, 1920 wide
@property (nonatomic) NSInteger selected;
@property (nonatomic) BOOL hasFocus;
- (BOOL)moveBy:(NSInteger)step;                      // NO at either end
@end
