// fronttube-update: the root helper that installs FrontTube's updates. launchd starts it when the app leaves a request
// in its inbox (Update.m) and at boot. Nothing in the inbox is trusted: it belongs to the user "mobile". The package is
// first copied to a folder only root can write, and that copy is checked and installed:
//   - update.signed carries the publisher's signature (app/Signed.h), and names this package, its version and SHA-256;
//   - the copy has that SHA-256, and dpkg reads that package name and version from it;
//   - the version is newer than the installed one (never the same, never older).
// It installs this one package and does nothing else. It waits for the app to be closed, and does not restart the home
// screen (a changed tile shows after the next restart of the TV).
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import "Signed.h"
#include <fcntl.h>
#include <spawn.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#define kPackage @"atv-fronttube"
#define kInbox "/var/mobile/Library/FrontTube/update"
#define kSpool "/var/root/Library/FrontTubeUpdate"
#define kLog "/var/log/fronttube-update.log"
static const size_t kMaxPackage = 32 << 20;

static void say(NSString *format, ...)
{
	va_list ap;
	va_start(ap, format);
	NSString *s = [[NSString alloc] initWithFormat:format arguments:ap];
	va_end(ap);
	struct stat st;
	FILE *f = fopen(kLog, stat(kLog, &st) == 0 && st.st_size > 65536 ? "w" : "a");
	if(f) { fprintf(f, "%s %s\n", [[[NSDate date] description] UTF8String], [s UTF8String]); fclose(f); }
}

// A file from the inbox. Not followed when it is a link, and only a plain file.
static NSData *readInbox(const char *path, size_t max)
{
	int fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
	if(fd < 0) return nil;
	struct stat st;
	NSMutableData *d = nil;
	if(fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 0 && (size_t)st.st_size <= max)
	{
		d = [NSMutableData dataWithLength:(NSUInteger)st.st_size];
		size_t have = 0;
		while(have < d.length)
		{
			ssize_t n = read(fd, (char *)d.mutableBytes + have, d.length - have);
			if(n <= 0) break;
			have += n;
		}
		if(have != d.length) d = nil;
	}
	close(fd);
	return d;
}

