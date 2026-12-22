# check_package.py <package.deb> [--custom-assets]: stops when a package that is to be published holds anything but the
# files expected in it, or a picture or font of Google's (by hash; tools/google_files.sha256 lists the 2018 client's).
import hashlib, os, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
APP = "Applications/FrontTube.app/"
EXPECTED = {APP + n for n in ("FrontTube", "Info.plist", "botguard.html", "botguard_frame.html", "apply-art.sh", "Roboto-Regular.ttf",
    "Roboto-Bold.ttf", "MaterialIcons-Regular.ttf", "LICENSE-Roboto.txt", "LICENSE-MaterialIcons.txt",
    "icon.png", "splash.png", "logo.png", "tile@1080.png", "tile@720.png")} | {
    "Applications/AppleTV.app/FrontTube.appliance", "Library/MobileSubstrate/DynamicLibraries/FrontTubeTile.dylib",
    "Library/MobileSubstrate/DynamicLibraries/FrontTubeTile.plist", "Library/LaunchDaemons/com.atv.fronttube.update.plist",
    "usr/libexec/fronttube-update"}

deb, custom = sys.argv[1], "--custom-assets" in sys.argv
banned = {l.split()[0] for l in open(os.path.join(HERE, "google_files.sha256")) if l.strip() and l[0] != "#"}
problems = []
if subprocess.run(["dpkg-deb", "-f", deb, "Package"], capture_output=True, text=True).stdout.strip() != "atv-fronttube":
    problems.append("not the atv-fronttube package")
with tempfile.TemporaryDirectory() as t:
    subprocess.run(["dpkg-deb", "-x", deb, t], check=True)
    have = set()
    for root, _, files in os.walk(t):
        for f in files:
            p = os.path.join(root, f)
            name = os.path.relpath(p, t)
            have.add(name)
            data = open(p, "rb").read()
            if custom and name.startswith(APP + "Assets/"):
                continue
            if hashlib.sha256(data).hexdigest() in banned or b"lr-iconfont" in data:
                problems.append("a file of Google's: " + name)
            if name not in EXPECTED:
                problems.append("unexpected: " + name)
    problems += ["missing: " + n for n in sorted(EXPECTED - have)]
if problems:
    sys.exit("PACKAGE CHECK FAILED\n  " + "\n  ".join(problems))
print("package check: %d files, all expected%s" % (len(have), ", with custom assets: not for the public repo" if custom else ", none of Google's"))
