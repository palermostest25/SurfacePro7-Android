#!/usr/bin/env bash
# boot-menu: how the tablet starts.
#
# Installed system (UEFI):
#   rEFInd ("SurfaceOS" firmware entry, first in BootOrder) - big icons, works
#   with the touchscreen - offers SurfaceOS and Windows. SurfaceOS chains to
#   BlissOS' GRUB (A/B slots, recovery), whose own menu is hidden (hold Esc).
#   Windows starts through its firmware entry (BootNext), which BitLocker
#   treats like a normal boot. Set up by a Calamares job ("surfaceos") that
#   runs after BlissOS' own bootloader step.
# Windows Boot Manager instead: windows/Add-SurfaceOS-To-Boot-Menu.ps1.
# From Android: sp7ctl reboot-windows / sp7ctl bootmenu ...
#
# ISO: larger GRUB menu and a "Windows" entry when Windows is found.
#
# No change to install.sfs itself: the initrd sources <ISO>/scripts/*, and
# our script layers files from <ISO>/surfaceos/install over the installer's
# writable overlay.
source "$REPO_ROOT/scripts/lib/common.sh"
need unsquashfs cpio unzip
F=$MODULE_DIR/files
W=$STAGE/boot-menu; rm -rf "$W"; mkdir -p "$W"

# 1. our setup_install() must match BlissOS' (see files/iso/9-surfaceos)
( cd "$W" && gzip -dc "$ISO_DIR/initrd.img" | cpio -id --quiet '*scripts/1-install' )
inst=$(find "$W" -path '*scripts/1-install' -type f | head -1)
[ -n "$inst" ] || die "initrd has no scripts/1-install (BlissOS changed its installer hook)"
expect=bc0898f52dd16a5524bd9b9a32a5bc6fa36611879e662166eb54d1b57ecd417d
got=$(sha256sum "$inst" | cut -d' ' -f1)
[ "$got" = "$expect" ] || die "BlissOS changed initrd scripts/1-install ($got); review modules/boot-menu/files/iso/9-surfaceos and update the hash"
mkdir -p "$ISO_ADD/scripts"
install -m644 "$F/iso/9-surfaceos" "$ISO_ADD/scripts/9-surfaceos"

# 2. installer overlay: <ISO>/surfaceos/install/ is copied over the installer root
IO=$ISO_ADD/surfaceos/install
mkdir -p "$IO/usr/lib/x86_64-linux-gnu/calamares/modules" "$IO/etc/calamares" "$IO/usr/share/surfaceos"
cp -r "$F/calamares/surfaceos" "$IO/usr/lib/x86_64-linux-gnu/calamares/modules/"
unsquashfs -cat "$INSTALL_SFS" etc/calamares/settings.conf > "$W/settings.conf"
grep -q '^  - boot-postcfg$' "$W/settings.conf" || die "Calamares settings.conf has no boot-postcfg step"
sed -i 's/^  - boot-postcfg$/  - boot-postcfg\n  - surfaceos/' "$W/settings.conf"
install -m644 "$W/settings.conf" "$IO/etc/calamares/settings.conf"

# Installer launcher: no "which bootloader" question. SurfaceOS' boot menu
# sits on top of BlissOS' GRUB, so GRUB is the only right answer.
unsquashfs -cat "$INSTALL_SFS" usr/bin/aaropa-calamares > "$W/aaropa-calamares"
grep -q '^if ! arg_bootloader "\$1"; then$' "$W/aaropa-calamares" || die "aaropa-calamares changed upstream; review the bootloader prompt patch"
sed -i 's/^if ! arg_bootloader "\$1"; then$/if ! arg_bootloader "${1:-grub}"; then/' "$W/aaropa-calamares"
install -Dm755 "$W/aaropa-calamares" "$IO/usr/bin/aaropa-calamares"
for f in root/Desktop/calamares.desktop root/.jwmrc; do
	unsquashfs -cat "$INSTALL_SFS" "$f" > "$W/${f##*/}"
	sed -i "s/Install BlissOS/Install $PRODUCT_NAME/" "$W/${f##*/}"
	install -Dm644 "$W/${f##*/}" "$IO/$f"
done

# rEFInd binaries + icons + a theme
zip=$DL/refind-bin-$REFIND_VERSION.zip
fetch "$REFIND_URL" "$zip"
unzip -q -o "$zip" -d "$W"
R=$W/refind-bin-$REFIND_VERSION/refind
mkdir -p "$IO/usr/share/surfaceos/refind"
cp "$R/refind_x64.efi" "$IO/usr/share/surfaceos/refind/"
cp -r "$R/icons" "$IO/usr/share/surfaceos/refind/icons"
python3 -I "$F/make-refind-theme.py" "$IO/usr/share/surfaceos/refind/theme"
cp "$W/refind-bin-$REFIND_VERSION/LICENSE.txt" "$IO/usr/share/surfaceos/refind/LICENSE.txt" 2>/dev/null || true

# 3. ISO GRUB: bigger menu, SurfaceOS names, Windows entry
G=$ISO_ADD/boot/grub; mkdir -p "$G/themes"
cp -r "$ISO_DIR/boot/grub/themes/blissos-white-1080p" "$G/themes/"
T=$G/themes/blissos-white-1080p/theme.txt
sed -i \
	-e 's/item_font = "Unifont Regular 16"/item_font = "Unifont Regular 32"/' \
	-e 's/icon_width = 32/icon_width = 64/; s/icon_height = 32/icon_height = 64/' \
	-e 's/item_height = 36/item_height = 80/; s/item_spacing = 10/item_spacing = 16/' \
	-e 's/left = 30%/left = 20%/; s/width = 40%/width = 60%/; s/height = 40%/height = 50%/' \
	-e 's/font = "Unifont Regular 16"/font = "Unifont Regular 24"/' "$T"
grep -q 'Unifont Regular 32' "$T" || warn "GRUB theme layout changed upstream; menu not enlarged"

cp "$ISO_DIR/boot/grub/grub.cfg" "$W/grub.cfg"
python3 -I - "$W/grub.cfg" "$PRODUCT_NAME" "${BLISS_VERSION:-}" <<'PY'
import sys
p, name, ver = sys.argv[1:]
s = open(p).read()
s = s.replace('set TITLE="BlissOS', 'set TITLE="%s' % name, 1)
win = '''
# SurfaceOS: start Windows if it is installed on this machine
if is_efi; then
	if search --no-floppy --file --set=winesp /EFI/Microsoft/Boot/bootmgfw.efi; then
		menuentry --class windows --class os "Windows" {
			chainloader ($winesp)/EFI/Microsoft/Boot/bootmgfw.efi
		}
	fi
fi
'''
anchor = 'add_entry Install "INSTALL=install.sfs"'
if anchor not in s:
    sys.exit("grub.cfg: install entry not found")
s = s.replace(anchor, anchor + "\n" + win, 1)
s = s.replace("set timeout=30", "set timeout=15", 1)
# Hand the kernel the panel's native mode instead of the menu's 1024x768:
# the installer desktop runs on that framebuffer (no i915 there), and at
# 1024x768 it was stretched and blurry. Android switches to i915 anyway.
if "set gfxpayload=keep" not in s:
    sys.exit("grub.cfg: gfxpayload=keep not found")
s = s.replace("set gfxpayload=keep", "set gfxpayload=2736x1824,2256x1504,auto", 1)
open(p, "w").write(s)
PY
install -m644 "$W/grub.cfg" "$G/grub.cfg"
info "ISO menu: $(grep -c menuentry "$G/grub.cfg") extra entries; rEFInd $REFIND_VERSION staged"
