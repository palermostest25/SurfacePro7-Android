# SurfaceOS: Android for the Surface Pro 7

SurfaceOS is **BlissOS 20 (Android 17)** made to feel like a debloated
Samsung or Pixel tablet on the **Surface Pro 7** (and, untested, the
**Surface Laptop 3**). It comes with Google apps, a choice of Pixel-style
launcher, working touch and pen, a power setup built around *instant wake*,
a touch-friendly boot menu next to Windows, and over-the-air updates.

It is built automatically. A GitHub Action watches BlissOS, GApps and
Lawnchair every day. When any of them changes, it rebuilds the ISO and the
update, and the tablet offers the update in **Surface Center**.

> **Status: experimental.** The build pipeline runs end to end in CI, but
> this exact image has **not been tested on a Surface yet**. Read
> [Known issues](#known-issues) first, and keep Windows installed.

---

## Contents

- [What you get](#what-you-get)
- [Install](#install)
- [Boot menu and Windows](#boot-menu-and-windows)
- [Updates](#updates)
- [Surface Center and `sp7ctl`](#surface-center-and-sp7ctl)
- [Power, heat and instant wake](#power-heat-and-instant-wake)
- [Known issues](#known-issues)
- [How it is built](#how-it-is-built)
- [Credits and licences](#credits-and-licences)

## What you get

| | |
|---|---|
| **Base** | Newest official BlissOS 20.x *vanilla* build (Android 17), found automatically |
| **Google** | Play Store, Play services and the Google setup wizard (BlissOS' MindTheGapps). Chrome, Gmail, Photos, Messages and the rest install from Play on first start, so they update themselves. |
| **Home screen** | **Lawnchair** (Pixel-style: at-a-glance, icon packs, themed icons) or **Launcher3** (BlissOS, with the desktop taskbar). You pick in Surface Center. |
| **Touch + pen** | IPTS touch driver, iptsd, and the Surface Pro 7 tuning and suspend fixes from PickleHik3's build |
| **Instant wake** | Stays awake for 10 minutes after the screen turns off (you can change this), then sleeps in S0ix with Wi-Fi still connected |
| **Cooler** | Hardware video decoding, a power limit by power source, the linux-surface thermald profile, and runtime power management for every PCI device |
| **Wi-Fi** | Stays connected through sleep; Wi-Fi country set from your language; watchdog after resume; no debug logging |
| **Debloated** | Duplicate apps removed (browser, gallery, music, calendar, SMS, dialer, ...) in favour of the Google ones. The list is in [`modules/debloat/remove.list`](modules/debloat/remove.list). |
| **Boot menu** | rEFInd with big icons that works with touch: *SurfaceOS* or *Windows*. Or use the Windows boot menu instead. |
| **Updates** | Signed A/B updates, installed in the background into the other slot. The previous version stays there and can be started from the boot menu. |

## Install

You need:
- a USB stick of 8 GB or more (USB-C, or USB-A with an adapter);
- the **Type Cover**, or a USB keyboard and mouse, for the installer. Touch
  only works once SurfaceOS itself is running;
- free space for Android: either an empty partition (shrink Windows in
  *Disk Management*), or room on an existing partition, because BlissOS can
  install into a folder.

1. **Download** the newest release from
   [Releases](../../releases). The ISO is split into parts, because GitHub
   limits files to 2 GB. Put all the parts in one folder and join them:
   - Windows: `copy /b SurfaceOS-….iso.part00+SurfaceOS-….iso.part01 SurfaceOS.iso`
   - Linux or macOS: `cat SurfaceOS-….iso.part* > SurfaceOS.iso`

   The release notes list the SHA-256 checksum of the joined ISO.
2. **Write** it to the USB stick with [Rufus](https://rufus.ie) (choose *DD
   image* mode when it asks) or copy it onto a [Ventoy](https://ventoy.net) stick.
3. **Prepare Windows.**
   - If BitLocker or *Device encryption* is on, suspend it: *Settings →
     Privacy & security → Device encryption*, or *Manage BitLocker →
     Suspend protection*. Have your recovery key ready
     (account.microsoft.com/devices/recoverykey).
   - Turn off *Fast startup*: *Control Panel → Power Options → Choose
     what the power buttons do*.
4. **Turn off Secure Boot.** Shut down. Hold **Volume Up** and press
   **Power** to open the Surface UEFI. Go to *Security → Change
   configuration* and choose *None*. While you are there, put *USB Storage*
   first under *Boot configuration*.
5. **Boot the stick**: hold **Volume Down** and press **Power**. In the menu,
   pick **Install SurfaceOS** (to run it from the stick first, pick **Try**).
6. Tap **Install SurfaceOS** on the desktop. On the **Partitions** page:
   - Tap the **Free Space** row, then **Create**: File System **ext4**,
     Mount Point **/**, and the maximum size.
   - Tap the small **FAT32** partition (about 100 MiB, the EFI partition),
     then **Edit**: Content **Keep** (don't format it), Mount Point
     **/boot/efi**.
   - Leave the Windows (NTFS) partitions alone. Press **Next** and keep the
     defaults to the end. The last step installs the boot menu.
7. If the installer doesn't open, open **Menu → QTerminal** and run
   `QT_SCALE_FACTOR=1 aaropa-calamares grub`.
8. Restart and choose **SurfaceOS**. On first start, Google setup runs, then
   a notification asks you to open **Surface Center**, where you choose
   your home screen.

The boot menu can show both systems, so you can leave Secure Boot off
permanently. Windows still starts normally.

## Boot menu and Windows

After installation the tablet starts **rEFInd**: two big tiles, **SurfaceOS**
and **Windows**. You can tap them; volume keys and the keyboard also work.
After 5 seconds it starts SurfaceOS.

- **Windows** starts through its own firmware entry (UEFI *BootNext*), not by
  rEFInd loading it. BitLocker sees a normal Windows start, so it doesn't
  ask for the recovery key.
- **SurfaceOS** hands over to BlissOS' GRUB. GRUB chooses the A/B slot and
  has recovery and debug modes; its menu is hidden, so hold **Esc** to see it.
- From Android: **Surface Center → Restart into Windows**, or
  `su -c sp7ctl reboot-windows`.
- From Windows: run `windows/Install-Restart-To-SurfaceOS.ps1` once (as
  administrator). It adds a **Restart to SurfaceOS** shortcut.

**Prefer the Windows boot menu?** Run
`windows/Add-SurfaceOS-To-Windows-Boot-Menu.ps1` as administrator. It adds
SurfaceOS to the Windows Boot Manager (the blue menu, which also works with
touch) and puts Windows first. `Remove-SurfaceOS-From-Windows-Boot-Menu.ps1`
undoes it. From Android, `sp7ctl bootmenu refind|grub|windows` chooses
which menu the firmware starts first.

## Updates

Open **Surface Center**. *System update* checks this repository's release
feed. Surface Center also checks once a day and shows a notification when
an update is out. Tap **Download and install**:

1. The update is downloaded in parts, checking each part's checksum.
2. `update_engine` (Android's own A/B updater) writes it into the inactive
   slot. You can keep using the tablet while this happens.
3. Tap **Restart now**. The previous version stays in the other slot. If
   the new one doesn't start, hold **Esc** while it boots and choose
   **SurfaceOS previous version (other slot)**.

Updates are signed with this project's key, and the tablet refuses anything
else. Installs made with a non-A/B BlissOS installer have no second slot.
They have to be installed once from a SurfaceOS ISO; after that, updates
work.

From a shell: `su -c sp7ctl update-apply /path/payload.bin payload_properties.txt`.

## Surface Center and `sp7ctl`

Surface Center is the settings app for everything SurfaceOS adds: updates,
home screen, instant wake, the performance profile (*Cool*, *Balanced*,
*Performance*), the Wi-Fi region, and restarting into Windows.

The same things are available from a root shell (`adb shell`, then `su`):

```
sp7ctl status                       what is active (PL1, EPP, sleep, touch, Wi-Fi)
sp7ctl linger 10                    instant-wake window in minutes (0 = off, -1 = never sleep)
sp7ctl profile cool|balanced|performance
sp7ctl pl1 15 12                    sustained CPU power limit, AC / battery, watts
sp7ctl epp 153 204                  intel_pstate energy/performance preference, AC / battery
sp7ctl wifi-country AU              Wi-Fi regulatory country
sp7ctl wifi-reset                   reload the Wi-Fi driver
sp7ctl touch-restart                restart the touch daemon
sp7ctl launcher lawnchair [--recents] | launcher3
sp7ctl reboot-windows               restart into Windows once
sp7ctl bootmenu refind|grub|windows which boot menu starts first
```

Settings are `persist.sys.sp7.*` properties, so they survive updates.

## Power, heat and instant wake

**Instant wake.** Surface Pro 7 firmware only offers *s2idle* (Modern
Standby); there is no S3 suspend. Waking from s2idle on Linux takes about a
second, but Wi-Fi often reconnects and touch sometimes needs a restart.
SurfaceOS uses a hybrid approach:

1. When the screen turns off, `sp7-power` holds a kernel wakelock that
   times out after `linger_min` minutes (10 by default). During that time
   the tablet is simply idle with the screen off, so waking it is instant.
2. When the wakelock expires, Android's normal autosuspend puts it into
   s2idle (S0ix). Wi-Fi stays associated through sleep
   (`wowlan_triggers=disconnect`), so the tablet is online again within a
   second of waking.
3. On wake, the power limits are applied again. If Wi-Fi was connected
   before sleep and isn't 20 seconds after wake, the driver is reloaded.

Idle with the screen off costs more than s2idle. Choose a shorter window
in Surface Center if battery life on standby matters more to you.

**Heat.** The i3 and i5 Surface Pro 7 have no fan. The original BlissOS
build runs hot mainly because:
- thermald (in `--adaptive` mode) raises PL1 to 200 W, so the CPU keeps
  boosting;
- video is decoded in software (about 4× the CPU of hardware decoding);
- idle PCI devices never power down.

SurfaceOS fixes each of these:

| Setting | Default | Why |
|---|---|---|
| PL1 (sustained package power) | 15 W on AC, 12 W on battery | Windows sustains about 9–15 W. The value is written again after thermald starts. |
| EPP | 153 on AC, 204 on battery | The Windows *Balanced* values for this CPU |
| Thermal trip | 65 °C package, cooled via RAPL first | linux-surface's Surface Pro 7 thermald profile |
| Video | c2.ffmpeg with VA-API (hardware) | 1080p H.264: 214 % → 55 % CPU (PickleHik3's measurement) |
| Runtime PM + ASPM powersupersave | on | Idle 4.23 W → 3.66 W (PickleHik3's measurement) |
| GPU minimum frequency | 550 MHz | Removes UI jank at no measurable idle cost |

**Wi-Fi (Intel AX201).**
- It stays associated through sleep.
- The regulatory country is set. Without it, the card stays in the "world"
  domain, where 5 GHz DFS channels are passive-scan only and some routers
  are found late or not at all.
- The driver is never unloaded when Wi-Fi is switched off.
- BlissOS starts `wpa_supplicant` with debug logging (`-dd`); SurfaceOS
  removes it.

## Known issues

- **Untested on hardware.** Every part has a source, and the numbers in the
  power table come from someone else's measurements, but this combination
  has not been booted on a Surface yet. Please open an issue with
  `sp7ctl status` and `dmesg` if something is off.
- **Cameras don't work.** BlissOS 20 has no IPU4P driver. PickleHik3's
  18.8 build has experimental camera support that has not been ported.
- **Ambient light sensor** (TCS3430): no driver in this kernel, so
  automatic brightness is off.
- **Touch modules are built outside the kernel tree** against the stock
  kernel's configuration, with Ubuntu's clang instead of Android's. The
  build refuses to finish unless every module's vermagic matches the stock
  kernel. Configuration drift is written to the build log
  (`config-drift.txt`).
- **Lawnchair as the recents provider** is opt-in and experimental.
  Lawnchair nightly builds trail new Android releases. By default Launcher3
  provides recents, which works with either home app.
- **Play Integrity:** the device is uncertified. To sign in, register its
  Google Services Framework ID at google.com/android/uncertified. Apps that
  require strong integrity (some banking apps) won't work.
- **SELinux is permissive**, as in BlissOS' own builds. SurfaceOS' services
  run as root in the `su` domain.
- Windows scripts parse `bcdedit` output and expect an **English** Windows.

## How it is built

The build is **image-based**: nothing is compiled from Android source on
GitHub. [`scripts/build.sh`](scripts/build.sh) runs these steps:

1. **Resolves** the newest BlissOS build from BlissOS' own OTA feed, plus
   the newest GApps and Lawnchair ([`scripts/resolve-upstream.sh`](scripts/resolve-upstream.sh)).
2. **Downloads** the ISO, unpacks `system.efs`, and edits the ext4
   `system.img` in place with `debugfs` ([`scripts/imgedit.py`](scripts/imgedit.py)).
   No root, loop devices or mounts are needed. Every file gets the correct
   owner, mode and SELinux label.
3. **Builds** what is missing:
   - the touch kernel modules, against the stock kernel's config and
     version ([`kernel/build-modules.sh`](kernel/build-modules.sh));
   - iptsd, with the NDK ([`iptsd/build.sh`](iptsd/build.sh));
   - the Surface Center app, without Gradle ([`app/SurfaceCenter`](app/SurfaceCenter)).
4. **Applies the modules** listed in [`config/modules.conf`](config/modules.conf).
   Each module is a folder under [`modules/`](modules) with a `build.sh`;
   the comment at the top of each says what it changes and why.
5. **Writes** a new ISO with `xorriso`, keeping BlissOS' own boot setup, and
   a signed A/B OTA payload ([`scripts/make_ota.py`](scripts/make_ota.py)),
   which is checked with [`verify_payload.py`](scripts/ota/verify_payload.py).
6. **Publishes** a release and updates the `ota` branch, which the tablets
   read.

The whole build is configured in [`config/build.conf`](config/build.conf):
which BlissOS build, GApps and Lawnchair to use (or `auto`), the source
pins, and the defaults such as PL1, EPP, instant-wake minutes and density.

**Build locally** (Ubuntu 24.04, about 25 GB free):
```
sudo apt install xorriso squashfs-tools cpio e2fsprogs kmod zip unzip protobuf-compiler \
  python3-protobuf python3-cryptography clang lld llvm bc bison flex libelf-dev libssl-dev
# erofs-utils 1.8 or newer, the Android SDK (build-tools, a platform) and the NDK
scripts/build.sh --work /big/disk/work
```

**Add a module:**
1. Create `modules/<name>/build.sh`. Use the helpers in
   [`scripts/lib/common.sh`](scripts/lib/common.sh): `op put|tree|rm|mkdir`
   for files, `img_prop` for build properties, `hook` for boot scripts,
   `rc` for init services and `bin` for executables.
2. Add the module's name to `config/modules.conf`.

**Release key (once).** Run `scripts/make-keys.sh`. It creates the key and
the certificate `config/keys/surfaceos.x509.pem`, and stores the private key
as the `OTA_SIGNING_KEY` repository secret. **Back up the private key.**
Without it, existing installs can't be updated and need one reinstall.
Builds without the secret still produce an ISO, but no OTA.

**Building BlissOS from source** (optional; needs a self-hosted runner with
about 64 GB RAM and 500 GB of disk): use
[`source-build/build.sh`](source-build/build.sh) or the *Build from source*
workflow. It runs `repo sync` of BlissOS, applies
`source-build/patches/*`, builds the ISO, and then applies the same modules.

## Credits and licences

SurfaceOS is glue and configuration around other people's work:

- **[BlissOS / BlissLabs](https://blissos.org)**: the Android base, its
  installer, and the zenith kernel. iptsd Android port:
  [android-generic/iptsd](https://github.com/android-generic/iptsd).
- **[PickleHik3/bliss-sp7-releases](https://github.com/PickleHik3/bliss-sp7-releases)**:
  the BlissOS 18.8 Surface Pro 7 build. The IPTS and iptsd patches in
  `kernel/patches/ipts` and `iptsd/patches` are theirs, and so are the
  power measurements and many of the findings this build is based on.
- **[linux-surface](https://github.com/linux-surface)**:
  [intel-precise-touch](https://github.com/linux-surface/intel-precise-touch)
  (GPL-2.0), [iptsd](https://github.com/linux-surface/iptsd) (GPL-2.0), the
  mei-me iTouch patch and the thermald profile.
- **[quo/ithc-linux](https://github.com/quo/ithc-linux)** (GPL-2.0).
- **[MindTheGapps](https://gitlab.com/MindTheGapps)**, as packaged by
  [BlissOS](https://github.com/BlissOS/vendor_gapps).
- **[Lawnchair](https://github.com/LawnchairLauncher/lawnchair)** (GPL-3.0).
- **[rEFInd](https://www.rodsbooks.com/refind/)** by Roderick W. Smith (GPL-3.0).
- `scripts/ota/update_metadata.proto` comes from AOSP (Apache-2.0).
- The boot-menu approach (BootNext, rEFInd touch on Surface) follows work by
  cfwork9601 and nicelifetong.

This repository's own code is GPL-3.0 (see [LICENSE](LICENSE)). Android,
Google apps and the other components keep their own licences. Microsoft,
Surface and Windows are trademarks of Microsoft; SurfaceOS is not affiliated
with Microsoft, Google or BlissLabs.
