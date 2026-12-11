#!/usr/bin/env bash
# _base: the foundation every other module builds on (always applied first).
#  - /vendor/etc/init.sh: BlissOS' init.sh sources it; it runs the boot hooks
#    in /vendor/etc/surfaceos/hooks.d
#  - sp7ctl (control tool), sp7-power (power/sleep), sp7d (root helper for
#    the Surface Center app) and their init services
#  - ro.surfaceos.* properties: version, update feed, defaults
source "$REPO_ROOT/scripts/lib/common.sh"
F=$MODULE_DIR/files

if img_exists "$VENDOR/etc/init.sh"; then
	mkdir -p "$STAGE"; img_get "$VENDOR/etc/init.sh" "$STAGE/old-init.sh"
	grep -q SP7_HOOKS "$STAGE/old-init.sh" ||
		die "the base image already has /vendor/etc/init.sh; the hook dispatcher needs a merge"
fi
op mkdir "$VENDOR/etc/surfaceos/hooks.d" 0755 0 0 -
op put "$F/init.sh" "$VENDOR/etc/init.sh" 0644 0 0 -
bin "$F/sp7ctl"
bin "$F/sp7-power"
bin "$F/sp7d"
rc "$F/surfaceos.rc"

img_prop $VENDOR_PROP ro.surfaceos.version "$RELEASE_TAG"
img_prop $VENDOR_PROP ro.surfaceos.base "$BLISS_FILE"
img_prop $VENDOR_PROP ro.surfaceos.ota_url "${OTA_FEED_URL%.json}.txt"
img_prop $VENDOR_PROP ro.surfaceos.default_linger_min "$DEFAULT_LINGER_MIN"
img_prop $VENDOR_PROP ro.surfaceos.default_pl1_ac_w "$DEFAULT_PL1_AC_W"
img_prop $VENDOR_PROP ro.surfaceos.default_pl1_bat_w "$DEFAULT_PL1_BAT_W"
img_prop $VENDOR_PROP ro.surfaceos.default_epp_ac "$DEFAULT_EPP_AC"
img_prop $VENDOR_PROP ro.surfaceos.default_epp_bat "$DEFAULT_EPP_BAT"
