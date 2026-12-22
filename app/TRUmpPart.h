#import <Foundation/Foundation.h>
@interface TRUmpPart : NSObject
@property (nonatomic, assign) uint64_t type;
@property (nonatomic, strong) NSData *data;
-(instancetype)initWithType:(uint64_t)type data:(NSData*)data;
@end
