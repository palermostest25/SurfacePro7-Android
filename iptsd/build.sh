#!/usr/bin/env bash
# Build iptsd, iptsd-runner and friends for x86_64 Android with the NDK.
#
#   iptsd/build.sh OUTDIR
#
# Source: android-generic/iptsd (BlissOS' Android port of linux-surface/iptsd)
# plus the Surface Pro 7 fixes from PickleHik3/bliss-sp7-releases
# (iptsd/patches): SP7 preset (045E:099F), steadier single-touch, lifting
# stalled contacts, and a runner that recovers cleanly after resume.
set -euo pipefail
. "$(dirname "$0")/../scripts/lib/common.sh"
. "$REPO_ROOT/config/build.conf"

OUT=$(realpath -m "$1")
W=${IPTSD_WORK:-$OUT/.work}
mkdir -p "$OUT" "$W"

NDK=${ANDROID_NDK_ROOT:-${ANDROID_NDK_LATEST_HOME:-${ANDROID_NDK_HOME:-}}}
[ -n "$NDK" ] && [ -f "$NDK/build/cmake/android.toolchain.cmake" ] ||
	die "Android NDK not found (set ANDROID_NDK_ROOT)"
need git cmake

SRC=$W/iptsd
if [ ! -d "$SRC/.git" ]; then
	group "Fetching iptsd $IPTSD_REF"
	git clone -q "$IPTSD_REPO" "$SRC"
	git -C "$SRC" checkout -q "$IPTSD_REF"
	git -C "$SRC" -c user.name=build -c user.email=build@localhost am -q "$REPO_ROOT"/iptsd/patches/*.patch
	endgroup
fi

group "Compiling (NDK $(basename "$NDK"), API $ANDROID_API)"
cmake -S "$REPO_ROOT/iptsd" -B "$W/build" -G "Unix Makefiles" \
	-DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
	-DANDROID_ABI=x86_64 -DANDROID_PLATFORM="android-$ANDROID_API" \
	-DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release \
	-DIPTSD_SRC="$SRC" >/dev/null
cmake --build "$W/build" -j"$(nproc)"
endgroup

mkdir -p "$OUT/bin" "$OUT/etc/ipts"
for b in iptsd iptsd-runner iptsd-check-device iptsd-dump; do
	"$NDK"/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip -o "$OUT/bin/$b" "$W/build/$b"
done
install -m755 "$SRC/etc/scripts/iptsd-find" "$SRC/etc/scripts/iptsd-find-hidraw" "$OUT/bin/" 2>/dev/null || true
cp "$SRC"/etc/presets/*.conf "$OUT/etc/ipts/"
cp "$SRC/android/iptsd-runner.rc" "$OUT/iptsd-runner.upstream.rc"
echo "iptsd=$IPTSD_REPO@$IPTSD_REF + $(ls "$REPO_ROOT"/iptsd/patches | wc -l) patches" > "$OUT/build-info.txt"
file "$OUT"/bin/* | sed 's|^|    |'
log "iptsd ready in $OUT"
