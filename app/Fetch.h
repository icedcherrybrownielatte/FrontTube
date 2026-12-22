// Fetch: a GET with a size limit that is kept while the data comes in. done, on the main thread, gets the body and its
// ETag, or nil for a failure, anything but HTTP 200 (304 when `etag` still names the current one) or too much data.
#import <Foundation/Foundation.h>
void Fetch(NSString *url, NSUInteger max, NSString *etag, void (^done)(NSData *data, NSString *etag));
