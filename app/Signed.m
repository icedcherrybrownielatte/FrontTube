#import "Signed.h"
#import "SigningCert.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>

static SecKeyRef copyPublicKey(void)
{
	NSData *der = [NSData dataWithBytes:kSigningCert length:sizeof(kSigningCert)];
	SecCertificateRef cert = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)der);
	if(!cert) return NULL;
	SecPolicyRef policy = SecPolicyCreateBasicX509();
	SecTrustRef trust = NULL;
	SecKeyRef key = NULL;
	if(SecTrustCreateWithCertificates(cert, policy, &trust) == errSecSuccess)
	{
		// Only a way to the key: the certificate is trusted because it is built in, whatever this answers.
		SecTrustResultType result;
		SecTrustEvaluate(trust, &result);
		key = SecTrustCopyPublicKey(trust);
		CFRelease(trust);
	}
	CFRelease(policy);
	CFRelease(cert);
	return key;
}

NSDictionary *SignedPayload(NSData *file, NSString *kind)
{
	NSDictionary *box = file.length ? [NSJSONSerialization JSONObjectWithData:file options:0 error:nil] : nil;
	if(![box isKindOfClass:[NSDictionary class]] || ![box[@"payload"] isKindOfClass:[NSString class]] || ![box[@"sig"] isKindOfClass:[NSString class]]) return nil;
	NSData *payload = [[NSData alloc] initWithBase64EncodedString:box[@"payload"] options:0];
	NSData *sig = [[NSData alloc] initWithBase64EncodedString:box[@"sig"] options:0];
	if(!payload.length || !sig.length) return nil;
	SecKeyRef key = copyPublicKey();
	if(!key) return nil;
	uint8_t digest[CC_SHA256_DIGEST_LENGTH];
	CC_SHA256(payload.bytes, (CC_LONG)payload.length, digest);
	OSStatus status = SecKeyRawVerify(key, kSecPaddingPKCS1SHA256, digest, sizeof(digest), sig.bytes, sig.length);
	CFRelease(key);
	if(status != errSecSuccess) return nil;
	NSDictionary *d = [NSJSONSerialization JSONObjectWithData:payload options:0 error:nil];
	return [d isKindOfClass:[NSDictionary class]] && [d[@"kind"] isEqual:kind] ? d : nil;
}
