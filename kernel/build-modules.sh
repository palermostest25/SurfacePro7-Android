#!/usr/bin/env bash
# Build the Surface touch drivers as out-of-tree modules that load into the
# *stock* BlissOS kernel:
#
#   ipts.ko    Intel Precise Touch (Surface Pro 4-7, Surface Laptop 1-3, Book 1-3)
#              + the Surface Pro 7 suspend/resume fixes from PickleHik3's build
#   ithc.ko    Intel Touch Host Controller (Surface Pro 7+, Laptop 4+, ...)
#   mei-me.ko  stock mei-me plus the Ice Lake iTouch PCI ID (8086:34E4), without
#              which the Surface Pro 7 touch controller never shows up
#
# Why not ship a whole linux-surface kernel? BlissOS' zenith kernel already
# carries the mainline Surface platform drivers (SAM, battery, buttons,
# platform profile, hotplug) and is the kernel BlissOS is tested with. Only the
# touch path is missing, and three modules are far less to go wrong than a
# kernel swap. The kernel tree here is only configured (modules_prepare), not
# built, so this takes minutes.
#
# The stock kernel has no MODVERSIONS, no module signing and no RANDSTRUCT,
# so modules built from the same source and .config are ABI compatible. The
# script refuses to finish unless every module's vermagic equals the stock
# one.
#
# Usage: kernel/build-modules.sh STOCK_KERNEL_IMAGE STOCK_MODULE.ko OUTDIR
set -euo pipefail
. "$(dirname "$0")/../scripts/lib/common.sh"
. "$REPO_ROOT/config/build.conf"
[ -f "${RESOLVED_ENV:-/nonexistent}" ] && . "$RESOLVED_ENV"

STOCK_KERNEL=$(realpath "$1")
STOCK_KO=$(realpath "$2")
OUT=$(realpath -m "$3")
W=${KWORK:-$OUT/.work}
mkdir -p "$OUT" "$W"
need git make clang ld.lld modinfo

vermagic=$(modinfo -F vermagic "$STOCK_KO")
KREL=${vermagic%% *}
log "Stock kernel release: $KREL  (vermagic: $vermagic)"

# ------------------------------------------------------------ kernel tree ---
KSRC=$W/kernel
if [ ! -d "$KSRC/.git" ]; then
	group "Fetching $KERNEL_REPO ($KERNEL_BRANCH ${KERNEL_SHA:-})"
	git init -q "$KSRC"
	git -C "$KSRC" remote add origin "$KERNEL_REPO"
	git -C "$KSRC" fetch -q --depth 1 origin "${KERNEL_SHA:-refs/heads/$KERNEL_BRANCH}"
	git -C "$KSRC" checkout -q FETCH_HEAD
	# KernelSU is a submodule that drivers/Kconfig sources
	if [ -f "$KSRC/.gitmodules" ]; then
		git -C "$KSRC" submodule update -q --init --depth 1 --recommend-shallow
	fi
	endgroup
fi
src_ver=$(make -s -C "$KSRC" kernelversion)
[ "${KREL%%-*}" = "$src_ver" ] ||
	die "kernel source is $src_ver but the ISO kernel is $KREL; set KERNEL_BRANCH in config/build.conf"

group "Configuring the kernel tree with the stock .config"
"$KSRC/scripts/extract-ikconfig" "$STOCK_KERNEL" > "$W/stock.config" ||
	die "the stock kernel has no embedded config (IKCONFIG)"
cp "$W/stock.config" "$KSRC/.config"
# Pin the release string to the stock one (setlocalversion would otherwise
# depend on git tags and the shallow clone).
printf '#!/bin/sh\necho "%s"\n' "$KREL" > "$KSRC/scripts/setlocalversion"
KMAKE=(make -C "$KSRC" LLVM=1 -j"$(nproc)")
"${KMAKE[@]}" olddefconfig >/dev/null
# What changed because our compiler differs from Android's clang? (Logged
# for the record; e.g. CONFIG_RUST drops out without a matching rustc.)
diff <(grep '^CONFIG_' "$W/stock.config" | sort) <(grep '^CONFIG_' "$KSRC/.config" | sort) |
	grep '^[<>]' | grep -vE 'CC_VERSION_TEXT|CLANG_VERSION|LLD_VERSION|AS_VERSION|RUSTC|BINDGEN|PAHOLE' |
	tee "$OUT/config-drift.txt" || true
