#!/usr/bin/env python3
"""Netland post-patch step. Run from the RustDesk repo root, AFTER netland.patch.

1. Separates the app identity from stock RustDesk (APP_NAME, ORG, exe name,
   icons, resource strings, Persian texts) so that service name, IPC pipe,
   config folder, install dir and registry keys are all "Netland".
2. Adds the remote-updatable ad banner to the desktop connection page.

Required edits fail the build loudly (so you never ship a half-branded app).
Optional edits only print a warning.
"""
import os
import re
import shutil
import sys

ROOT = os.getcwd()
HERE = os.path.dirname(os.path.abspath(__file__))
APP = "Netland"
ORG = "ir.netland"
ads_url = os.environ.get("NETLAND_ADS_URL", "").strip()

failed = []


def rd(path):
    with open(os.path.join(ROOT, path), encoding="utf-8", newline="") as f:
        return f.read()


def wr(path, text):
    with open(os.path.join(ROOT, path), "w", encoding="utf-8", newline="") as f:
        f.write(text)


def step(label, path, fn, required=True):
    full = os.path.join(ROOT, path)
    if not os.path.exists(full):
        msg = f"{label}: file not found: {path}"
        if required:
            failed.append(msg)
        print(("ERROR " if required else "warn  ") + msg)
        return
    old = rd(path)
    new = fn(old)
    if new is None or new == old:
        msg = f"{label}: pattern not matched in {path}"
        if required:
            failed.append(msg)
        print(("ERROR " if required else "warn  ") + msg)
        return
    wr(path, new)
    print("ok    " + label)


# ---------------------------------------------------------------- identity
def app_name(s):
    return re.sub(
        r'(pub\s+static\s+ref\s+APP_NAME\s*:\s*RwLock<String>\s*=\s*RwLock::new\(\s*)"RustDesk"',
        r'\1"%s"' % APP, s, count=1)


def org(s):
    return re.sub(
        r'(pub\s+static\s+ref\s+ORG\s*:\s*RwLock<String>\s*=\s*RwLock::new\(\s*)"[^"]*"',
        r'\1"%s"' % ORG, s, count=1)


def binary_name(s):
    return re.sub(r'(set\(\s*BINARY_NAME\s+)"rustdesk"', r'\1"netland"', s, count=1)


def rc_strings(s):
    out = []
    for line in s.splitlines(keepends=True):
        if "VALUE" in line:
            line = line.replace("RustDesk", APP).replace("rustdesk", "netland")
        out.append(line)
    return "".join(out)


def values_only(word_from, word_to, skip_keys=("powered_by_me",)):
    pat = re.compile(r'^(\s*\(\s*"([^"]*)"\s*,\s*")(.*)("\s*\)\s*,?\s*)$')

    def fn(s):
        out = []
        for line in s.splitlines(keepends=True):
            body = line.rstrip("\r\n")
            nl = line[len(body):]
            m = pat.match(body)
            if m and m.group(2) not in skip_keys and word_from in m.group(3):
                body = m.group(1) + m.group(3).replace(word_from, word_to) + m.group(4)
            out.append(body + nl)
        return "".join(out)

    return fn


step("APP_NAME -> Netland", "libs/hbb_common/src/config.rs", app_name)
step("ORG -> ir.netland", "libs/hbb_common/src/config.rs", org, required=False)
step("Windows exe name -> netland.exe", "flutter/windows/CMakeLists.txt", binary_name)
step("Windows resource strings", "flutter/windows/runner/Runner.rc", rc_strings, required=False)
step("Persian texts", "src/lang/fa.rs", values_only("RustDesk", "نت لند"), required=False)
step("English texts", "src/lang/en.rs", values_only("RustDesk", APP), required=False)

# icons: overwrite the stock ones with the Netland icon (same file names)
ico = os.path.join(HERE, "icons", "netland.ico")
for target in ("flutter/windows/runner/resources/app_icon.ico",
               "res/icon.ico", "res/tray-icon.ico"):
    full = os.path.join(ROOT, target)
    if os.path.exists(full):
        shutil.copyfile(ico, full)
        print("ok    icon -> " + target)
    else:
        print("warn  icon target missing: " + target)


# --------------------------------------------------------------- ad banner
def add_import(s):
    if "flutter_hbb/netland_ads.dart" in s:
        return s
    pat = re.compile(r"import 'package:flutter_hbb/netland_theme.dart';(\r?\n)")
    if not pat.search(s):
        return None
    return pat.sub(
        lambda m: m.group(0) + "import 'package:flutter_hbb/netland_ads.dart';" + m.group(1),
        s, count=1)


def add_banner(s):
    if "NetlandAdBanner()" in s:
        return s
    pat = re.compile(
        r'(\n[ \t]*)(Row\(\s*children:\s*\[\s*Flexible\(child:\s*_buildRemoteIDTextField\(context\)\))')
    if len(pat.findall(s)) != 1:
        return None
    return pat.sub(r'\1const NetlandAdBanner(),\1\2', s, count=1)


cp = "flutter/lib/desktop/pages/connection_page.dart"
step("ad banner import", cp, add_import)
step("ad banner placement", cp, add_banner)

# put the Dart file in place with the ads URL baked in
dart = open(os.path.join(HERE, "netland_ads.dart"), encoding="utf-8").read()
dart = dart.replace("__NETLAND_ADS_URL__", ads_url)
os.makedirs(os.path.join(ROOT, "flutter/lib"), exist_ok=True)
wr("flutter/lib/netland_ads.dart", dart)
print("ok    netland_ads.dart (ads url: %s)" % (ads_url or "<empty - welcome card only>"))

if failed:
    print("\nFAILED required steps:")
    for f in failed:
        print(" - " + f)
    sys.exit(1)
print("\nNetland post-patch finished.")
