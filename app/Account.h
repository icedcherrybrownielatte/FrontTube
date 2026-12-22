// Account: signing in to YouTube the way the 2018 TV client did (OAuth 2.0 for TV devices: a code shown on the TV,
// entered by the user at youtube.com/activate) and keeping the account's token on the TV.
// The token is kept in /var/mobile/Library/FrontTube/account.plist (mode 0600), so the TV stays signed in. Signing
// out deletes it.
#import <Foundation/Foundation.h>

BOOL AccountSignedIn(void);

// Asks for a code. code is what the user types at url; then AccountWait polls until they have, or it runs out.
void AccountStart(void (^done)(NSString *code, NSString *url, NSString *problem));
// Called once: YES when signed in, NO with a problem (expired, refused, cancelled by AccountCancel).
void AccountWait(void (^done)(BOOL signedIn, NSString *problem));
void AccountCancel(void);
void AccountSignOut(void);

// A current access token for the Authorization header, refreshed when it has run out; nil when signed out or when
// refreshing failed. Called on the main thread.
void AccountAccessToken(void (^done)(NSString *token));
