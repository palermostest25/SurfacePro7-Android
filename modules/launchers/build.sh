#!/usr/bin/env bash
# launchers: Lawnchair (Pixel-style, highly themable) next to BlissOS'
# Launcher3 QuickStep. Both are home apps; the user picks one in Surface
# Center on first start (sp7ctl launcher lawnchair|launcher3).
#
# Lawnchair is installed as a privileged system app so it can also take over
# the recents screen / gesture animations (the QuickSwitch method: a
# runtime-toggleable overlay for config_recentsComponentName). That part is
# off by default: Lawnchair nightlies trail new Android releases, and a
# broken recents provider breaks gesture navigation. Launcher3 keeps
# providing recents, which works with any home app.
source "$REPO_ROOT/scripts/lib/common.sh"
need aapt2
APK=$(gh_release_asset "$LAWNCHAIR_REPO" "$LAWNCHAIR_TAG" "$LAWNCHAIR_ASSET_GLOB" "$DL/lawnchair")
W=$STAGE/launchers; rm -rf "$W"; mkdir -p "$W"

pkg=$(aapt2 dump packagename "$APK")
[ -n "$pkg" ] || die "cannot read the package name of $APK"
info "Lawnchair: $(basename "$APK") ($pkg)"

# priv-app + the privileged permissions it asks for (the image enforces
# privapp permissions: a missing grant would stop the boot)
mkdir -p "$W/Lawnchair"
cp "$APK" "$W/Lawnchair/Lawnchair.apk"
op tree "$W/Lawnchair" "$PRODUCT/priv-app/Lawnchair" 0 0 system_file
{
	echo '<?xml version="1.0" encoding="utf-8"?>'
	echo '<!-- generated from the APK by modules/launchers/build.sh -->'
	echo '<permissions>'
	echo "    <privapp-permissions package=\"$pkg\">"
	aapt2 dump permissions "$APK" | sed -n "s/^uses-permission: name='\([^']*\)'.*/\1/p" | sort -u |
		sed 's|.*|        <permission name="&"/>|'
	echo '    </privapp-permissions>'
	echo '</permissions>'
} > "$W/privapp-permissions-lawnchair.xml"
op put "$W/privapp-permissions-lawnchair.xml" "$PRODUCT/etc/permissions/privapp-permissions-lawnchair.xml" 0644 0 0 system_file

# Recents overlay (disabled until "sp7ctl launcher lawnchair --recents").
# targetSdk 28 + preinstalled = may overlay a non-<overlayable> framework
# resource (IdmapManager.enforceOverlayable).
O=$W/overlay; mkdir -p "$O/res/values"
cat > "$O/AndroidManifest.xml" <<XML
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="io.surfaceos.overlay.recents.lawnchair">
    <uses-sdk android:minSdkVersion="28" android:targetSdkVersion="28"/>
    <overlay android:targetPackage="android" android:isStatic="false" android:priority="100"/>
    <application android:hasCode="false" android:label="Lawnchair recents"/>
</manifest>
XML
cat > "$O/res/values/config.xml" <<XML
<resources>
    <string name="config_recentsComponentName" translatable="false">$pkg/com.android.quickstep.RecentsActivity</string>
</resources>
XML
build_overlay "$O" "$W/LawnchairRecentsOverlay.apk"
op put "$W/LawnchairRecentsOverlay.apk" "$PRODUCT/overlay/LawnchairRecentsOverlay.apk" 0644 0 0 system_file

l3=$SYSTEM_EXT/priv-app/Launcher3QuickStep/Launcher3QuickStep.apk
img_get "$l3" "$W/l3.apk" || die "BlissOS Launcher3QuickStep not found at $l3"
img_prop $VENDOR_PROP ro.surfaceos.launcher3_pkg "$(aapt2 dump packagename "$W/l3.apk")"
img_prop $VENDOR_PROP ro.surfaceos.lawnchair_pkg "$pkg"
img_prop $VENDOR_PROP ro.surfaceos.default_launcher "${DEFAULT_LAUNCHER:-lawnchair}"
hook 40-launcher "$MODULE_DIR/files/40-launcher.sh"
