#!/usr/bin/env python3
"""Checks that every text of the app has an Italian and an English version.

Run after a Debug build: the compiler lists the texts it found in the .stringsdata files.
  scripts/check-strings.py
"""
import glob, json, os, plistlib, re, subprocess, sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SAME = {"", "%lld", "%@, %@", "%@: %@", "%lld dBm", "• %@", "↓ %@   ↑ %@", "↓ %@  ↑ %@", "ms", "https://192.168.1.20:8787", "MAC", "VPN", "Wi-Fi", "Internet", "EzyOpn", "EzyOpn %@", "OPNsense", "OPNsense %@",
        "pct exec ID -- openssl x509 -in /etc/ezyopn/cert.pem -noout -fingerprint -sha256"}  # not to be translated
read = lambda p: plistlib.loads(subprocess.run(["plutil", "-convert", "xml1", "-o", "-", p], check=True, capture_output=True).stdout)
spec = lambda s: re.findall(r"%(?:\d+\$)?(?:lld|@|%)", s)
files = glob.glob("build/DerivedData/Build/Intermediates.noindex/**/Debug/**/*.stringsdata", recursive=True)
if not files: sys.exit("no .stringsdata files: build the Debug configuration first")
keys = {e["key"] for f in files if os.path.exists("EzyOpnDock/" + os.path.basename(f).replace(".stringsdata", ".swift")) for l in json.load(open(f)).get("tables", {}).values() for e in l} - SAME
bad = []
for lang in ("it", "en"):
    t = read(f"EzyOpnDock/{lang}.lproj/Localizable.strings")
    bad += [f"{lang}: missing: {k}" for k in sorted(keys - t.keys())] + [f"{lang}: unused: {k}" for k in sorted(t.keys() - keys)]
    bad += [f"{lang}: different placeholders: {k}" for k, v in t.items() if spec(k) != spec(v)]
print("\n".join(bad) or f"{len(keys)} texts, all in Italian and English")
sys.exit(bool(bad))
