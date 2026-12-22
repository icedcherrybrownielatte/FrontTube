#import "Account.h"
#import "Log.h"
#import "Config.h"
#include <sys/stat.h>

// The 2018 client's "device" sign-in profile (17499bfb app-prod.js, function Sca): on an Apple TV it used
// 9121908727-guq9...; on other TVs, and in the PC copy, 861556708454-d6dl..., whose code request YouTube still
// answered (test log, 2026-12-06). That one is used here.
#define kClientID ConfigString(@"oauth_client_id")
#define kClientSecret ConfigString(@"oauth_client_secret")
static NSString *const kScope = @"http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content";
static NSString *const kOAuth = @"https://www.youtube.com/o/oauth2/";
#define kAccountFile @"/var/mobile/Library/FrontTube/account.plist"

static NSString *gAccess, *gRefresh;
static NSDate *gAccessUntil;
static NSString *gDeviceCode;
static NSTimeInterval gInterval;
static NSDate *gCodeUntil;
static NSUInteger gWaitGeneration;

static void load(void)
{
	static BOOL loaded;
	if(loaded) return;
	loaded = YES;
	NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kAccountFile];
	gRefresh = d[@"refresh_token"];
}

static void save(void)
{
	if(!gRefresh) { [[NSFileManager defaultManager] removeItemAtPath:kAccountFile error:nil]; return; }
	[@{@"refresh_token": gRefresh} writeToFile:kAccountFile atomically:YES];
	chmod([kAccountFile fileSystemRepresentation], 0600);
}

static NSString *formEncode(NSDictionary *form)
{
	NSMutableArray *parts = [NSMutableArray array];
	NSMutableCharacterSet *ok = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
	[ok addCharactersInString:@"-._~"];
	for(NSString *k in form)
		[parts addObject:[NSString stringWithFormat:@"%@=%@", k, [form[k] stringByAddingPercentEncodingWithAllowedCharacters:ok]]];
	return [parts componentsJoinedByString:@"&"];
}

// POST a form to the OAuth endpoint; done on the main thread with the JSON answer (also for 4xx answers, which carry
// "error") or nil.
static void post(NSString *endpoint, NSDictionary *form, void (^done)(NSDictionary *answer))
{
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kOAuth stringByAppendingString:endpoint]]];
	r.HTTPMethod = @"POST";
	[r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
	r.HTTPBody = [formEncode(form) dataUsingEncoding:NSUTF8StringEncoding];
	[[[NSURLSession sharedSession] dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		NSDictionary *answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
		if(![answer isKindOfClass:[NSDictionary class]]) answer = nil;
		if(!answer) LogLine(@"oauth %@: %@ (HTTP %ld)", endpoint, error.localizedDescription ?: @"no answer",
			(long)([response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0));
		dispatch_async(dispatch_get_main_queue(), ^{ done(answer); });
	}] resume];
}

BOOL AccountSignedIn(void)
{
	load();
	return gRefresh != nil;
}

void AccountStart(void (^done)(NSString *code, NSString *url, NSString *problem))
{
	post(@"device/code", @{@"client_id": kClientID, @"scope": kScope}, ^(NSDictionary *a) {
		NSString *code = a[@"user_code"], *url = a[@"verification_url"] ?: a[@"verification_uri"];
		if(![code isKindOfClass:[NSString class]] || !a[@"device_code"])
		{
			LogLine(@"oauth device/code: %@", a[@"error"]);
			done(nil, nil, a[@"error"] ? [NSString stringWithFormat:@"Sign-in failed (%@).", a[@"error"]] : @"Couldn't reach YouTube.");
			return;
		}
		gDeviceCode = a[@"device_code"];
		gInterval = MAX(5, [a[@"interval"] doubleValue]);
		gCodeUntil = [NSDate dateWithTimeIntervalSinceNow:[a[@"expires_in"] doubleValue] ?: 1800];
		LogLine(@"oauth: code issued, %@ s", a[@"expires_in"]);
		done(code, [url isKindOfClass:[NSString class]] ? url : @"youtube.com/activate", nil);
	});
}

static void tokenFrom(NSDictionary *a)
{
	gAccess = a[@"access_token"];
	gAccessUntil = [NSDate dateWithTimeIntervalSinceNow:[a[@"expires_in"] doubleValue] - 60];
	if([a[@"refresh_token"] isKindOfClass:[NSString class]]) gRefresh = a[@"refresh_token"];
	save();
}

static void poll(NSUInteger generation, void (^done)(BOOL signedIn, NSString *problem))
{
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gInterval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if(generation != gWaitGeneration) return;   // cancelled or started again
		if([gCodeUntil timeIntervalSinceNow] <= 0) { done(NO, @"The code has expired."); return; }
		post(@"token", @{@"client_id": kClientID, @"client_secret": kClientSecret, @"code": gDeviceCode,
			@"grant_type": @"http://oauth.net/grant_type/device/1.0"}, ^(NSDictionary *a) {
			if(generation != gWaitGeneration) return;
			NSString *err = a[@"error"];
			if([a[@"access_token"] isKindOfClass:[NSString class]])
			{
				tokenFrom(a);
				LogLine(@"oauth: signed in");
				done(YES, nil);
				return;
			}
			if([err isEqual:@"slow_down"]) gInterval += 5;
			if(!a || [err isEqual:@"authorization_pending"] || [err isEqual:@"slow_down"]) { poll(generation, done); return; }
			LogLine(@"oauth token: %@", a[@"error"]);
			done(NO, [err isEqual:@"access_denied"] ? @"Sign-in was refused." : [NSString stringWithFormat:@"Sign-in failed (%@).", err]);
		});
	});
}

void AccountWait(void (^done)(BOOL signedIn, NSString *problem))
{
	poll(++gWaitGeneration, [done copy]);
}

void AccountCancel(void)
{
	gWaitGeneration++;
	gDeviceCode = nil;
}

void AccountSignOut(void)
{
	load();
	if(gRefresh) post(@"revoke", @{@"token": gRefresh}, ^(NSDictionary *a) {});
	gAccess = gRefresh = nil;
	save();
	LogLine(@"oauth: signed out");
}

void AccountAccessToken(void (^done)(NSString *token))
{
	load();
	if(!gRefresh) { done(nil); return; }
	if(gAccess && [gAccessUntil timeIntervalSinceNow] > 0) { done(gAccess); return; }
	post(@"token", @{@"client_id": kClientID, @"client_secret": kClientSecret, @"refresh_token": gRefresh,
		@"grant_type": @"refresh_token"}, ^(NSDictionary *a) {
		if([a[@"access_token"] isKindOfClass:[NSString class]]) { tokenFrom(a); done(gAccess); return; }
		LogLine(@"oauth refresh: %@", a[@"error"]);
		// A refused refresh token (revoked at myaccount.google.com) signs the TV out.
		if([a[@"error"] isEqual:@"invalid_grant"]) { gRefresh = nil; save(); }
		done(nil);
	});
}
