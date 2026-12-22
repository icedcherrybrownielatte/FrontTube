# take_assets.py <zip, folder or http(s) address> <output folder>: the known asset files (docs/ASSETS.md), checked.
# Names are matched without their folder, only the ones listed are written, and nothing is unpacked anywhere else.
import io, os, struct, sys, urllib.request, zipfile
MAX_ZIP, MAX_FILE, MAX_SIDE = 16 << 20, 4 << 20, 2048
NAMES = ["icons.ttf", "background.png", "sheen.png", "splash.png", "logo.png", "icon.png", "tile@1080.png", "tile@720.png"]
SIZES = {"tile@1080.png": (282, 159), "tile@720.png": (188, 106)}


def read(source):
    """name -> bytes"""
    if os.path.isdir(source):
        return {n: open(os.path.join(source, n), "rb").read(MAX_FILE + 1) for n in NAMES if os.path.isfile(os.path.join(source, n))}
    if source.startswith(("http://", "https://")):
        data = urllib.request.urlopen(source, timeout=60).read(MAX_ZIP + 1)
    else:
        data = open(source, "rb").read(MAX_ZIP + 1)
    if len(data) > MAX_ZIP:
        sys.exit("the zip is larger than 16 MB")
    found = {}
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for i in z.infolist():
            name = i.filename.replace("\\", "/").rsplit("/", 1)[-1]
            if name in NAMES and name not in found and not i.filename.startswith("__MACOSX/"):
                if i.file_size > MAX_FILE:
                    sys.exit("%s is larger than 4 MB" % name)
                found[name] = z.read(i)
    return found


def problem(name, d):
    if len(d) > MAX_FILE:
        return "larger than 4 MB"
    if name.endswith(".ttf"):
        return None if d[:4] in (b"\0\1\0\0", b"OTTO", b"true") else "not a TrueType or OpenType font"
    if d[:8] != b"\x89PNG\r\n\x1a\n" or len(d) < 33:
        return "not a PNG"
    w, h = struct.unpack(">II", d[16:24])
    if not 0 < w <= MAX_SIDE or not 0 < h <= MAX_SIDE:
        return "%dx%d: at most 2048 a side" % (w, h)
    if name in SIZES and (w, h) != SIZES[name]:
        return "%dx%d: must be %dx%d" % ((w, h) + SIZES[name])
    return None


files = read(sys.argv[1])
if not files:
    sys.exit("no asset files in %s (docs/ASSETS.md lists the names)" % sys.argv[1])
bad = ["%s: %s" % (n, problem(n, d)) for n, d in files.items() if problem(n, d)]
if bad:
    sys.exit("\n".join(bad))
os.makedirs(sys.argv[2], exist_ok=True)
for n, d in files.items():
    with open(os.path.join(sys.argv[2], n), "wb") as f:
        f.write(d)
print("custom assets: " + ", ".join(sorted(files)))
