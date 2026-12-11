#!/usr/bin/env python3
"""Write the GitHub release notes for a build: python3 release-notes.py OUTDIR"""
import glob
import os
import re
import sys

out = sys.argv[1]
env = {}
for f in ("resolved.env", "build.env"):
    p = os.path.join(out, f)
    if os.path.exists(p):
        for line in open(p):
            m = re.match(r"^([A-Z0-9_]+)=(.*)$", line.strip())
            if m:
                env[m.group(1)] = m.group(2)

repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
mods = []
for line in open(os.path.join(repo, "config", "modules.conf")):
    line = line.strip()
    if line and not line.startswith("#"):
        name, _, desc = line.partition("#")
        mods.append((name.strip(), desc.strip()))

rel = os.path.join(out, "release")
isoparts = sorted(glob.glob(os.path.join(rel, "*.iso.part*")))
iso = sorted(glob.glob(os.path.join(rel, "*.iso")))
name = env.get("NAME", "SurfaceOS")
sha = ""
shafile = os.path.join(out, name + ".iso.sha256")
if os.path.exists(shafile):
    sha = open(shafile).read().split()[0]

print("## %s" % name)
print()
print("Based on **BlissOS %s** (`%s`), Android 17." % (env.get("BLISS_VERSION", "?"), env.get("BLISS_FILE", "?")))
print()
print("### Download")
print()
if isoparts:
    n = [os.path.basename(p) for p in isoparts]
    print("The ISO is larger than GitHub's 2 GB file limit, so it comes in %d parts. "
          "Download all of them into one folder, then join them:" % len(n))
    print()
    print("- **Windows** (Command Prompt): `copy /b %s %s.iso`" % ("+".join(n), name))
    print("- **Linux / macOS**: `cat %s.iso.part* > %s.iso`" % (name, name))
    print()
elif iso:
    print("Download `%s`." % os.path.basename(iso[0]))
    print()
if sha:
    print("SHA-256 of the joined ISO: `%s`" % sha)
    print()
print("Write it to a USB drive with [Rufus](https://rufus.ie) (DD mode) or Ventoy, "
      "turn off Secure Boot, then boot it (hold Volume Down while powering on). "
      "Full guide: [README](../../#install).")
print()
print("**Already on SurfaceOS?** Open *Surface Center* → *System update*; the "
      "`payload.part*` files below are that update, you don't need to download them.")
print()
print("### What's inside")
print()
print("| Component | Version |")
print("|---|---|")
print("| BlissOS | %s |" % env.get("BLISS_FILE", "?"))
print("| GApps | MindTheGapps %s (`%s`) |" % (env.get("GAPPS_TAG_RESOLVED", "?"), env.get("GAPPS_ASSET", "?")))
print("| Lawnchair | `%s` |" % env.get("LAWNCHAIR_ASSET", "?"))
print("| Kernel source for touch modules | android-generic/kernel-zenith @ `%s` |" % env.get("KERNEL_SHA", "?")[:12])
print()
print("Modules: " + ", ".join("`%s`" % m for m, _ in mods))
print()
print("Changes since the last release: see the commit list for this tag.")