"${KMAKE[@]}" modules_prepare >/dev/null
[ "$(cat "$KSRC/include/config/kernel.release")" = "$KREL" ] || die "kernel.release mismatch"
endgroup

build_ext() { # dir
	"${KMAKE[@]}" M="$1" KBUILD_MODPOST_WARN=1 modules 2>&1 | tail -n 25
}

# ---------------------------------------------------------------- mei-me ---
group "Building mei-me with the Ice Lake iTouch ID"
rm -rf "$W/mei" && cp -r "$KSRC/drivers/misc/mei" "$W/mei"
(cd "$W/mei" && patch -p4 --no-backup-if-mismatch < "$REPO_ROOT/kernel/patches/mei/0001-mei-me-Add-Icelake-device-ID-for-iTouch.patch")
grep -q 34E4 "$W/mei/hw-me-regs.h" || die "mei patch did not apply"
build_ext "$W/mei"
install -m644 "$W/mei/mei-me.ko" "$OUT/mei-me.ko"
endgroup

# ------------------------------------------------------------------ ipts ---
group "Building ipts ($IPTS_REF)"
if [ ! -d "$W/ipts/.git" ]; then
	git clone -q "$IPTS_REPO" "$W/ipts"
	git -C "$W/ipts" checkout -q "$IPTS_REF"
	git -C "$W/ipts" -c user.name=build -c user.email=build@localhost am -q \
		"$REPO_ROOT"/kernel/patches/ipts/*.patch
fi
"${KMAKE[@]}" M="$W/ipts/src" CONFIG_HID_IPTS=m KBUILD_MODPOST_WARN=1 modules 2>&1 | tail -n 25
install -m644 "$W/ipts/src/ipts.ko" "$OUT/ipts.ko"
endgroup

# ------------------------------------------------------------------ ithc ---
group "Building ithc ($ITHC_REF)"
if [ ! -d "$W/ithc/.git" ]; then
	git clone -q "$ITHC_REPO" "$W/ithc"
	git -C "$W/ithc" checkout -q "$ITHC_REF"
fi
if [ -f "$W/ithc/src/Makefile" ] || [ -f "$W/ithc/src/Kbuild" ]; then
	ITHC_DIR=$W/ithc/src
else
	ITHC_DIR=$W/ithc
fi
"${KMAKE[@]}" M="$ITHC_DIR" CONFIG_HID_ITHC=m KBUILD_MODPOST_WARN=1 modules 2>&1 | tail -n 25 || true
if ko=$(find "$W/ithc" -name ithc.ko | head -1) && [ -n "$ko" ]; then
	install -m644 "$ko" "$OUT/ithc.ko"
else
	warn "ithc.ko did not build (only needed for Surface Pro 7+ / Laptop 4 and newer)"
fi
endgroup

# ------------------------------------------------------------- checks ------
log "Checking vermagic"
for ko in "$OUT"/*.ko; do
	vm=$(modinfo -F vermagic "$ko")
	[ "$vm" = "$vermagic" ] || die "$(basename "$ko"): vermagic '$vm' != stock '$vermagic'"
	info "$(basename "$ko"): ok ($(du -k "$ko" | cut -f1) KiB)"
done
modinfo -F alias "$OUT/mei-me.ko" | grep -qi 'd000034E4' || die "mei-me.ko lacks the 34E4 alias"
cat > "$OUT/build-info.txt" <<EOF
kernel_release=$KREL
kernel_source=$KERNEL_REPO@$(git -C "$KSRC" rev-parse HEAD)
ipts=$IPTS_REPO@$IPTS_REF + $(ls "$REPO_ROOT"/kernel/patches/ipts | wc -l) patches
ithc=$ITHC_REPO@$ITHC_REF
compiler=$(clang --version | head -1)
EOF
log "Modules ready in $OUT"
