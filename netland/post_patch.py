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
    new = re.sub(
        r'(pub\s+static\s+ref\s+APP_NAME\s*:\s*RwLock<String>\s*=\s*RwLock::new\(\s*)"RustDesk"',
        r'\1"%s"' % APP, s, count=1)
    if new != s:
        return new
    # fallback: any line that defines APP_NAME with the "RustDesk" literal
    out, done = [], False
    for line in s.splitlines(keepends=True):
        if not done and "APP_NAME" in line and '"RustDesk"' in line and "static" in line:
            line = line.replace('"RustDesk"', '"%s"' % APP, 1)
            done = True
        out.append(line)
    if not done:
        print("DIAG  lines mentioning APP_NAME in config.rs:")
        for line in s.splitlines():
            if "APP_NAME" in line:
                print("DIAG    " + line.strip())
    return "".join(out)


def org(s):
    return re.sub(
        r'(pub\s+static\s+ref\s+ORG\s*:\s*RwLock<String>\s*=\s*RwLock::new\(\s*)"[^"]*"',
        r'\1"%s"' % ORG, s, count=1)


def binary_name(s):
    new = re.sub(r'(set\(\s*BINARY_NAME\s+)"rustdesk"', r'\1"netland"', s, count=1)
    if new != s:
        return new
    out, done = [], False
    for line in s.splitlines(keepends=True):
        if not done and "BINARY_NAME" in line and "rustdesk" in line.lower() and "set" in line.lower():
            line = re.sub(r'(?i)rustdesk', 'netland', line, count=1)
            done = True
        out.append(line)
    if not done:
        print("DIAG  lines mentioning BINARY_NAME:")
        for line in s.splitlines():
            if "BINARY_NAME" in line:
                print("DIAG    " + line.strip())
    return "".join(out)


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


# server address + public key are baked in from the NETLAND_SERVER / NETLAND_KEY
# environment variables at compile time (replaces the old hbb_common patch, which
# depended on an exact submodule revision).
def servers(s):
    if "NETLAND_SERVER" in s:
        return s
    new = re.sub(
        r'pub\s+const\s+RENDEZVOUS_SERVERS\s*:\s*&\[&str\]\s*=\s*&\[\s*"[^"]*"\s*\]\s*;',
        'pub const RENDEZVOUS_SERVERS: &[&str] = &[match option_env!("NETLAND_SERVER") {\n'
        '    Some(s) => s,\n    None => "rs-ny.rustdesk.com",\n}];', s, count=1)
    new = re.sub(
        r'pub\s+const\s+RS_PUB_KEY\s*:\s*&str\s*=\s*"([^"]*)"\s*;',
        lambda m: 'pub const RS_PUB_KEY: &str = match option_env!("NETLAND_KEY") {\n'
                  '    Some(s) => s,\n    None => "%s",\n};' % m.group(1), new, count=1)
    if new == s or "NETLAND_KEY" not in new or "NETLAND_SERVER" not in new:
        print("DIAG  lines mentioning RENDEZVOUS_SERVERS / RS_PUB_KEY:")
        for line in s.splitlines():
            if "RENDEZVOUS_SERVERS" in line or "RS_PUB_KEY" in line:
                print("DIAG    " + line.strip())
        return None
    return new


step("server address + key", "libs/hbb_common/src/config.rs", servers)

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
def add_banner(s):
    """Adds the import AND the banner together (all or nothing).
    Works with both LF and CRLF line endings (Windows checkouts use CRLF)."""
    if "NetlandAdBanner" in s:
        return s
    nl = "\r\n" if "\r\n" in s else "\n"
    imp = "import 'package:flutter_hbb/netland_ads.dart';"
    m = re.search(r"import 'package:flutter_hbb/netland_theme\.dart';", s)
    if m is None:
        m = re.search(r"import 'package:flutter/material\.dart';", s)
    if m is None:
        return None
    pat = re.compile(
        r'([ \t]*)(Row\(\s*children:\s*\[\s*Flexible\(child:\s*_buildRemoteIDTextField\(context\)\))')
    if len(pat.findall(s)) != 1:
        return None
    s = pat.sub(lambda k: k.group(1) + "const NetlandAdBanner()," + nl + k.group(1) + k.group(2), s, count=1)
    return s[:m.end()] + nl + imp + s[m.end():]


cp = "flutter/lib/desktop/pages/connection_page.dart"
step("ad banner (import + placement)", cp, add_banner, required=False)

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
