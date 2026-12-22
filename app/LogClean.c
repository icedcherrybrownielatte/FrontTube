#include "LogClean.h"
#include <ctype.h>
#include <stdlib.h>
#include <string.h>

typedef struct { char *p; size_t n, room; int failed; } Out;

static void put(Out *o, const char *s, size_t n)
{
	if(o->failed) return;
	if(o->n + n + 1 > o->room)
	{
		size_t room = (o->n + n + 1) * 2;
		char *p = realloc(o->p, room);
		if(!p) { o->failed = 1; return; }
		o->p = p;
		o->room = room;
	}
	memcpy(o->p + o->n, s, n);
	o->n += n;
	o->p[o->n] = 0;
}

static void puts_(Out *o, const char *s) { put(o, s, strlen(s)); }

static int starts(const char *s, const char *end, const char *with)
{
	size_t n = strlen(with);
	return (size_t)(end - s) >= n && !memcmp(s, with, n);
}

static const char *find(const char *s, const char *end, const char *what)
{
	for(; s < end; s++) if(starts(s, end, what)) return s;
	return NULL;
}

// The length of an IPv4 address at s, 0 if there is none. Not part of a longer number or version (1.2.3.4.5).
static size_t address(const char *s, const char *end)
{
	const char *p = s;
	for(int part = 0; part < 4; part++)
	{
		int value = 0, digits = 0;
		while(p < end && isdigit((unsigned char)*p) && digits < 4) { value = value * 10 + *p++ - '0'; digits++; }
		if(!digits || digits > 3 || value > 255) return 0;
		if(part < 3) { if(p >= end || *p != '.') return 0; p++; }
	}
	if(p < end && (isdigit((unsigned char)*p) || (*p == '.' && p + 1 < end && isdigit((unsigned char)p[1])))) return 0;
	return (size_t)(p - s);
}

// Addresses and IP numbers of one stretch of a line.
static void copy(Out *o, const char *s, const char *end)
{
	const char *from = s, *first = s;
	while(s < end)
	{
		int web = starts(s, end, "https://") ? 8 : starts(s, end, "http://") ? 7 : 0;
		if(web)
		{
			const char *host = s + web, *stop = host;
			while(stop < end && !strchr(" \t\"'<>,;(){}", *stop)) stop++;
			const char *path = host;
			while(path < stop && *path != '/' && *path != '?') path++;
			// The video servers' addresses hold the viewer's IP address and keys in the path too.
			int video = find(host, path, "googlevideo") != NULL;
			const char *cut = path;
			if(!video) while(cut < stop && *cut != '?' && *cut != '#') cut++;
			put(o, from, (size_t)(s - from));
			put(o, s, (size_t)web);
			int local = starts(host, path, "127.");
			size_t ip = local ? 0 : address(host, path);
			if(ip) puts_(o, "(IP)");
			put(o, host + ip, (size_t)(cut - host) - ip);
			if(cut < stop) puts_(o, "...");
			from = s = stop;
			continue;
		}
		if(isdigit((unsigned char)*s) && (s == first || (!isalnum((unsigned char)s[-1]) && s[-1] != '.')) && !starts(s, end, "127."))
		{
			size_t n = address(s, end);
			if(n)
			{
				put(o, from, (size_t)(s - from));
				puts_(o, "(IP)");
				from = s = s + n;
				continue;
			}
		}
		s++;
	}
	put(o, from, (size_t)(end - from));
}

char *LogClean(const char *text)
{
	Out o = {0};
	put(&o, "", 0);
	const char *line = text;
	while(*line)
	{
		const char *end = strchr(line, '\n');
		if(!end) end = line + strlen(line);
		// "819657499.763 message"
		const char *m = line;
		while(m < end && (isdigit((unsigned char)*m) || *m == '.')) m++;
		if(m < end && *m == ' ') m++;
		if(find(line, end, "CrashReporter Key") || find(line, end, "Incident Identifier")) { line = *end ? end + 1 : end; continue; }
		const char *q1 = NULL, *q2 = NULL;
		if(starts(m, end, "search \"") || starts(m, end, "play "))
		{
			q1 = memchr(m, '"', (size_t)(end - m));
			if(q1) for(q2 = end - 1; q2 > q1 && *q2 != '"'; q2--) ;
			if(q2 == q1) q2 = NULL;
		}
		if(q1 && !q2) { copy(&o, line, q1); puts_(&o, "(left out)"); }   // no closing quote: nothing after the first is safe
		else if(q1)
		{
			copy(&o, line, q1);
			puts_(&o, "(left out)");
			// A search's first result: its channel's name follows, which may hold quotes itself.
			const char *first = find(q1, end, "; first: ");
			if(first && first < q2) { const char *c = find(q1, first, "\": "); q2 = c ? c : first - 1; }
			copy(&o, q2 + 1, first ? first : end);
		}
		else if(starts(m, end, "button type "))
		{
			const char *phase = find(m, end, " phase ");
			put(&o, line, (size_t)(m - line));
			puts_(&o, "button");
			if(phase) copy(&o, phase, end);
		}
		else copy(&o, line, end);
		if(*end) put(&o, end, 1);
		line = *end ? end + 1 : end;
	}
	if(o.failed) { free(o.p); return NULL; }
	return o.p;
}
