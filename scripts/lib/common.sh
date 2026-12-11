# shellcheck shell=bash
# Helpers shared by the build scripts and the modules.

set -euo pipefail

REPO_ROOT=${REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}
export REPO_ROOT

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
info() { printf '    %s\n' "$*" >&2; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; [ -n "${GITHUB_ACTIONS:-}" ] && echo "::warning::$*" >&2 || true; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; [ -n "${GITHUB_ACTIONS:-}" ] && echo "::error::$*" >&2 || true; exit 1; }

# GitHub Actions log groups (no-ops locally)
group()    { if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::group::$*"; else log "$*"; fi; }
endgroup() { if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::endgroup::"; fi; }

need() { for c in "$@"; do command -v "$c" >/dev/null 2>&1 || die "missing tool: $c"; done; }

# fetch URL OUT  - download with retries (follows SourceForge redirects)
fetch() {
	local url=$1 out=$2
	[ -s "$out" ] && { info "cached: $out"; return 0; }
	mkdir -p "$(dirname "$out")"
	info "downloading $url"
	curl -fL --no-progress-meter --retry 5 --retry-delay 10 --retry-all-errors --connect-timeout 30 \
		-o "$out.part" "$url"
	mv "$out.part" "$out"
}

# gh_release_asset OWNER/REPO TAG GLOB OUTDIR  -> prints downloaded path
# TAG may be "latest" (newest non-draft release, pre-releases included).
gh_release_asset() {
	local repo=$1 tag=$2 glob=$3 outdir=$4 api name url
	mkdir -p "$outdir"
	if [ "$tag" = latest ]; then
		api="https://api.github.com/repos/$repo/releases?per_page=10"
		json=$(gh_api "$api" | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin) if not x["draft"]]; print(json.dumps(r[0]))')
	else
		json=$(gh_api "https://api.github.com/repos/$repo/releases/tags/$tag")
	fi
	read -r name url < <(printf '%s' "$json" | python3 -c '
import fnmatch, json, sys
r = json.load(sys.stdin); g = sys.argv[1]
for a in r["assets"]:
    if fnmatch.fnmatch(a["name"], g):
        print(a["name"], a["browser_download_url"]); break
else:
    sys.exit("no asset matching %s in %s" % (g, r["tag_name"]))' "$glob")
	fetch "$url" "$outdir/$name"
	echo "$outdir/$name"
}

gh_api() {
	local auth=()
	[ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
	curl -fsSL --retry 3 "${auth[@]}" -H "Accept: application/vnd.github+json" "$1"
}

# ---------------------------------------------------------------- modules ---
# Inside a module these are available:
#   op ARGS...            append one operation to the module's ops file
#                         (see scripts/imgedit.py for the op list)
#   img_get PATH OUT      copy a file out of the system image
#   img_exists PATH       test for a path in the system image
#   prop_set FILE K V     set/replace K=V in a build.prop style file
#   rc_append FILE        append stdin to a host file
op() {
	local out="" a
	for a in "$@"; do out+="$(printf '%q' "$a") "; done
	echo "${out% }" >> "$OPS"
}
img_get()    { python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" get "$1" "$2"; }
img_exists() { python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" exists "$1"; }
img_ls()     { python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" ls "$1"; }

prop_set() {
	local file=$1 key=$2 val=$3
	if grep -q "^${key}=" "$file"; then
		python3 -I - "$file" "$key" "$val" <<'EOF'
import sys
f, k, v = sys.argv[1:]
lines = open(f).read().split("\n")
lines = [(k + "=" + v) if l.startswith(k + "=") else l for l in lines]
open(f, "w").write("\n".join(lines))
EOF
	else
		[ -s "$file" ] && [ "$(tail -c1 "$file")" != "" ] && echo >> "$file"
		echo "${key}=${val}" >> "$file"
	fi
}

# Image paths. BlissOS keeps vendor/product/system_ext inside system.img:
#   /system            -> image root /system
#   /vendor            -> /system/vendor
#   /product           -> /system/product
#   /system_ext        -> /system/system_ext
SYS=/system
VENDOR=/system/vendor
PRODUCT=/system/product
SYSTEM_EXT=/system/system_ext

# Build properties: modules call  img_prop IMAGE_PROP_FILE KEY VALUE.
# Each prop file is pulled from the image once, edited on the host by every
# module that needs it, and written back once by scripts/build.sh at the end.
img_prop() {
	local path=$1 host
	host="$PROPS_DIR/$(printf '%s' "$path" | tr / _)"
	if [ ! -f "$host" ]; then
		mkdir -p "$PROPS_DIR"
		img_get "$path" "$host"
		printf '%s\t%s\n' "$host" "$path" >> "$PROPS_DIR/.map"
	fi
	prop_set "$host" "$2" "$3"
}
SYSTEM_PROP=/system/build.prop
VENDOR_PROP=/system/vendor/build.prop
PRODUCT_PROP=/system/product/etc/build.prop

# hook NAME FILE: install a boot hook (sourced by /vendor/etc/init.sh with
# "init" at post-fs or "bootcomplete" at sys.boot_completed; keep it fast,
# background jobs are killed when the hook returns: use an rc service).
hook() { op put "$2" "$VENDOR/etc/surfaceos/hooks.d/$1.sh" 0644 0 0 -; }
# rc FILE: install an init rc file into /vendor/etc/init
rc() { op put "$1" "$VENDOR/etc/init/$(basename "$1")" 0644 0 0 -; }
# bin FILE [NAME]: install an executable into /vendor/bin
bin() { op put "$1" "$VENDOR/bin/${2:-$(basename "$1")}" 0755 0 2000 -; }

# ------------------------------------------------------------- Android SDK ---
# android_jar: newest platform android.jar of the installed SDK
android_jar() {
	local sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}} j
	j=$(ls -d "$sdk"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -1)
	[ -n "$j" ] || die "no Android SDK platform found (set ANDROID_HOME)"
	echo "$j"
}
# sign_apk IN OUT: zipalign + v2/v3 sign with the build's signing key
# (SIGN_KEY = PKCS#8 DER, SIGN_CERT = x509 PEM; set up by scripts/build.sh)
sign_apk() {
	need zipalign apksigner
	zipalign -f -p 4 "$1" "$2.aligned"
	apksigner sign --key "$SIGN_KEY" --cert "$SIGN_CERT" --out "$2" "$2.aligned"
	rm -f "$2.aligned" "$2.idsig"
}
# build_overlay DIR OUT.apk: DIR has AndroidManifest.xml and res/
build_overlay() {
	local d=$1 out=$2
	need aapt2
	aapt2 compile --dir "$d/res" -o "$d/res.zip"
	aapt2 link -I "$(android_jar)" --manifest "$d/AndroidManifest.xml" \
		-o "$d/unsigned.apk" "$d/res.zip"
	sign_apk "$d/unsigned.apk" "$out"
}

# Configuration for every script and module (resolved values win over pins)
# shellcheck disable=SC1091
. "$REPO_ROOT/config/build.conf"
if [ -n "${RESOLVED_ENV:-}" ] && [ -f "$RESOLVED_ENV" ]; then . "$RESOLVED_ENV"; fi
