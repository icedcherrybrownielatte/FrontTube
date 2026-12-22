#import "YTAuth.h"
#import "Log.h"
#import "Config.h"
#import <UIKit/UIKit.h>

#define kNSigURL ConfigString(@"nsig_url")
static NSString *const kNSigCache = @"/var/mobile/Library/FrontTube/nsig.txt";

@interface YTAuth () <UIWebViewDelegate>
@property (nonatomic, strong) UIWebView *webView;
@property (nonatomic, strong) NSString *nsigJS;
@property (nonatomic, assign) BOOL webViewLoaded;
@end

@implementation YTAuth

+ (instancetype)shared
{
	static YTAuth *s;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ s = [[YTAuth alloc] init]; });
	return s;
}

- (BOOL)ready { return self.webViewLoaded && self.nsigJS != nil; }

- (void)prepare
{
	// Load a cached nsig function first (it rarely changes); refresh from the server in the background.
	if(!self.nsigJS)
	{
		NSString *cached = [NSString stringWithContentsOfFile:kNSigCache encoding:NSUTF8StringEncoding error:nil];
		if([cached hasPrefix:@"// tubereplacer"]) self.nsigJS = cached;
	}
	[self fetchNSig];

	dispatch_async(dispatch_get_main_queue(), ^{
		if(self.webView) return;
		// Off-screen and tiny: the webview only runs JS, it is never shown.
		UIWebView *wv = [[UIWebView alloc] initWithFrame:CGRectMake(-500, -500, 50, 50)];
		wv.delegate = self;
		UIWindow *w = [UIApplication sharedApplication].keyWindow;
		[w addSubview:wv];
		[w sendSubviewToBack:wv];
		self.webView = wv;
		// TubeReplacer's solver page (BotGuard.m): its process() runs the nsig function, with the polyfills it needs.
		NSString *html = [NSString stringWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"botguard" ofType:@"html"]
			encoding:NSUTF8StringEncoding error:nil];
		[wv loadHTMLString:html ?: @"<html><body></body></html>" baseURL:[NSURL URLWithString:@"https://www.youtube.com"]];
	});
}

- (void)webViewDidFinishLoad:(UIWebView *)webView { self.webViewLoaded = YES; }

// The page reports to BotGuard.m through status:// and other made-up schemes: nothing to load here.
- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request navigationType:(UIWebViewNavigationType)type
{
	NSString *scheme = request.URL.scheme;
	return [scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"about"];
}

- (void)fetchNSig
{
	NSURLRequest *req = [NSURLRequest requestWithURL:[NSURL URLWithString:kNSigURL]];
	[NSURLConnection sendAsynchronousRequest:req queue:[NSOperationQueue mainQueue]
		completionHandler:^(NSURLResponse *resp, NSData *data, NSError *error) {
			NSString *js = data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
			if([js hasPrefix:@"// tubereplacer"])
			{
				self.nsigJS = js;
				[js writeToFile:kNSigCache atomically:YES encoding:NSUTF8StringEncoding error:nil];
				LogLine(@"nsig: fetched (%lu bytes)", (unsigned long)js.length);
			}
			else LogLine(@"nsig: fetch failed, using %@", self.nsigJS ? @"cache" : @"nothing");
		}];
}

// Parse "a=b&c=d" style query into a mutable dict (values percent-decoded).
static NSMutableDictionary *parseQuery(NSString *q)
{
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	for(NSString *pair in [q componentsSeparatedByString:@"&"])
	{
		NSRange eq = [pair rangeOfString:@"="];
		if(eq.location == NSNotFound) continue;
		NSString *k = [pair substringToIndex:eq.location];
		NSString *v = [[pair substringFromIndex:eq.location + 1] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
		if(k && v) d[k] = v;
	}
	return d;
}

- (NSString *)decipherURL:(NSString *)url
{
	if(!self.ready || [url rangeOfString:@"?"].location == NSNotFound) return url;

	NSArray *parts = [url componentsSeparatedByString:@"?"];
	NSMutableDictionary *q = parseQuery(parts[1]);
	NSString *n = q[@"n"];
	if(!n.length) return url;   // nothing to decipher

	NSString *js = [NSString stringWithFormat:@"%@\nprocess(\"%@\",\"\",\"\")", self.nsigJS, n];
	__block NSString *out = nil;
	if([NSThread isMainThread]) out = [self.webView stringByEvaluatingJavaScriptFromString:js];
	else dispatch_sync(dispatch_get_main_queue(), ^{ out = [self.webView stringByEvaluatingJavaScriptFromString:js]; });

	NSDictionary *solved = out.length ? [NSJSONSerialization JSONObjectWithData:[out dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
	NSString *newN = solved[@"n"];
	if(![newN isKindOfClass:[NSString class]] || !newN.length)
	{
		LogLine(@"nsig: decipher failed for n=%@ -> %@", n, out);
		return url;   // best effort
	}
	q[@"n"] = newN;

	// Rebuild the query, re-escaping values.
	NSMutableString *rebuilt = [NSMutableString stringWithFormat:@"%@?", parts[0]];
	BOOL first = YES;
	for(NSString *k in q)
	{
		NSString *esc = (__bridge_transfer NSString *)CFURLCreateStringByAddingPercentEscapes(
			NULL, (__bridge CFStringRef)q[k], NULL, CFSTR("!*'();:@&=+$,/?%#[]\" "), kCFStringEncodingUTF8);
		[rebuilt appendFormat:@"%@%@=%@", first ? @"" : @"&", k, esc];
		first = NO;
	}
	return rebuilt;
}

// Direct port of TubeReplacer's cold-start token (itself a port of BgUtils WebPoMinter), client state 1.
+ (NSString *)coldStartTokenForVideo:(NSString *)videoID
{
	NSData *content = [videoID dataUsingEncoding:NSUTF8StringEncoding];
	uint64_t ts = (uint64_t)[[NSDate date] timeIntervalSince1970];
	uint8_t header[8] = { (uint8_t)arc4random_uniform(256), (uint8_t)arc4random_uniform(256), 0, 1,
		(uint8_t)((ts >> 24) & 0xFF), (uint8_t)((ts >> 16) & 0xFF), (uint8_t)((ts >> 8) & 0xFF), (uint8_t)(ts & 0xFF) };

	int len = 2 + (int)sizeof(header) + (int)content.length;
	uint8_t *packet = calloc(len, 1);
	packet[0] = 34;
	packet[1] = (uint8_t)(sizeof(header) + content.length);
	memcpy(packet + 2, header, sizeof(header));
	memcpy(packet + 2 + sizeof(header), content.bytes, content.length);
	int keyLength = 2;
	for(int i = keyLength + 2; i < len; i++) packet[i] ^= packet[2 + (i % keyLength)];

	NSData *d = [NSData dataWithBytes:packet length:len];
	free(packet);
	return [d base64EncodedStringWithOptions:0];
}

@end
