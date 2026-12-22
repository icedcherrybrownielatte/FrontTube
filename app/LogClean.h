// LogClean: a copy of a log without what does not concern a bug report: search words, video titles, the part of web
// addresses that carries keys and tokens, which button was pressed (the arrows on the search keyboard spell the words), IP addresses, and the identifiers in Apple's crash reports. Video ids stay:
// they are needed to try the same video. Plain C, so that the PC tests can run it (tests/test_clean.c).
// The result is the caller's to free; NULL when there is no memory.
char *LogClean(const char *text);
