#import "Log.h"
#include <stdio.h>

static const long kMaxLog = 512 * 1024;

static FILE *gFile;

static void logException(NSException *e)
{
	LogLine(@"EXCEPTION %@: %@\n%@", e.name, e.reason, [e.callStackSymbols componentsJoinedByString:@"\n"]);
}

void LogOpen(void)
{
	[[NSFileManager defaultManager] createDirectoryAtPath:LOG_DIR withIntermediateDirectories:YES attributes:nil error:nil];
	gFile = fopen([[LOG_DIR stringByAppendingPathComponent:@"log.txt"] fileSystemRepresentation], "a");
	if(gFile) fseek(gFile, 0, SEEK_END);
	LogLine(@"----------------");
	NSSetUncaughtExceptionHandler(&logException);
}

void LogLine(NSString *format, ...)
{
	static NSObject *lock;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ lock = [NSObject new]; });
	va_list ap;
	va_start(ap, format);
	NSString *s = [[NSString alloc] initWithFormat:format arguments:ap];
	va_end(ap);
	@synchronized(lock)
	{
		if(!gFile) return;
		if(ftell(gFile) > kMaxLog)
		{
			NSString *now = [LOG_DIR stringByAppendingPathComponent:@"log.txt"], *old = [LOG_DIR stringByAppendingPathComponent:@"log.old.txt"];
			fclose(gFile);
			rename(now.fileSystemRepresentation, old.fileSystemRepresentation);
			gFile = fopen(now.fileSystemRepresentation, "a");
			if(!gFile) return;
		}
		fprintf(gFile, "%.3f %s\n", CFAbsoluteTimeGetCurrent(), s.UTF8String);
		fflush(gFile);
	}
}
