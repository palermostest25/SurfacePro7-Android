#!/usr/bin/env bash
# Build Surface Center without Gradle: javac -> d8 -> aapt2 -> zipalign/apksigner.
# Usage: app/SurfaceCenter/build.sh OUT.apk   (needs ANDROID_HOME, SIGN_KEY, SIGN_CERT)
source "$(dirname "$0")/../../scripts/lib/common.sh"
OUT=$(realpath -m "$1")
A=$REPO_ROOT/app/SurfaceCenter
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
JAR=$(android_jar)
BT=$(ls -d "${ANDROID_HOME:-/usr/local/lib/android/sdk}"/build-tools/* | sort -V | tail -1)
export PATH=$BT:$PATH
need javac aapt2 d8

mkdir -p "$W/classes" "$W/dex"
# java.* from the JDK, android.* from android.jar; d8 turns it into dex
javac -source 17 -target 17 -nowarn -encoding UTF-8 -Xlint:-options -classpath "$JAR" \
	-d "$W/classes" $(find "$A/src" -name '*.java')
ls "$W"/classes/io/surfaceos/center/MainActivity.class >/dev/null || die "javac failed"
d8 --release --min-api 33 --lib "$JAR" --output "$W/dex" $(find "$W/classes" -name '*.class')
aapt2 compile --dir "$A/res" -o "$W/res.zip"
aapt2 link -I "$JAR" --manifest "$A/AndroidManifest.xml" \
	--version-code "$(date -u +%y%m%d%H)" --version-name "${RELEASE_TAG:-dev}" \
	-o "$W/unsigned.apk" "$W/res.zip"
( cd "$W/dex" && zip -q -j "$W/unsigned.apk" classes.dex )
sign_apk "$W/unsigned.apk" "$OUT"
log "Surface Center: $OUT"
