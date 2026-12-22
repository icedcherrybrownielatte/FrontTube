#import "BufferLimit.h"
#import "Log.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <string.h>

// MediaToolbox's own item has the property PreferredMaximumBufferDuration (seconds, a number; 50 unless set, which the
// player does not keep to; once set, it does). It is reached through CoreMedia's table of functions for its objects.
// AVPlayerItem's setLimitReadAhead: does nothing for streams (tested).
typedef struct {
	uintptr_t version;
	size_t size;
	void *equal, *invalidate, *finalize, *describe;
	OSStatus (*copyProperty)(void *object, CFStringRef key, CFAllocatorRef allocator, void *valueOut);
	OSStatus (*setProperty)(void *object, CFStringRef key, CFTypeRef value);
} FigClass;
typedef struct { void *reserved; const FigClass *cls; } FigTable;

static void *figItemOf(AVPlayerItem *item)
{
	Ivar inner = class_getInstanceVariable([AVPlayerItem class], "_playerItem");
	const char *type = inner ? ivar_getTypeEncoding(inner) : NULL;
	id object = type && type[0] == '@' ? object_getIvar(item, inner) : nil;
	Ivar fig = object ? class_getInstanceVariable([object class], "figPlaybackItem") : NULL;
	type = fig ? ivar_getTypeEncoding(fig) : NULL;
	if(!type || strcmp(type, "^{OpaqueFigPlaybackItem=}")) return NULL;
	return *(void **)((char *)(__bridge void *)object + ivar_getOffset(fig));
}

BOOL LimitBuffer(AVPlayerItem *item, double seconds)
{
	if([UIDevice currentDevice].systemVersion.intValue != 8) return NO;   // only tested there
	static const FigTable *(*tableOf)(void *);
	static dispatch_once_t once;
	dispatch_once(&once, ^{ tableOf = (const FigTable *(*)(void *))dlsym(RTLD_DEFAULT, "CMBaseObjectGetVTable"); });
	void *fig = tableOf ? figItemOf(item) : NULL;
	const FigTable *table = fig ? tableOf(fig) : NULL;
	const FigClass *c = table ? table->cls : NULL;
	if(!c || c->version != 1 || !c->copyProperty || !c->setProperty) return NO;
	CFStringRef key = CFSTR("PreferredMaximumBufferDuration");
	CFTypeRef was = NULL;
	if(c->copyProperty(fig, key, NULL, &was) || !was) return NO;
	BOOL number = CFGetTypeID(was) == CFNumberGetTypeID();
	CFRelease(was);
	if(!number) return NO;
	OSStatus result = c->setProperty(fig, key, (__bridge CFTypeRef)@(seconds));
	LogLine(@"buffer limit %.0f s: %d", seconds, (int)result);
	return YES;   // also when refused: asking again would not change that
}
