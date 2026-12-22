#import "LogExport.h"
#import "LogClean.h"
#import "Style.h"
#import "Account.h"
#import "Update.h"
#import "Config.h"
#import "Log.h"
#import <CoreImage/CoreImage.h>
#import <mach/mach.h>
#import <sys/socket.h>
#import <sys/sysctl.h>
#import <sys/time.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <unistd.h>

static const NSUInteger kMostLog = 400 << 10, kMostCrash = 12 << 10;

// ---------------------------------------------------------------- the report

static NSString *textOf(NSData *d)
{
	return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding] ?: @"";
}

static NSString *cleaned(NSString *text)
{
	char *c = LogClean(text.UTF8String ?: "");
	NSString *s = c ? [NSString stringWithUTF8String:c] : nil;
	free(c);
	return s ?: @"(could not be prepared)\n";
}

static NSString *systemValue(const char *name)
{
	char v[64] = "";
	size_t n = sizeof(v) - 1;
	return sysctlbyname(name, v, &n, NULL, 0) == 0 ? @(v) : @"?";
}

static NSString *report(NSString *screen, BOOL signedIn)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSDictionary *os = [NSDictionary dictionaryWithContentsOfFile:@"/System/Library/CoreServices/SystemVersion.plist"];
	NSMutableString *r = [NSMutableString string];
	NSDateFormatter *f = [NSDateFormatter new];
	f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
	f.dateFormat = @"yyyy-MM-dd HH:mm:ss Z";
	[r appendFormat:@"FrontTube %@ log\n", [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"]];
	[r appendFormat:@"Apple TV: %@, iOS core %@ (%@)\n", systemValue("hw.machine"), os[@"ProductVersion"], os[@"ProductBuildVersion"]];
	[r appendFormat:@"Time: %@ = %.0f in the log\n", [f stringFromDate:[NSDate date]], CFAbsoluteTimeGetCurrent()];
	[r appendFormat:@"Screen: %@\n", screen];
	vm_statistics_data_t vm;
	mach_msg_type_number_t n = HOST_VM_INFO_COUNT;
	if(host_statistics(mach_host_self(), HOST_VM_INFO, (host_info_t)&vm, &n) == KERN_SUCCESS)
		[r appendFormat:@"Memory: %lu MB free, %lu MB inactive\n", (unsigned long)((uint64_t)vm.free_count * vm_page_size >> 20), (unsigned long)((uint64_t)vm.inactive_count * vm_page_size >> 20)];
	[r appendFormat:@"Storage: %llu MB free\n", [[fm attributesOfFileSystemForPath:@"/var/mobile" error:nil][NSFileSystemFreeSize] unsignedLongLongValue] >> 20];
	[r appendFormat:@"Language: %@; signed in: %@; automatic updates: %@; repo: %@\n", [NSLocale preferredLanguages].firstObject, signedIn ? @"yes" : @"no",
		UpdateEnabled() ? @"on" : @"off", RepoFile(@"") ? @"set" : @"none"];
	NSMutableArray *tweaks = [NSMutableArray array];
	for(NSString *t in [[fm contentsOfDirectoryAtPath:@"/Library/MobileSubstrate/DynamicLibraries" error:nil] sortedArrayUsingSelector:@selector(compare:)])
		if([t.pathExtension isEqualToString:@"dylib"]) [tweaks addObject:t.stringByDeletingPathExtension];
	[r appendFormat:@"Tweaks on this Apple TV: %@\n", [tweaks componentsJoinedByString:@", "]];

	NSMutableData *log = [NSMutableData data];
	for(NSString *name in @[@"log.old.txt", @"log.txt"]) [log appendData:[NSData dataWithContentsOfFile:[LOG_DIR stringByAppendingPathComponent:name]] ?: [NSData data]];
	NSString *cut = @"";
	if(log.length > kMostLog)
	{
		NSRange end = NSMakeRange(log.length - kMostLog, kMostLog), line = [log rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:end];
		NSUInteger from = line.location == NSNotFound ? end.location : NSMaxRange(line);
		log = [[log subdataWithRange:NSMakeRange(from, log.length - from)] mutableCopy];
		cut = @"(older lines left out)\n";
	}
	[r appendFormat:@"\n==== app ====\n%@%@", cut, cleaned(textOf(log))];
	[r appendFormat:@"\n==== tile ====\n%@", cleaned(textOf([NSData dataWithContentsOfFile:[LOG_DIR stringByAppendingPathComponent:@"tile.txt"]]))];

	// The two newest reports the system wrote about this app.
	NSMutableArray *found = [NSMutableArray array];
	for(NSString *dir in @[@"/Library/Logs/CrashReporter", @"/var/mobile/Library/Logs/CrashReporter"])
		for(NSString *name in [fm contentsOfDirectoryAtPath:dir error:nil])
		{
			if([name rangeOfString:@"FrontTube"].location == NSNotFound || [name hasPrefix:@"LatestCrash"]) continue;
			NSString *path = [dir stringByAppendingPathComponent:name];
			[found addObject:@[[fm attributesOfItemAtPath:path error:nil].fileModificationDate ?: [NSDate distantPast], path]];
		}
	[found sortUsingComparator:^(NSArray *a, NSArray *b) { return [b[0] compare:a[0]]; }];
	for(NSArray *c in [found subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)2, found.count))])
	{
		NSData *d = [NSData dataWithContentsOfFile:c[1]];
		if(d.length > kMostCrash) d = [d subdataWithRange:NSMakeRange(0, kMostCrash)];
		[r appendFormat:@"\n==== %@ ====\n%@\n", [c[1] lastPathComponent], cleaned(textOf(d))];
	}
	return r;
}

