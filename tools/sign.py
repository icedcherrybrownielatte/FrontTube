# sign.py: the signed files the app reads from the repo (app/Signed.h). Needs the openssl command.
#   sign.py newkey <folder>                          a new key.pem (keep it secret, back it up) and cert.der (public)
#   sign.py config <key.pem> <config.json> <out>     config.json: {"serial": 1, "values": {...}}; raise serial each time
#   sign.py update <key.pem> <package.deb> <out>
#   sign.py check <cert.der> <file>                  prints the payload when the signature is right
import base64, hashlib, json, os, subprocess, sys, tempfile


def openssl(*args, data=None):
    r = subprocess.run(["openssl"] + list(args), input=data, capture_output=True)
    if r.returncode:
        sys.exit("openssl %s: %s" % (args[0], r.stderr.decode()))
    return r.stdout


def write(key, payload, out):
    data = json.dumps(payload, sort_keys=True).encode()
    sig = openssl("dgst", "-sha256", "-sign", key, data=data)
    with open(out + ".new", "w") as f:
        json.dump({"payload": base64.b64encode(data).decode(), "sig": base64.b64encode(sig).decode()}, f)
    os.replace(out + ".new", out)


cmd, args = (sys.argv + [""])[1], sys.argv[2:]
if cmd == "newkey" and len(args) == 1:
    os.makedirs(args[0], exist_ok=True)
    key, cert = os.path.join(args[0], "key.pem"), os.path.join(args[0], "cert.der")
    if os.path.exists(key):
        sys.exit("%s exists: not replaced (apps out there trust only the old one)" % key)
    os.umask(0o077)
    openssl("req", "-x509", "-newkey", "rsa:2048", "-sha256", "-nodes", "-days", "14600", "-subj", "/CN=FrontTube signing",
        "-keyout", key, "-outform", "DER", "-out", cert)
elif cmd == "config" and len(args) == 3:
    c = json.load(open(args[1]))
    if not isinstance(c.get("serial"), int) or c["serial"] < 1 or not isinstance(c.get("values"), dict):
        sys.exit("config.json needs a serial (1 or more) and values")
    write(args[0], {"kind": "config", "serial": c["serial"], "values": c["values"]}, args[2])
elif cmd == "update" and len(args) == 3:
    field = lambda f: subprocess.run(["dpkg-deb", "-f", args[1], f], capture_output=True, text=True, check=True).stdout.strip()
    d = open(args[1], "rb").read()
    write(args[0], {"kind": "update", "package": field("Package"), "version": field("Version"), "file": os.path.basename(args[1]),
        "size": len(d), "sha256": hashlib.sha256(d).hexdigest()}, args[2])
elif cmd == "check" and len(args) == 2:
    box = json.load(open(args[1]))
    data, sig = base64.b64decode(box["payload"]), base64.b64decode(box["sig"])
    with tempfile.TemporaryDirectory() as t:
        pub, s = os.path.join(t, "pub.pem"), os.path.join(t, "sig")
        open(pub, "wb").write(openssl("x509", "-inform", "DER", "-in", args[0], "-pubkey", "-noout"))
        open(s, "wb").write(sig)
        openssl("dgst", "-sha256", "-verify", pub, "-signature", s, data=data)
    print(data.decode())
else:
    sys.exit(open(os.path.abspath(__file__)).read().split("import ")[0])
