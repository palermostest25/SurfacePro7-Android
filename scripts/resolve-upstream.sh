#!/usr/bin/env bash
# Work out exactly which upstream inputs this build uses and write them to
# $OUT/resolved.env. Nothing is downloaded except small metadata.
#
#   scripts/resolve-upstream.sh [OUTDIR]
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$REPO_ROOT/config/build.conf"

OUT=${1:-$REPO_ROOT/out}
mkdir -p "$OUT"

log "Resolving BlissOS base"
if [ -n "${BLISS_LOCAL_ISO:-}" ]; then
	# an ISO built from source (source-build/) instead of the official feed
	b_file=$(basename "$BLISS_LOCAL_ISO" .iso)
	b_version=$(echo "$b_file" | sed -n 's/.*-v\([0-9][0-9.]*\)-.*/\1/p'); b_version=${b_version:-local}
	b_datetime=$(stat -c %Y "$BLISS_LOCAL_ISO"); b_sha=local; b_size=0; b_url=""; b_spl=""
	BLISS_ISO_URL="file://$(realpath "$BLISS_LOCAL_ISO")"
else
feed=$(curl -fsSL --retry 3 "$BLISS_FEED_URL")
read -r b_file b_version b_datetime b_sha b_size b_url b_spl < <(printf '%s' "$feed" | python3 -I -c '
import json, sys
want = sys.argv[1]
builds = json.load(sys.stdin)
best = None
for b in builds:
    for f in b["files"]:
        name = f["filename"].rsplit(".", 1)[0]
        if want not in ("auto", name):
            continue
        cand = (b["datetime"], name, b["version"], f)
        if best is None or cand[0] > best[0]:
            best = cand
if not best:
    sys.exit("BlissOS build %r not found in the OTA feed" % want)
dt, name, ver, f = best
print(name, ver, dt, f["sha256"], f["size"], f["url"], f.get("os_patch_level", ""))
' "$BLISS_BUILD")

fi
iso_url=${BLISS_ISO_URL:-"$BLISS_ISO_DIR_URL/$b_file/$b_file.iso/download"}

log "Resolving GApps"
if [ "$GAPPS_TAG" = latest ]; then
	gapps_tag=$(gh_api "https://api.github.com/repos/$GAPPS_REPO/releases?per_page=5" |
		python3 -I -c 'import json,sys; print([r for r in json.load(sys.stdin) if not r["draft"]][0]["tag_name"])')
else
	gapps_tag=$GAPPS_TAG
fi
gapps_asset=$(gh_api "https://api.github.com/repos/$GAPPS_REPO/releases/tags/$gapps_tag" |
	python3 -I -c 'import fnmatch,json,sys; r=json.load(sys.stdin); print(next(a["name"] for a in r["assets"] if fnmatch.fnmatch(a["name"], sys.argv[1])))' "$GAPPS_ASSET_GLOB")

log "Resolving Lawnchair"
lawnchair_asset=$(gh_api "https://api.github.com/repos/$LAWNCHAIR_REPO/releases/tags/$LAWNCHAIR_TAG" |
	python3 -I -c 'import fnmatch,json,sys; r=json.load(sys.stdin); print(next(a["name"] for a in r["assets"] if fnmatch.fnmatch(a["name"], sys.argv[1])))' "$LAWNCHAIR_ASSET_GLOB")

log "Resolving kernel source"
kernel_sha=$(git ls-remote "$KERNEL_REPO" "refs/heads/$KERNEL_BRANCH" | cut -f1)

build_date=${BUILD_DATE:-$(date -u +%Y%m%d.%H%M)}
cat > "$OUT/resolved.env" <<EOF
# Resolved $(date -u +%Y-%m-%dT%H:%M:%SZ)
BLISS_FILE=$b_file
BLISS_VERSION=$b_version
BLISS_DATETIME=$b_datetime
BLISS_OTA_SHA256=$b_sha
BLISS_ISO_URL=$iso_url
BLISS_SPL=$b_spl
GAPPS_TAG_RESOLVED=$gapps_tag
GAPPS_ASSET=$gapps_asset
LAWNCHAIR_ASSET=$lawnchair_asset
KERNEL_SHA=$kernel_sha
BUILD_DATE=$build_date
RELEASE_TAG=v${b_version}-sp7.${build_date}
EOF
cat "$OUT/resolved.env"

# A fingerprint of every input, so CI can tell "nothing changed upstream".
{
	echo "$b_file"; echo "$gapps_asset"; echo "$lawnchair_asset"
	git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || true
} | sha256sum | cut -c1-16 > "$OUT/inputs.fingerprint"
