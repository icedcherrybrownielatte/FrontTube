// Signed: files from the repo that the app and its root helper trust. One JSON file, {"payload": base64, "sig": base64}:
// the payload is itself JSON, the signature RSA PKCS#1 v1.5 over its SHA-256. The certificate that carries the public
// key is built in (signing/cert.der, turned into SigningCert.h by build.sh). Made by tools/sign.py.
#import <Foundation/Foundation.h>

// The payload, when the signature is right and its "kind" is the one asked for; nil otherwise.
NSDictionary *SignedPayload(NSData *file, NSString *kind);
