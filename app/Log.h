// Log: one text file, log.txt in LOG_DIR (appended; each start writes a separator line). Past 512 KB it becomes
// log.old.txt and a new one starts, so the two together stay under about 1 MB. Another app
// built with this file can log into its own folder by defining LOG_DIR (an NSString literal) when compiling.
// Uncaught Objective-C exceptions are logged with their reason and call stack.
#import <Foundation/Foundation.h>
#define HOME_DIR @"/var/mobile/Library/ATVHome"
#ifndef LOG_DIR
#define LOG_DIR HOME_DIR
#endif
void LogOpen(void);
void LogLine(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
