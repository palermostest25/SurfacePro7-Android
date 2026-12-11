#!/usr/bin/env bash
# pixel-ui: tablet-class density per model and first-boot defaults
# (gesture navigation, battery percentage). Material You theming, the
# taskbar and the Pixel-style launcher come from BlissOS + launchers.
source "$REPO_ROOT/scripts/lib/common.sh"
img_prop $VENDOR_PROP ro.surfaceos.density_sp7 "$DEFAULT_DENSITY_SP7"
img_prop $VENDOR_PROP ro.surfaceos.density_sl3 "$DEFAULT_DENSITY_SL3_13"
hook 30-ui "$MODULE_DIR/files/30-ui.sh"
