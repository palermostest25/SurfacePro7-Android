#!/usr/bin/env bash
# surface-wifi: Intel AX201 reliability.
#  - wowlan_triggers=disconnect: the firmware keeps the association through
#    s2idle, so Wi-Fi is up the moment the screen is (no deauth/reconnect)
#  - wpa_supplicant without -dd: BlissOS starts it with debug logging, which
#    costs CPU and wakeups on every scan
#  - regulatory country from the locale (see files/sp7-wifi)
#  - driver kept loaded; the resume watchdog lives in sp7-power (_base)
source "$REPO_ROOT/scripts/lib/common.sh"
F=$MODULE_DIR/files
W=$STAGE; mkdir -p "$W"

img_get "$VENDOR/etc/wifi/wpa_supplicant_overlay.conf" "$W/overlay.conf"
grep -q '^wowlan_triggers=' "$W/overlay.conf" || printf '\nwowlan_triggers=disconnect\n' >> "$W/overlay.conf"
sed -i '/^$/d' "$W/overlay.conf"
op put "$W/overlay.conf" "$VENDOR/etc/wifi/wpa_supplicant_overlay.conf" - - - -

DEVRC=/init.bliss_x86_64_tablet.rc
img_get "$DEVRC" "$W/device.rc"
if grep -q 'wpa_supplicant -dd' "$W/device.rc"; then
	sed -i 's|/vendor/bin/hw/wpa_supplicant -dd |/vendor/bin/hw/wpa_supplicant |' "$W/device.rc"
	op put "$W/device.rc" "$DEVRC" - - - -
else
	warn "wpa_supplicant -dd not found in $DEVRC (upstream changed?)"
fi

bin "$F/sp7-wifi"
rc "$F/surfaceos-wifi.rc"
