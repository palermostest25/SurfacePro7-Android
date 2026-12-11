#!/usr/bin/env bash
# surface-touch: iptsd (linux-surface touch/pen daemon, Android port by
# android-generic + PickleHik3's Surface Pro 7 fixes), presets, the
# bring-up script and its init services.
source "$REPO_ROOT/scripts/lib/common.sh"
T=$ARTIFACTS/iptsd
[ -x "$T/bin/iptsd" ] && [ -x "$T/bin/iptsd-runner" ] || die "iptsd build missing in $T (run iptsd/build.sh)"
F=$MODULE_DIR/files
for b in iptsd iptsd-runner iptsd-check-device iptsd-dump; do
	[ -f "$T/bin/$b" ] && bin "$T/bin/$b"
done
op mkdir "$VENDOR/etc/ipts" 0755 0 0 -
for p in "$T"/etc/ipts/*.conf; do op put "$p" "$VENDOR/etc/ipts/$(basename "$p")" 0644 0 0 -; done
bin "$F/sp7-touch"
rc "$F/surfaceos-touch.rc"
