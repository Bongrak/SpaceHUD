"""Every L("…")/LF("…") key in Sources/SpaceHUD and tools/ has a Korean line, no Korean line is left over,
and both sides use the same format specifiers. Usage: python3 check.py <repo root>"""
import plistlib, re, subprocess, sys, pathlib

root = pathlib.Path(sys.argv[1])
keys = set()
for f in [*(root / "Sources/SpaceHUD").glob("*.swift"), *(root / "tools").glob("*/**/*.swift")]:
    for m in re.finditer(r'\bLF?\("((?:[^"\\]|\\.)*)"', f.read_text(encoding="utf-8")):
        keys.add(m.group(1).encode().decode("unicode_escape").encode("latin-1").decode("utf-8"))

def table(lang):
    p = root / f"Resources/{lang}.lproj/Localizable.strings"
    xml = subprocess.run(["plutil", "-convert", "xml1", "-o", "-", str(p)], capture_output=True, check=True).stdout
    return plistlib.loads(xml)

spec = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:ld|lu|d|u|@|f|s)")
ko, en = table("ko"), table("en")
fails = []
fails += [f"missing ko: {k!r}" for k in sorted(keys - ko.keys())]
fails += [f"unused ko: {k!r}" for k in sorted(ko.keys() - keys)]
fails += [f"en table should stay empty (English is the key): {k!r}" for k in en]
for k in sorted(keys & ko.keys()):
    a = sorted(re.sub(r"\d+\$", "", s) for s in spec.findall(k))
    b = sorted(re.sub(r"\d+\$", "", s) for s in spec.findall(ko[k]))
    if a != b:
        fails.append(f"format mismatch: {k!r} {a} vs {ko[k]!r} {b}")
for line in fails:
    print("FAIL ", line)
print(f"{len(keys)} keys, {len(ko)} Korean lines")
print("ALL PASS" if not fails else f"{len(fails)} FAIL")
sys.exit(1 if fails else 0)
