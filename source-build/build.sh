#!/usr/bin/env bash
# Build BlissOS itself from source, then turn it into SurfaceOS with the
# same modules as the normal build. For a big self-hosted machine:
# BlissOS asks for 64 GB RAM and ~500 GB of disk; a 16-core box needs
# several hours for the first build.
#
#   source-build/build.sh SRCDIR [scripts/build.sh options...]
#
# Patches: source-build/patches/<project path>/*.patch are applied with
# "git am" to the matching project after sync (e.g.
# patches/kernel/x86_64/0001-....patch). Use it for changes that cannot be
# made to the finished image.
set -euo pipefail
. "$(dirname "$0")/../scripts/lib/common.sh"
SRC=$(realpath -m "${1:?usage: source-build/build.sh SRCDIR}"); shift
MANIFEST_URL=${BLISS_MANIFEST_URL:-https://github.com/BlissOS/platform_manifest.git}
MANIFEST_BRANCH=${BLISS_MANIFEST_BRANCH:-xylobium-x86}
VARIANT=${BLISS_BUILD_VARIANT:-vanilla}
need repo git
mkdir -p "$SRC"; cd "$SRC"

group "repo sync ($MANIFEST_BRANCH)"
[ -d .repo ] || repo init -u "$MANIFEST_URL" -b "$MANIFEST_BRANCH" --git-lfs
repo sync -c --force-sync --no-tags --no-clone-bundle -j"${SYNC_JOBS:-8}" --optimized-fetch --prune
endgroup

group "Patches"
P=$REPO_ROOT/source-build/patches
find "$P" -name '*.patch' -printf '%h\n' 2>/dev/null | sort -u | while read -r d; do
	proj=${d#"$P"/}
	info "$proj"
	git -C "$SRC/$proj" -c user.name=build -c user.email=build@localhost am -3 "$d"/*.patch
done
endgroup

group "BlissOS build ($VARIANT)"
export BLISS_BUILD_VARIANT=$VARIANT
set +u
. build/envsetup.sh
lunch bliss_x86_64_tablet-userdebug
make -j"$(nproc)" iso_img
set -u
iso=$(ls -t out/target/product/x86_64_tablet/*.iso | head -1)
endgroup
log "BlissOS ISO: $iso"

BLISS_LOCAL_ISO=$iso "$REPO_ROOT/scripts/build.sh" "$@"
