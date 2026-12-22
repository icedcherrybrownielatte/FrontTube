# cert_header.py <cert.der> <SigningCert.h>: the signing certificate as a C array.
import sys
data = open(sys.argv[1], "rb").read()
if data[:1] != b"\x30":
    sys.exit("%s is no DER certificate" % sys.argv[1])
with open(sys.argv[2], "w") as f:
    f.write("static const unsigned char kSigningCert[] = {%s};\n" % ",".join(map(str, data)))
