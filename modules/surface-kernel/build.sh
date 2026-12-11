#!/usr/bin/env bash
# surface-kernel: out-of-tree modules for the stock BlissOS kernel
#   mei-me.ko  stock driver + the Ice Lake iTouch PCI ID (8086:34E4), so the
#              Surface Pro 7 touch controller binds to MEI
#   ipts.ko    Intel Precise Touch (linux-surface) + PickleHik3's suspend fixes
#   ithc.ko    Intel Touch Host Controller (newer Surface models; optional)
# Built by kernel/build-modules.sh against the exact stock kernel release, so
# vermagic matches and no kernel rebuild is needed. modules.dep/alias are
# edited in place (libmodprobe reads the text files, not the .bin ones).
source "$REPO_ROOT/scripts/lib/common.sh"
need modinfo
K=$ARTIFACTS/kmod
[ -s "$K/ipts.ko" ] && [ -s "$K/mei-me.ko" ] || die "kernel modules missing in $K (run kernel/build-modules.sh)"
MD=$SYS/lib/modules/$KREL
W=$STAGE/kmod; mkdir -p "$W"

stock_vm=$(img_get "$MD/kernel/drivers/misc/mei/mei.ko" "$W/mei.ko" && modinfo -F vermagic "$W/mei.ko")
for ko in "$K"/*.ko; do
	vm=$(modinfo -F vermagic "$ko")
	[ "$vm" = "$stock_vm" ] || die "$(basename "$ko"): vermagic '$vm' != stock '$stock_vm'"
done

img_get "$MD/modules.dep" "$W/modules.dep"
img_get "$MD/modules.alias" "$W/modules.alias"

# mei-me replaces the stock file in place (same path, same deps)
op put "$K/mei-me.ko" "$MD/kernel/drivers/misc/mei/mei-me.ko" - - - -
modinfo -F alias "$K/mei-me.ko" | sed 's/^/alias /; s/$/ mei_me/' > "$W/alias.new"

# new modules go to extra/
op mkdir "$MD/extra" - - - -
for m in ipts ithc; do
	[ -s "$K/$m.ko" ] || { warn "$m.ko not built; skipping"; continue; }
	op put "$K/$m.ko" "$MD/extra/$m.ko" - - - -
	modinfo -F alias "$K/$m.ko" | sed "s/^/alias /; s/\$/ $m/" >> "$W/alias.new"
	deps=$(modinfo -F depends "$K/$m.ko" | tr ',' ' ')
	python3 -I - "$W/modules.dep" "extra/$m.ko" $deps <<'PY'
import sys
dep, path, *names = sys.argv[1:]
lines = [l for l in open(dep).read().splitlines() if l and not l.startswith(path + ":")]
paths = {}
for l in lines:
    p = l.split(":")[0]
    paths[p.rsplit("/", 1)[-1][:-3].replace("-", "_")] = l
def closure(n, out):
    l = paths.get(n.replace("-", "_"))
    if l is None:
        sys.exit("dependency %s not found in modules.dep" % n)
    p, d = l.split(":", 1)
    for x in [p] + d.split():
        if x not in out:
            out.append(x)
out = []
for n in names:
    closure(n, out)
lines.append(path + ": " + " ".join(out) if out else path + ":")
open(dep, "w").write("\n".join(lines) + "\n")
PY
done
# drop aliases we are about to re-add, then append ours
grep -vxF -f "$W/alias.new" "$W/modules.alias" > "$W/modules.alias.out" || true
cat "$W/alias.new" >> "$W/modules.alias.out"
op put "$W/modules.dep" "$MD/modules.dep" - - - -
op put "$W/modules.alias.out" "$MD/modules.alias" - - - -
# stale binary indexes would win over the text files in kmod-based tools
op rm "$MD/modules.dep.bin"
op rm "$MD/modules.alias.bin"
info "$(grep -c . "$W/alias.new") aliases, deps: $(grep '^extra/' "$W/modules.dep" | tr '\n' ' ')"
cp "$K/build-info.txt" "$STAGE/../kmod-build-info.txt" 2>/dev/null || true
