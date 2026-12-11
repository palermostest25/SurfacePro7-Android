#!/usr/bin/env bash
# updater: over-the-air updates from this repository's releases.
#  - Surface Center app (checks daily, shows progress, restarts)
#  - our key replaces BlissLabs' as the one update_engine trusts, so only
#    payloads signed by this project's OTA_SIGNING_KEY install
#  - the actual download/verify/install is sp7d (in _base) + update_engine
#    into the inactive A/B slot; a failed boot of the new slot falls back
source "$REPO_ROOT/scripts/lib/common.sh"
need zip openssl
W=$STAGE/updater; rm -rf "$W"; mkdir -p "$W/SurfaceCenter"

APK=$ARTIFACTS/apps/SurfaceCenter.apk
[ -s "$APK" ] || "$REPO_ROOT/app/SurfaceCenter/build.sh" "$APK"
cp "$APK" "$W/SurfaceCenter/SurfaceCenter.apk"
op tree "$W/SurfaceCenter" "$PRODUCT/app/SurfaceCenter" 0 0 system_file

# Trust: otacerts.zip (recovery / non-A/B) and the update_engine public key.
cp "$SIGN_CERT" "$W/surfaceos.x509.pem"
( cd "$W" && zip -q -X otacerts.zip surfaceos.x509.pem )
op put "$W/otacerts.zip" "$SYS/etc/security/otacerts.zip" - - - -
openssl x509 -in "$SIGN_CERT" -pubkey -noout > "$W/update-payload-key.pub.pem"
op mkdir "$SYS/etc/update_engine" 0755 0 0 -
op put "$W/update-payload-key.pub.pem" "$SYS/etc/update_engine/update-payload-key.pub.pem" 0644 0 0 -
