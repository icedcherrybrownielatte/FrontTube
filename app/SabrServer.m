#import "SabrServer.h"
#import "SabrStream.h"
#import "TRSabrMedia.h"
#import "Log.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <unistd.h>

static const NSTimeInterval kSegmentWait = 20.0;

@interface SabrServer ()
@property (nonatomic, weak) SabrStream *stream;   // the server lives inside the stream; weak avoids a retain cycle
@property (nonatomic, assign) int listenFD;
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) uint16_t port;
@end

@implementation SabrServer

- (instancetype)initWithStream:(SabrStream *)stream
{
	if(!(self = [super init])) return nil;
	_stream = stream;
	_listenFD = -1;
	return self;
}

- (instancetype)initWithMaster:(NSString *)master
{
	if(!(self = [super init])) return nil;
	_master = [master copy];
	_listenFD = -1;
	return self;
}

- (void)declareStreamBad { [self stop]; }

- (void)start
{
	int fd = socket(AF_INET, SOCK_STREAM, 0);
	if(fd < 0) { LogLine(@"server: socket failed"); return; }
	int yes = 1; setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
	struct sockaddr_in addr = {0};
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	addr.sin_port = 0;   // OS picks a free port
	if(bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0 || listen(fd, 8) < 0)
	{
		LogLine(@"server: bind/listen failed"); close(fd); return;
	}
	socklen_t len = sizeof(addr);
	getsockname(fd, (struct sockaddr *)&addr, &len);
	self.port = ntohs(addr.sin_port);
	self.listenFD = fd;
	self.running = YES;
	LogLine(@"server: listening on 127.0.0.1:%u", self.port);

	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		while(self.running)
		{
			int cfd = accept(fd, NULL, NULL);
			if(cfd < 0) { if(self.running) continue; else break; }
			// AVPlayer drops its connections when it seeks (the resume seek right after the start did, 2026-12-20): a
			// send on one then must fail with EPIPE, not raise SIGPIPE, which ends the app without a crash report.
			int on = 1; setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
			// Each connection on its own queue: a blocked segment wait must not stall the others AVPlayer opens.
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ [self handle:cfd]; });
		}
	});
}

- (void)stop
{
	self.running = NO;
	if(self.listenFD >= 0) { close(self.listenFD); self.listenFD = -1; }
}

- (void)handle:(int)cfd
{
	char buf[4096];
	ssize_t n = recv(cfd, buf, sizeof(buf) - 1, 0);
	if(n <= 0) { close(cfd); return; }
	buf[n] = 0;

	// First token after "GET " up to a space is the path.
	NSString *reqLine = [[NSString alloc] initWithBytes:buf length:(NSUInteger)n encoding:NSUTF8StringEncoding];
	NSString *path = @"/";
	NSRange g = [reqLine rangeOfString:@"GET "];
	if(g.location != NSNotFound)
	{
		NSString *rest = [reqLine substringFromIndex:g.location + 4];
		NSRange sp = [rest rangeOfString:@" "];
		if(sp.location != NSNotFound) path = [rest substringToIndex:sp.location];
	}
	path = [path componentsSeparatedByString:@"?"][0];

	NSData *body = nil; NSString *type = @"application/octet-stream";
	SabrStream *stream = self.stream;

	if([path isEqualToString:@"/master.m3u8"])
	{
		body = [(self.master ?: [stream createHLSRootManifest]) dataUsingEncoding:NSUTF8StringEncoding];
		type = @"application/vnd.apple.mpegurl";
	}
	else if([path isEqualToString:@"/video.m3u8"] || [path isEqualToString:@"/audio.m3u8"])
	{
		BOOL video = [path isEqualToString:@"/video.m3u8"];
		TRSabrMedia *m = video ? stream.videoStream : stream.audioStream;
		if(!m.isReadyForPlayback) [self wait:m forSegment:0];
		body = [[m generateHLSManifest] dataUsingEncoding:NSUTF8StringEncoding];
		type = @"application/vnd.apple.mpegurl";
	}
	else if([path hasSuffix:@".ts"] && path.length > 5)
	{
		// "/s<itag>-<index>.ts"
		NSString *mid = [path substringWithRange:NSMakeRange(2, path.length - 5)];
		NSArray *c = [mid componentsSeparatedByString:@"-"];
		if(c.count == 2)
		{
			int itag = [c[0] intValue], idx = [c[1] intValue];
			TRSabrMedia *m = (stream.videoStream.itag == itag) ? stream.videoStream
			               : (stream.audioStream.itag == itag) ? stream.audioStream : nil;
			if(m)
			{
				int seq = idx + 1;   // SABR sequence numbers start at 1; HLS indices at 0
				if(m.segmentData[@(seq)] == nil) [self wait:m forSegment:seq];
				[stream handleBufferingWithCurrentSegment:(uint16_t)idx
				                               mediaType:(m == stream.videoStream) ? TRSabrMediaTypeVideo : TRSabrMediaTypeAudio];
				body = [m convertFMP4ToMPEGTSWithIndex:seq];
				type = @"video/mp2t";
			}
		}
	}

	if(!body) body = [@"not found" dataUsingEncoding:NSUTF8StringEncoding];

	NSString *head = [NSString stringWithFormat:
		@"HTTP/1.0 200 OK\r\nContent-Type: %@\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
		type, (unsigned long)body.length];
	NSMutableData *out = [[head dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
	[out appendData:body];

	const uint8_t *p = out.bytes; size_t left = out.length;
	while(left > 0) { ssize_t w = send(cfd, p, left, 0); if(w <= 0) break; p += w; left -= w; }
	close(cfd);
}

// Block until the media reports the segment loaded, or a timeout (so a dead stream never hangs the connection forever).
- (void)wait:(TRSabrMedia *)m forSegment:(int)seg
{
	dispatch_semaphore_t sem = dispatch_semaphore_create(0);
	[m registerCallback:^{ dispatch_semaphore_signal(sem); } forLoadedSegment:seg];
	// Cover the race where it loaded between the caller's check and the register above.
	if((seg == 0 && m.isReadyForPlayback) || (seg > 0 && m.segmentData[@(seg)] != nil))
		dispatch_semaphore_signal(sem);
	// Waiting alone is not enough: requests otherwise go out only when a segment is served, so a missing one that nobody
	// asked for (its request fell while another ran) would never come (2026-12-21: playback stood still for good).
	for(NSTimeInterval waited = 0; waited < kSegmentWait; waited += 2)
	{
		if(seg > 0 && m.segmentData[@(seg)] == nil) [self.stream fetchSegment:seg of:m];
		if(!dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) || !self.running) return;
	}
	LogLine(@"server: itag %d segment %d not loaded after %.0f s", m.itag, seg, kSegmentWait);
}

@end