// ---------------------------------------------------------------- handing it out

static NSString *ownAddress(void)
{
	NSString *found = nil;
	struct ifaddrs *all = NULL;
	if(getifaddrs(&all) != 0) return nil;
	for(struct ifaddrs *i = all; i && !found; i = i->ifa_next)
	{
		if(!i->ifa_addr || i->ifa_addr->sa_family != AF_INET || strncmp(i->ifa_name, "en", 2) || !(i->ifa_flags & IFF_UP)) continue;
		char s[INET_ADDRSTRLEN];
		if(inet_ntop(AF_INET, &((struct sockaddr_in *)i->ifa_addr)->sin_addr, s, sizeof(s)) && strncmp(s, "169.254.", 8)) found = @(s);
	}
	freeifaddrs(all);
	return found;
}

static NSData *answer(NSString *status, NSString *headers, NSData *body)
{
	NSMutableData *d = [[[NSString stringWithFormat:@"HTTP/1.0 %@\r\n%@Content-Length: %lu\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
		status, headers, (unsigned long)body.length] dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
	[d appendData:body];
	return d;
}

static void serve(int fd, NSString *code, NSData *page, NSData *file, NSData *missing)
{
	int on = 1;
	struct timeval limit = {10, 0};
	setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof(limit));
	setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, sizeof(limit));
	char buf[2048];
	ssize_t n = recv(fd, buf, sizeof(buf) - 1, 0);
	if(n > 0)
	{
		buf[n] = 0;
		NSString *line = [[NSString alloc] initWithBytes:buf length:strcspn(buf, "\r\n") encoding:NSISOLatin1StringEncoding];
		NSArray *parts = [line componentsSeparatedByString:@" "];
		NSString *path = parts.count > 1 && [parts[0] isEqualToString:@"GET"] ? parts[1] : @"";
		NSData *out = missing;
		if([path isEqualToString:[@"/" stringByAppendingString:code]]) out = page;
		else if([path isEqualToString:[NSString stringWithFormat:@"/%@/fronttube-log.txt", code]]) { out = file; LogLine(@"logs: saved by a device"); }
		const uint8_t *p = out.bytes;
		size_t left = out.length;
		while(left > 0) { ssize_t w = send(fd, p, left, 0); if(w <= 0) break; p += w; left -= (size_t)w; }
	}
	close(fd);
}

