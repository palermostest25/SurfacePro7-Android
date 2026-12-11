#!/usr/bin/env bash
# branding: build identity + timestamps.
# ro.build.date.utc / ro.system.build.date.utc become this build's time:
# update_engine refuses a payload older than the running system, so every
# SurfaceOS build must be newer than the BlissOS build it is based on and
# than the previous SurfaceOS build.
source "$REPO_ROOT/scripts/lib/common.sh"
now=${BUILD_EPOCH:-$(date -u +%s)}
img_prop $SYSTEM_PROP ro.build.date.utc "$now"
img_prop $SYSTEM_PROP ro.system.build.date.utc "$now"
img_prop $SYSTEM_PROP ro.build.date "$(date -u -d @"$now")"
img_prop $SYSTEM_PROP ro.system.build.date "$(date -u -d @"$now")"
img_prop $SYSTEM_PROP ro.build.display.id "$PRODUCT_NAME $RELEASE_TAG"

# Installer (Calamares) names
if [ -n "${INSTALL_SFS:-}" ]; then
	W=$STAGE/branding; mkdir -p "$W"
	B=etc/calamares/branding/blissos/branding.desc
	unsquashfs -cat "$INSTALL_SFS" "$B" > "$W/branding.desc"
	sed -i -E \
		-e "s/^(\s*productName:\s*).*/\1$PRODUCT_NAME/" \
		-e "s/^(\s*shortProductName:\s*).*/\1$PRODUCT_NAME/" \
		-e "s/^(\s*versionedName:\s*).*/\1$PRODUCT_NAME $RELEASE_TAG/" \
		-e "s/^(\s*shortVersionedName:\s*).*/\1$PRODUCT_NAME/" \
		-e "s/^(\s*version:\s*).*/\1$RELEASE_TAG/" \
		-e "s/^(\s*shortVersion:\s*).*/\1$RELEASE_TAG/" \
		-e "s/^(\s*windowSize:\s*).*/\11100px,760px/" "$W/branding.desc"
	mkdir -p "$ISO_ADD/surfaceos/install/$(dirname $B)"
	install -m644 "$W/branding.desc" "$ISO_ADD/surfaceos/install/$B"
	# slideshow that scales (the stock one is pictures of text, cut off on
	# anything but its own aspect ratio)
	install -m644 "$MODULE_DIR/files/show.qml" "$ISO_ADD/surfaceos/install/$(dirname $B)/show.qml"
fi
