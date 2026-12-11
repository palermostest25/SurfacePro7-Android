#!/usr/bin/env bash
# gapps: Google Play services, Play Store, Google setup, sync adapters.
# Uses BlissOS' own MindTheGapps build for this Android version and installs
# it exactly the way its recovery installer would (same paths, 0644/0755,
# root:root, system_file label), minus the apps listed in GAPPS_SKIP.
# Everything else Google (Chrome, Gmail, Photos, Messages, Files, Calendar,
# Keep, ...) comes from the Play Store on first start, so it stays updatable.
source "$REPO_ROOT/scripts/lib/common.sh"
need unzip
ZIP=$(gh_release_asset "$GAPPS_REPO" "${GAPPS_TAG_RESOLVED:-$GAPPS_TAG}" "$GAPPS_ASSET_GLOB" "$DL/gapps")
W=$STAGE/gapps; rm -rf "$W"; mkdir -p "$W"
unzip -q "$ZIP" -d "$W"

# Same check the MTG installer does
gsdk=$(sed -n 's/^version=//p' "$W/build.prop")
[ "$gsdk" = "$BLISS_SDK" ] || die "GApps are for SDK $gsdk but the base is SDK $BLISS_SDK"

rm -rf "$W/system/addon.d"
# MTG installs every file 0644 (only *.sh executable) and dirs 0755
find "$W/system" -type f -exec chmod 0644 {} +
for app in $GAPPS_SKIP; do
	found=$(find "$W/system" -maxdepth 3 -type d -name "$app")
	[ -n "$found" ] && rm -rf $found && info "skipped $app"
done
# The installer keeps VelvetTitan only on a real Pixel Tablet
rm -rf "$W/system/product/priv-app/VelvetTitan"

for part in product system_ext; do
	[ -d "$W/system/$part" ] || continue
	op tree "$W/system/$part" "$SYS/$part" 0 0 system_file
done

# Bliss vanilla disables setup wizards; with GApps the Google setup flow
# (account, restore from another device) should run, but stay skippable.
img_prop $SYSTEM_PROP ro.setupwizard.mode OPTIONAL
# Optional device fingerprint (MTG's own option, off by default): see
# docs/GAPPS.md before changing GAPPS_FINGERPRINT.
if [ -n "${GAPPS_FINGERPRINT:-}" ] && [ "$GAPPS_FINGERPRINT" != none ]; then
	img_prop $SYSTEM_PROP ro.build.fingerprint "$GAPPS_FINGERPRINT"
fi
info "GApps $(sed -n 's/^version_nice=//p' "$W/build.prop") from $(basename "$ZIP")"