// Listens until the source is cancelled; its port in *port. nil when no port could be had.
static dispatch_source_t listenFor(NSString *code, NSString *text, int *port)
{
	int fd = socket(AF_INET, SOCK_STREAM, 0);
	if(fd < 0) return nil;
	int on = 1;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
	struct sockaddr_in at = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_ANY)};
	int ports[] = {8080, 8090, 0}, i = 0;
	for(; i < 3; i++) { at.sin_port = htons(ports[i]); if(bind(fd, (struct sockaddr *)&at, sizeof(at)) == 0) break; }
	socklen_t size = sizeof(at);
	if(i == 3 || listen(fd, 8) != 0 || getsockname(fd, (struct sockaddr *)&at, &size) != 0) { close(fd); return nil; }
	*port = ntohs(at.sin_port);

	NSString *safe = [[[text stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"] stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"]
		stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
	NSString *html = [NSString stringWithFormat:@"<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><title>FrontTube log</title>"
		"<style>body{font:16px sans-serif;margin:16px;background:#2f2f2f;color:#eee}a{display:inline-block;padding:14px 22px;background:#df2323;color:#fff;border-radius:4px;text-decoration:none}"
		"pre{font-size:11px;white-space:pre-wrap;word-wrap:break-word}</style></head><body><h2>FrontTube log</h2><p>Save it now: this page is gone once you close it on the TV.</p>"
		"<p><a href=\"/%@/fronttube-log.txt\" download>Save the log</a></p><p>Left out: searches, video titles, sign-in, IP addresses. It does list the ids of videos you played. Read it before you post it.</p><pre>%@</pre></body></html>", code, safe];
	NSData *page = answer(@"200 OK", @"Content-Type: text/html; charset=utf-8\r\n", [html dataUsingEncoding:NSUTF8StringEncoding]);
	NSData *file = answer(@"200 OK", @"Content-Type: text/plain; charset=utf-8\r\nContent-Disposition: attachment; filename=\"fronttube-log.txt\"\r\n", [text dataUsingEncoding:NSUTF8StringEncoding]);
	NSData *missing = answer(@"404 Not Found", @"Content-Type: text/plain\r\n", [@"not found" dataUsingEncoding:NSUTF8StringEncoding]);

	dispatch_queue_t q = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
	dispatch_source_t s = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, q);
	dispatch_source_set_event_handler(s, ^{
		int c = accept(fd, NULL, NULL);
		if(c >= 0) dispatch_async(q, ^{ serve(c, code, page, file, missing); });
	});
	dispatch_source_set_cancel_handler(s, ^{ close(fd); });
	dispatch_resume(s);
	return s;
}

static UIImage *qrCode(NSString *text)
{
	CIFilter *f = [CIFilter filterWithName:@"CIQRCodeGenerator"];
	if(!f) return nil;
	[f setValue:[text dataUsingEncoding:NSISOLatin1StringEncoding] forKey:@"inputMessage"];
	[f setValue:@"M" forKey:@"inputCorrectionLevel"];
	CIImage *i = f.outputImage;
	if(!i) return nil;
	CGImageRef c = [[CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}] createCGImage:i fromRect:i.extent];
	if(!c) return nil;
	UIImage *u = [UIImage imageWithCGImage:c];
	CGImageRelease(c);
	return u;
}

// ---------------------------------------------------------------- the page

@implementation LogExport {
	UILabel *_title, *_address;
	UIView *_card;
	dispatch_source_t _source;
	BOOL _closed;
}

static UILabel *line(CGFloat y, CGFloat h, CGFloat size, UIColor *color, NSString *text, UIView *parent)
{
	UILabel *l = MakeLabel(CGRectMake(295.2, y, 1329.6, h), Roboto(size), color, text);
	l.textAlignment = NSTextAlignmentCenter;
	l.adjustsFontSizeToFitWidth = YES;
	[parent addSubview:l];
	return l;
}

