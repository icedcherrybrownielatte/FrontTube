#import "Fetch.h"
#import "Log.h"

@interface FetchJob : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, copy) void (^done)(NSData *data, NSString *etag);
@property (nonatomic, strong) NSMutableData *data;
@property (nonatomic, copy) NSString *etag;
@property (nonatomic) NSUInteger max;
@end

@implementation FetchJob
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
	completionHandler:(void (^)(NSURLSessionResponseDisposition))answer
{
	NSHTTPURLResponse *r = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
	if(r.statusCode != 200 || r.expectedContentLength > (long long)self.max)
	{
		if(r.statusCode != 304) LogLine(@"fetch %@: HTTP %ld, %lld bytes: not taken", response.URL, (long)r.statusCode, r.expectedContentLength);
		answer(NSURLSessionResponseCancel);
		return;
	}
	self.etag = r.allHeaderFields[@"ETag"] ?: r.allHeaderFields[@"Etag"];
	self.data = [NSMutableData data];
	answer(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data
{
	if(self.data.length + data.length > self.max) { self.data = nil; [task cancel]; return; }
	[self.data appendData:data];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error
{
	if(error && error.code != NSURLErrorCancelled) LogLine(@"fetch %@: %@", task.originalRequest.URL, error.localizedDescription);
	self.done(error ? nil : self.data, self.etag);
	[session finishTasksAndInvalidate];   // the session keeps its delegate until then
}
@end

void Fetch(NSString *url, NSUInteger max, NSString *etag, void (^done)(NSData *data, NSString *etag))
{
	NSURL *u = [NSURL URLWithString:url];
	if(![@[@"http", @"https"] containsObject:u.scheme.lowercaseString ?: @""]) { LogLine(@"fetch: not a web address: %@", url); done(nil, nil); return; }
	NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
	c.timeoutIntervalForRequest = 20;
	c.timeoutIntervalForResource = 300;
	FetchJob *job = [FetchJob new];
	job.done = done;
	job.max = max;
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u];
	if(etag) [r setValue:etag forHTTPHeaderField:@"If-None-Match"];
	[[[NSURLSession sessionWithConfiguration:c delegate:job delegateQueue:[NSOperationQueue mainQueue]] dataTaskWithRequest:r] resume];
}
