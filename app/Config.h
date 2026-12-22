// Config: the values YouTube may force to change (client versions, user agents, sign-in id, switches), so that a change
// there needs no new package. Built-in defaults; over them config.signed from the repo (Signed.h), fetched at each start
// and kept for the next. Data only: a key that is not known here, or a value of another type, is ignored.
#import <Foundation/Foundation.h>

void ConfigLoad(void);    // the copy kept on the TV, at start
void ConfigFetch(void);   // the repo's, in the background; used at once when it comes
NSString *ConfigString(NSString *key);
BOOL ConfigOn(NSString *key);
NSString *RepoFile(NSString *name);   // the file's address on the repo; nil when no repo is set (repo.conf)