// Drawn like the sign-in dialog (SignIn.m).
- (instancetype)initWithFrame:(CGRect)frame
{
	if(!(self = [super initWithFrame:frame])) return nil;
	self.backgroundColor = RGBA(32, 32, 32, 0.5);
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(192, 108, 1536, 864)];
	box.backgroundColor = [UIColor blackColor];
	[self addSubview:box];
	_title = line(150, 72, 54, [UIColor whiteColor], @"Preparing the log...", self);
	_card = [[UIView alloc] initWithFrame:CGRectMake(760, 250, 400, 400)];
	_card.backgroundColor = [UIColor whiteColor];
	_card.hidden = YES;
	[self addSubview:_card];
	_address = line(668, 60, 44, RGB(102, 153, 255), @"", self);
	line(738, 36, 28, RGB(128, 128, 128), @"Your phone or computer must be on the same network as the Apple TV.", self);
	line(776, 36, 28, RGB(128, 128, 128), @"Searches, titles and your sign-in are left out. The ids of videos you played are in it.", self);
	UIView *close = [[UIView alloc] initWithFrame:CGRectMake(1463.5, 851.2, 193.9, 73.6)];
	close.backgroundColor = RGB(241, 241, 241);
	UILabel *label = MakeLabel(close.bounds, Roboto(33.6), [UIColor blackColor], @"CLOSE");
	label.textAlignment = NSTextAlignmentCenter;
	[close addSubview:label];
	[self addSubview:close];

	NSString *screen = NSStringFromCGRect([UIScreen mainScreen].bounds);
	BOOL signedIn = AccountSignedIn();
	__weak LogExport *weakSelf = self;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSString *text = report(screen, signedIn), *ip = ownAddress();
		NSMutableString *code = [NSMutableString string];   // so that only who sees the TV can ask for it
		for(int i = 0; i < 6; i++) [code appendFormat:@"%c", "abcdefghjkmnpqrstuvwxyz23456789"[arc4random_uniform(31)]];
		int port = 0;
		dispatch_source_t source = ip ? listenFor(code, text, &port) : nil;
		NSString *address = [NSString stringWithFormat:@"%@:%d/%@", ip, port, code];
		UIImage *qr = source ? qrCode([@"http://" stringByAppendingString:address]) : nil;
		LogLine(@"logs: %@, %lu characters%@", source ? @"handed out" : ip ? @"no port" : @"no network", (unsigned long)text.length, source && !qr ? @", no QR code" : @"");
		dispatch_async(dispatch_get_main_queue(), ^{
			LogExport *s = weakSelf;
			if(!s || s->_closed) { if(source) dispatch_source_cancel(source); return; }
			[s show:address qr:qr source:source];
		});
	});
	return self;
}

- (void)show:(NSString *)address qr:(UIImage *)qr source:(dispatch_source_t)source
{
	_source = source;
	if(!source) { _title.text = @"The Apple TV is not connected to a network."; return; }
	_title.text = qr ? @"Scan this with your phone, or open the address" : @"Open this address on your phone or computer";
	_address.text = address;
	if(!qr) return;
	UIImageView *v = [[UIImageView alloc] initWithFrame:CGRectInset(_card.bounds, 24, 24)];
	v.image = qr;
	v.layer.magnificationFilter = kCAFilterNearest;
	[_card addSubview:v];
	_card.hidden = NO;
}

- (void)dealloc { if(_source) dispatch_source_cancel(_source); }

- (void)press:(RemoteButton)button
{
	if(_closed || (button != RemoteSelect && button != RemoteMenu)) return;
	_closed = YES;
	if(_source) dispatch_source_cancel(_source);
	_source = nil;
	if(self.onClose) self.onClose();
}
@end
