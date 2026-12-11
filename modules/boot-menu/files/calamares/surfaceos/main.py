#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
#
# SurfaceOS Calamares job: runs after BlissOS has installed GRUB.
#
#  1. Installs rEFInd to <ESP>/EFI/SurfaceOS with a touch-friendly config:
#     big icons, touch input, two entries:
#       SurfaceOS -> \EFI\BlissOS\grubx64.efi (BlissOS' GRUB, which handles
#                    A/B slots, recovery and kernel options)
#       Windows   -> the firmware's own "Windows Boot Manager" entry,
#                    started via BootNext so BitLocker measurements stay the
#                    same as a normal Windows boot (no recovery-key prompts)
#  2. Makes rEFInd the first firmware boot entry (efibootmgr).
#  3. Makes GRUB's own menu hidden with a 1 s timeout (hold Esc to see it).
# Failures here never fail the installation: GRUB stays bootable.
import glob
import os
import re
import shutil
import subprocess

import libcalamares

SRC = "/usr/share/surfaceos/refind"


def pretty_name():
    return "Setting up the SurfaceOS boot menu."


def sh(cmd):
    libcalamares.utils.debug("surfaceos: " + " ".join(cmd))
    return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          universal_newlines=True)


def esp_device(esp_mount):
    out = sh(["findmnt", "-no", "SOURCE", esp_mount]).stdout.strip()
    return out or None


def disk_and_part(dev):
    name = os.path.basename(dev)
    disk = sh(["lsblk", "-no", "PKNAME", dev]).stdout.strip().splitlines()
    part = open("/sys/class/block/%s/partition" % name).read().strip()
    return "/dev/" + disk[0], part


def find_grub(esp):
    for c in ["EFI/BlissOS/grubx64.efi"] + sorted(glob.glob(os.path.join(esp, "EFI/*/grubx64.efi"))):
        p = c if c.startswith("/") else os.path.join(esp, c)
        if os.path.exists(p):
            return "\\" + os.path.relpath(p, esp).replace("/", "\\")
    return None


def refind_conf(grub, esp):
    icon = "\\EFI\\SurfaceOS\\icons\\"
    android_icon = "os_surfaceos.png" if os.path.exists(os.path.join(esp, "EFI/SurfaceOS/icons/os_surfaceos.png")) else "os_linux.png"
    conf = """# SurfaceOS boot menu (rEFInd). Edit freely; reinstalling rewrites it.
timeout 5
enable_touch
use_nvram false
resolution max
big_icon_size 256
small_icon_size 96
hideui hints,badges,arrows
showtools reboot,shutdown,firmware
default_selection "SurfaceOS"
# Windows comes from the firmware's own boot entry (started via BootNext).
# Other firmware entries are hidden; USB drives stay visible.
scanfor manual,firmware,external
dont_scan_firmware SurfaceOS,BlissOS,rEFInd,Network,PXE,IPv4,IPv6
"""
    if os.path.exists(os.path.join(SRC, "theme/background.png")):
        conf += "banner \\EFI\\SurfaceOS\\theme\\background.png\nbanner_scale fillscreen\n"
    if os.path.exists(os.path.join(SRC, "theme/selection_big.png")):
        conf += "selection_big \\EFI\\SurfaceOS\\theme\\selection_big.png\n"
        conf += "selection_small \\EFI\\SurfaceOS\\theme\\selection_small.png\n"
    conf += """
menuentry "SurfaceOS" {
    icon %s%s
    loader %s
}
""" % (icon, android_icon, grub)
    return conf


def install_refind(root, esp):
    grub = find_grub(esp)
    if not grub:
        libcalamares.utils.warning("surfaceos: GRUB not found on the ESP; skipping rEFInd")
        return
    dst = os.path.join(esp, "EFI/SurfaceOS")
    os.makedirs(dst, exist_ok=True)
    shutil.copy2(os.path.join(SRC, "refind_x64.efi"), dst)
    for d in ("icons", "theme"):
        if os.path.isdir(os.path.join(SRC, d)):
            shutil.rmtree(os.path.join(dst, d), ignore_errors=True)
            shutil.copytree(os.path.join(SRC, d), os.path.join(dst, d))
    # the installer's own logo as the SurfaceOS tile
    if os.path.exists("/etc/bliss/blissos_logo.png"):
        shutil.copy2("/etc/bliss/blissos_logo.png", os.path.join(dst, "icons/os_surfaceos.png"))
    with open(os.path.join(dst, "refind.conf"), "w") as f:
        f.write(refind_conf(grub, esp))

    dev = esp_device(esp)
    if not dev:
        libcalamares.utils.warning("surfaceos: cannot find the ESP device")
        return
    disk, part = disk_and_part(dev)
    # replace an older SurfaceOS entry, then create ours (efibootmgr -c puts
    # the new entry first in BootOrder)
    for m in re.finditer(r"^Boot([0-9A-F]{4})\*? SurfaceOS", sh(["efibootmgr"]).stdout, re.M):
        sh(["efibootmgr", "-b", m.group(1), "-B"])
    r = sh(["efibootmgr", "-c", "-d", disk, "-p", part, "-L", "SurfaceOS",
             "-l", "\\EFI\\SurfaceOS\\refind_x64.efi"])
    libcalamares.utils.debug(r.stdout)


def quiet_grub(root):
    cfg = os.path.join(root, "boot/grub/grub.cfg")
    if not os.path.exists(cfg):
        return
    s = open(cfg).read()
    s = re.sub(r"(?m)^(\s*)set timeout=\d+", r"\1set timeout=1", s)
    s = re.sub(r"(?m)^(\s*)set timeout_style=\w+", r"\1set timeout_style=hidden", s)
    # "Previous version": the first BlissOS entry again, booting the other
    # A/B slot. After an update that does not start, hold Esc and pick it.
    m = re.search(r"(?ms)^menuentry '[^']*'[^\n]*\{\n.*?androidboot\.slot_suffix=\$SLOT.*?^\}", s)
    if m and "SurfaceOS previous version" not in s:
        entry = m.group(0)
        entry = re.sub(r"^menuentry '[^']*'", "menuentry 'SurfaceOS previous version (other slot)'", entry, 1)
        entry = re.sub(r"\$menuentry_id_option '[^']*'", "$menuentry_id_option 'surfaceos-other-slot'", entry, 1)
        entry = entry.replace("$SLOT", "$OTHER_SLOT")
        s = s.replace(m.group(0), m.group(0) + "\nif [ \"$SLOT\" = \"_b\" ]; then set OTHER_SLOT=_a; else set OTHER_SLOT=_b; fi\nexport OTHER_SLOT\n" + entry, 1)
    open(cfg, "w").write(s)


def run_job():
    root = libcalamares.globalstorage.value("rootMountPoint")
    esp_rel = libcalamares.globalstorage.value("efiSystemPartition")
    if not root or not esp_rel or not os.path.isdir("/sys/firmware/efi"):
        libcalamares.utils.warning("surfaceos: not a UEFI install; leaving GRUB as is")
        return None
    esp = os.path.join(root, esp_rel.lstrip("/"))
    try:
        install_refind(root, esp)
        quiet_grub(root)
    except Exception as e:  # never fail the install over the menu
        libcalamares.utils.warning("surfaceos: boot menu setup failed: %s" % e)
    libcalamares.job.setprogress(1.0)
    return None


def run():
    """Calamares' entry point (called with no arguments)."""
    try:
        return run_job()
    except Exception as e:  # the menu is optional; never fail the install
        libcalamares.utils.warning("surfaceos: %s" % e)
        return None