// Runs a program (no shell) and waits; its output, when asked for, comes back trimmed.
static int run(NSArray *arguments, NSString **output)
{
	int pipes[2] = {-1, -1};
	if(output && pipe(pipes)) return -1;
	posix_spawn_file_actions_t actions;
	posix_spawn_file_actions_init(&actions);
	posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
	if(output) { posix_spawn_file_actions_adddup2(&actions, pipes[1], 1); posix_spawn_file_actions_addclose(&actions, pipes[0]); }
	else posix_spawn_file_actions_addopen(&actions, 1, kLog, O_WRONLY | O_APPEND | O_CREAT, 0644);
	posix_spawn_file_actions_addopen(&actions, 2, kLog, O_WRONLY | O_APPEND | O_CREAT, 0644);
	char *argv[16] = {0};
	for(NSUInteger i = 0; i < arguments.count && i < 15; i++) argv[i] = (char *)[arguments[i] UTF8String];
	// FRONTTUBE_HELPER: the package's scripts then leave this helper and the home screen alone.
	char *env[] = {"PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin", "HOME=/var/root", "FRONTTUBE_HELPER=1", NULL};
	pid_t pid;
	int error = posix_spawn(&pid, argv[0], &actions, NULL, argv, env);
	posix_spawn_file_actions_destroy(&actions);
	if(output) close(pipes[1]);
	NSMutableData *d = [NSMutableData data];
	if(output)
	{
		char b[512];
		ssize_t n;
		while(!error && (n = read(pipes[0], b, sizeof(b))) > 0) if(d.length < 4096) [d appendBytes:b length:n];
		close(pipes[0]);
		*output = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	}
	if(error) return -1;
	int status = 0;
	if(waitpid(pid, &status, 0) != pid) return -1;
	return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static BOOL appRunning(void)
{
	int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
	size_t size = 0;
	if(sysctl(mib, 4, NULL, &size, NULL, 0) || !size) return NO;
	size += size / 4;
	struct kinfo_proc *p = malloc(size);
	BOOL found = NO;
	if(p && sysctl(mib, 4, p, &size, NULL, 0) == 0)
		for(size_t i = 0; i < size / sizeof(*p) && !found; i++) found = strcmp(p[i].kp_proc.p_comm, "FrontTube") == 0;
	free(p);
	return found;
}

static NSString *installed(void)
{
	NSString *v = nil;
	run(@[@"/usr/bin/dpkg-query", @"-W", @"-f=${Version}", kPackage], &v);
	return v;
}

// The spool's package against its notice; nil when all is right, else why not. The version comes back.
static NSString *problem(NSString *deb, NSData *notice, NSString **version)
{
	NSDictionary *u = SignedPayload(notice, @"update");
	if(!u) return @"the notice's signature is wrong";
	NSString *v = u[@"version"], *sha = u[@"sha256"];
	if(![u[@"package"] isEqual:kPackage] || ![v isKindOfClass:[NSString class]] || ![sha isKindOfClass:[NSString class]]) return @"the notice is not for this package";
	if([v rangeOfString:@"^[0-9][0-9A-Za-z.+~-]*$" options:NSRegularExpressionSearch].location == NSNotFound) return @"the version is malformed";
	NSData *d = [NSData dataWithContentsOfFile:deb];
	if(!d.length) return @"no package";
	uint8_t digest[CC_SHA256_DIGEST_LENGTH];
	CC_SHA256(d.bytes, (CC_LONG)d.length, digest);
	NSMutableString *hex = [NSMutableString string];
	for(size_t i = 0; i < sizeof(digest); i++) [hex appendFormat:@"%02x", digest[i]];
	if(![hex isEqualToString:sha.lowercaseString]) return @"the package's SHA-256 is wrong";
	NSString *field = nil;
	if(run(@[@"/usr/bin/dpkg-deb", @"-f", deb, @"Package"], &field) || ![field isEqualToString:kPackage]) return @"it is another package";
	if(run(@[@"/usr/bin/dpkg-deb", @"-f", deb, @"Version"], &field) || ![field isEqualToString:v]) return @"it is another version";
	*version = v;
	return nil;
}

static void clear(void)
{
	unlink(kSpool "/package.deb");
	unlink(kSpool "/update.signed");
}

static void clearInbox(void)
{
	unlink(kInbox "/request");
	unlink(kInbox "/package.deb");
	unlink(kInbox "/update.signed");
}

int main(void)
{
	@autoreleasepool {
		if(geteuid() != 0) return 1;
		umask(022);
		mkdir("/var/root/Library", 0755);
		mkdir(kSpool, 0700);
		struct stat st;
		if(lstat(kSpool, &st) || !S_ISDIR(st.st_mode) || st.st_uid != 0) return 1;
		chmod(kSpool, 0700);
		NSString *deb = @kSpool "/package.deb", *signedFile = @kSpool "/update.signed";
		NSFileManager *fm = [NSFileManager defaultManager];

		// An install that was cut short (the power went) left its package here: it is finished first.
		if([fm fileExistsAtPath:deb])
		{
			NSString *version = nil, *why = problem(deb, [NSData dataWithContentsOfFile:signedFile], &version), *status = nil;
			run(@[@"/usr/bin/dpkg-query", @"-W", @"-f=${Status} ${Version}", kPackage], &status);
			if(!why && ![status isEqualToString:[@"install ok installed " stringByAppendingString:version]])
			{
				say(@"finishing the install of %@ (was: %@)", version, status);
				say(@"dpkg: %d", run(@[@"/usr/bin/dpkg", @"-i", deb], NULL));
			}
			clear();
		}

		if(lstat(kInbox "/request", &st)) return 0;
		// Not while the app is used. It is asked every 5 s; the inbox is read only after, so the newest is taken.
		while(appRunning()) sleep(5);
		if(lstat(kInbox "/request", &st)) return 0;   // taken back in the settings
		NSData *notice = readInbox(kInbox "/update.signed", 64 << 10), *package = readInbox(kInbox "/package.deb", kMaxPackage);
		clearInbox();
		if(!notice || !package || ![package writeToFile:deb atomically:YES] || ![notice writeToFile:signedFile atomically:YES])
			{ say(@"refused: the request is incomplete"); clear(); return 0; }
		NSString *version = nil, *why = problem(deb, notice, &version), *old = installed();
		if(!why && (!old.length || run(@[@"/usr/bin/dpkg", @"--compare-versions", version, @"gt", old], NULL) != 0))
			why = [NSString stringWithFormat:@"%@ is not newer than %@", version, old];
		if(why) { say(@"refused: %@", why); clear(); return 0; }
		sync();
		int result = run(@[@"/usr/bin/dpkg", @"-i", deb], NULL);
		sync();
		say(@"%@ -> %@: dpkg %d, now %@", old, version, result, installed());
		clear();
	}
	return 0;
}
