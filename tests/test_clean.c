// What LogClean leaves out and what it keeps. Exit code 0: all as expected.
#include "../app/LogClean.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int bad;

static void expect(const char *in, const char *want)
{
	char *got = LogClean(in);
	if(!got || strcmp(got, want)) { printf("in:   %s\nwant: %s\ngot:  %s\n", in, want, got ? got : "(null)"); bad = 1; }
	free(got);
}

int main(void)
{
	expect("", "");
	expect("1.5 splash off\n", "1.5 splash off\n");
	expect("1.5 search \"my secret\": 20 videos, more to come; first: Some \"Best\" Channel | 2M | x | 3:22\n2.0 next",
		"1.5 search (left out): 20 videos, more to come\n2.0 next");
	expect("1.5 search \"say \"hi\" now\": 2 videos; first: A |  |  | \n", "1.5 search (left out): 2 videos\n");
	expect("1.5 play 0MzWiKjSr9I \"What \"Is\" a Nebula?\"\n", "1.5 play 0MzWiKjSr9I (left out)\n");
	expect("1.5 search \"cut", "1.5 search (left out)");
	expect("1.5 play abc: http://127.0.0.1:53046/master.m3u8 (168s)", "1.5 play abc: http://127.0.0.1:53046/master.m3u8 (168s)");
	expect("1.5 play abc: https://manifest.googlevideo.com/api/ip/81.2.3.4/key/yt8/x.m3u8 (9s)", "1.5 play abc: https://manifest.googlevideo.com... (9s)");
	expect("1.5 get https://www.youtube.com/tv?key=AIza&x=1: timed out HTTP 0", "1.5 get https://www.youtube.com/tv... timed out HTTP 0");
	expect("NSErrorFailingURLKey=https://a.com/b?key=S, code=3 \"The request timed out.\"", "NSErrorFailingURLKey=https://a.com/b..., code=3 \"The request timed out.\"");
	expect("fetch http://10.0.0.7:8000/config.signed: HTTP 404", "fetch http://(IP):8000/config.signed: HTTP 404");
	expect("from 81.2.3.4, version 1.2.3.4.5 and 7.20261201.16.00 on 127.0.0.1", "from (IP), version 1.2.3.4.5 and 7.20261201.16.00 on 127.0.0.1");
	expect("CrashReporter Key:   abc\nReason: x\nIncident Identifier: 1-2\nend", "Reason: x\nend");
	expect("1.5 button type 8 phase 0 at 2742.993\n", "1.5 button phase 0 at 2742.993\n");
	// Any bytes: no crash (run with the address sanitizer).
	srand(1);
	const char *bits[] = {"search \"", "play ", "http://", "https://", "googlevideo", "\"", "\n", "1.2.3.4", "; first: ", "\": ", "?", "/", "9", ".", " ", "\xf0\x9f\x98\x80"};
	for(int i = 0; i < 200000; i++)
	{
		char s[200] = "";
		for(int n = rand() % 12; n--; ) strcat(s, bits[rand() % 16]);
		char *c = LogClean(s);
		if(!c) bad = 1;
		free(c);
	}
	return bad;
}
