#!/usr/bin/env bash
# Build SurfaceOS: take the newest BlissOS ISO, apply the modules, write a new
# ISO and (with a signing key) an A/B OTA update.
#
#   scripts/build.sh [options]
#     --work DIR        scratch space (default ./work; needs ~25 GB)
#     --out DIR         results (default ./out)
#     --artifacts DIR   prebuilt kmod/ iptsd/ apps/ (built here if missing)
#     --only MODULES    comma-separated module list instead of modules.conf
#     --no-iso          skip writing the ISO (OTA only)
#     --no-ota          skip the OTA payload
#
# Environment: OTA_SIGNING_KEY (PEM text) or OTA_KEY (path) - the release key;
# without it the build uses a throwaway key and makes no OTA. GITHUB_TOKEN
# avoids API rate limits. ANDROID_HOME / ANDROID_NDK_ROOT for the SDK/NDK.
source "$(dirname "$0")/lib/common.sh"
source "$REPO_ROOT/config/build.conf"

WORK=$REPO_ROOT/work OUT=$REPO_ROOT/out ARTIFACTS="" ONLY="" DO_ISO=1 DO_OTA=1
while [ $# -gt 0 ]; do
	case "$1" in
	--work) WORK=$2; shift ;;
	--out) OUT=$2; shift ;;
	--artifacts) ARTIFACTS=$2; shift ;;
	--only) ONLY=$2; shift ;;
	--no-iso) DO_ISO=0 ;;
	--no-ota) DO_OTA=0 ;;
	-h|--help) sed -n '2,17p' "$0"; exit 0 ;;
	*) die "unknown option $1" ;;
	esac
	shift
done
WORK=$(realpath -m "$WORK"); OUT=$(realpath -m "$OUT")
ARTIFACTS=$(realpath -m "${ARTIFACTS:-$WORK/artifacts}")
DL=$WORK/dl ISO_DIR=$WORK/iso ISO_ADD=$WORK/iso-add EFS_DIR=$WORK/efs
STAGE_ROOT=$WORK/stage PROPS_DIR=$WORK/props
mkdir -p "$WORK" "$OUT" "$DL" "$ARTIFACTS"
export REPO_ROOT WORK OUT DL ISO_DIR ISO_ADD ARTIFACTS PROPS_DIR
need python3 debugfs e2fsck resize2fs xorriso fsck.erofs mkfs.erofs unsquashfs curl git

# SDK build-tools on PATH (aapt2, d8, zipalign, apksigner)
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}
if [ -d "$sdk/build-tools" ]; then
	PATH=$(ls -d "$sdk"/build-tools/* | sort -V | tail -1):$PATH
	export PATH ANDROID_HOME=$sdk
fi

# ------------------------------------------------------------- 1. inputs ---
group "Resolving upstream"
"$REPO_ROOT/scripts/resolve-upstream.sh" "$OUT"
set -a; source "$OUT/resolved.env"; set +a
export RESOLVED_ENV=$OUT/resolved.env
BUILD_EPOCH=${BUILD_EPOCH:-$(date -u +%s)}
export BUILD_EPOCH
endgroup

# ------------------------------------------------------------- 2. keys -----
group "Signing key"
K=$WORK/keys; mkdir -p "$K"; chmod 700 "$K"
CERT=$REPO_ROOT/config/keys/surfaceos.x509.pem
if [ -n "${OTA_SIGNING_KEY:-}" ]; then
	printf '%s\n' "$OTA_SIGNING_KEY" > "$K/ota.pem"
elif [ -n "${OTA_KEY:-}" ]; then
	cp "$OTA_KEY" "$K/ota.pem"
fi
if [ -s "$K/ota.pem" ]; then
	[ -s "$CERT" ] || die "config/keys/surfaceos.x509.pem missing (scripts/make-keys.sh)"
	a=$(openssl rsa -in "$K/ota.pem" -noout -modulus); b=$(openssl x509 -in "$CERT" -noout -modulus)
	[ "$a" = "$b" ] || die "OTA_SIGNING_KEY does not match config/keys/surfaceos.x509.pem"
	cp "$CERT" "$K/cert.pem"
	info "release key $(openssl x509 -in "$CERT" -noout -fingerprint -sha256 | cut -d= -f2 | cut -c1-23)…"
else
	warn "no OTA_SIGNING_KEY: using a throwaway key; this build cannot be updated over the air"
	openssl req -x509 -newkey rsa:2048 -nodes -days 10950 -subj "/CN=SurfaceOS throwaway" \
		-keyout "$K/ota.pem" -out "$K/cert.pem" 2>/dev/null
	DO_OTA=0
fi
openssl pkcs8 -topk8 -nocrypt -in "$K/ota.pem" -outform DER -out "$K/ota.pk8"
export SIGN_KEY=$K/ota.pk8 SIGN_CERT=$K/cert.pem
endgroup

# ------------------------------------------------------------- 3. base -----
group "BlissOS $BLISS_VERSION ($BLISS_FILE)"
ISO=$DL/$BLISS_FILE.iso
fetch "$BLISS_ISO_URL" "$ISO"
iso_sha=$(sha256sum "$ISO" | cut -d' ' -f1)
info "sha256 $iso_sha"
[ -z "$BLISS_ISO_SHA256" ] || [ "$BLISS_ISO_SHA256" = "$iso_sha" ] || die "ISO checksum mismatch"
VOLID=$(xorriso -indev "$ISO" -pvd_info 2>/dev/null | sed -n 's/^Volume Id *: *//p')
info "volume id $VOLID"
rm -rf "$ISO_DIR" "$ISO_ADD" "$EFS_DIR" "$STAGE_ROOT" "$PROPS_DIR"
mkdir -p "$ISO_DIR" "$ISO_ADD"
xorriso -osirrox on -indev "$ISO" \
	-extract /boot "$ISO_DIR/boot" \
	-extract /kernel "$ISO_DIR/kernel" \
	-extract /initrd.img "$ISO_DIR/initrd.img" \
	-extract /ramdisk-recovery.img "$ISO_DIR/ramdisk-recovery.img" \
	-extract /install.sfs "$WORK/install.sfs" \
	-extract /system.efs "$WORK/system.efs" 2>&1 | grep -v '^xorriso : UPDATE' || true
chmod -R u+w "$ISO_DIR" "$WORK/install.sfs" "$WORK/system.efs"
export INSTALL_SFS=$WORK/install.sfs
fsck.erofs --extract="$EFS_DIR" "$WORK/system.efs"
rm -f "$WORK/system.efs"
SYSTEM_IMG=$EFS_DIR/system.img
[ -s "$SYSTEM_IMG" ] || die "system.img not found in system.efs"
export SYSTEM_IMG
KREL=$(python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" ls /system/lib/modules | sed 's|/$||' | grep -v '^\.' | head -1)
BLISS_SDK=$(debugfs -R "cat /system/build.prop" "$SYSTEM_IMG" 2>/dev/null | sed -n 's/^ro.build.version.sdk=//p')
export KREL BLISS_SDK
info "kernel $KREL, SDK $BLISS_SDK, system.img $(( $(stat -c %s "$SYSTEM_IMG") / 1048576 )) MiB"
endgroup

# ------------------------------------------------------------- 4. builds ---
modules=$( { echo _base; if [ -n "$ONLY" ]; then echo "$ONLY" | tr ',' '\n'; else
	sed -e 's/#.*//' "$REPO_ROOT/config/modules.conf"; fi; } | awk 'NF {print $1}')
has() { echo "$modules" | grep -qx "$1"; }

if has surface-kernel && [ ! -s "$ARTIFACTS/kmod/ipts.ko" ]; then
	group "Building touch kernel modules"
	python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" get \
		"/system/lib/modules/$KREL/kernel/drivers/misc/mei/mei.ko" "$WORK/stock-mei.ko"
	KWORK=$WORK/kbuild "$REPO_ROOT/kernel/build-modules.sh" "$ISO_DIR/kernel" "$WORK/stock-mei.ko" "$ARTIFACTS/kmod"
	endgroup
fi
if has surface-touch && [ ! -x "$ARTIFACTS/iptsd/bin/iptsd" ]; then
	group "Building iptsd"
	IPTSD_WORK=$WORK/iptsd-build "$REPO_ROOT/iptsd/build.sh" "$ARTIFACTS/iptsd"
	endgroup
fi
if has updater && [ ! -s "$ARTIFACTS/apps/SurfaceCenter.apk" ]; then
	group "Building Surface Center"
	mkdir -p "$ARTIFACTS/apps"
	"$REPO_ROOT/app/SurfaceCenter/build.sh" "$ARTIFACTS/apps/SurfaceCenter.apk"
	endgroup
fi

# ------------------------------------------------------------- 5. modules --
export DL KREL BLISS_SDK RELEASE_TAG
for m in $modules; do
	group "Module: $m"
	[ -x "$REPO_ROOT/modules/$m/build.sh" ] || die "modules/$m/build.sh not found"
	OPS=$WORK/ops/$m.ops; mkdir -p "$WORK/ops" "$STAGE_ROOT/$m"; : > "$OPS"
	MODULE_DIR=$REPO_ROOT/modules/$m STAGE=$STAGE_ROOT/$m OPS=$OPS \
		bash "$REPO_ROOT/modules/$m/build.sh"
	python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" apply "$OPS"
	endgroup
done

group "Build properties"
OPS=$WORK/ops/zz-props.ops; : > "$OPS"
if [ -f "$PROPS_DIR/.map" ]; then
	while IFS=$'\t' read -r host path; do
		printf 'put %q %q - - - -\n' "$host" "$path" >> "$OPS"
		info "$path"
	done < "$PROPS_DIR/.map"
	python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" apply "$OPS"
fi
endgroup

group "Checking system.img"
e2fsck -fn "$SYSTEM_IMG" >/dev/null 2>"$WORK/e2fsck.log" || { cat "$WORK/e2fsck.log"; die "system.img has errors"; }
size_mb=$(( $(stat -c %s "$SYSTEM_IMG") / 1048576 ))
[ "$size_mb" -le "$SYSTEM_IMG_MAX_MB" ] || die "system.img is $size_mb MiB (limit $SYSTEM_IMG_MAX_MB)"
info "system.img $size_mb MiB, $(( $(python3 -I "$REPO_ROOT/scripts/imgedit.py" "$SYSTEM_IMG" free) / 1048576 )) MiB free"
endgroup

NAME=$PRODUCT_NAME-$RELEASE_TAG
mkdir -p "$OUT/release"

# ------------------------------------------------------------- 6. OTA ------
if [ $DO_OTA = 1 ]; then
	group "OTA payload"
	P=$WORK/ota; rm -rf "$P"; mkdir -p "$P"
	python3 -I "$REPO_ROOT/scripts/make_ota.py" --key "$K/ota.pem" --out "$P/payload.bin" \
		--timestamp "$BUILD_EPOCH" --spl "${BLISS_SPL:-}" \
		--part "initrd=$ISO_DIR/initrd.img" \
		--part "kernel=$ISO_DIR/kernel" \
		--part "ramdisk-recovery=$ISO_DIR/ramdisk-recovery.img" \
		--part "system=$SYSTEM_IMG:ext4:postinstall"
	python3 -I "$REPO_ROOT/scripts/ota/verify_payload.py" "$P/payload.bin" \
		"initrd=$ISO_DIR/initrd.img" "kernel=$ISO_DIR/kernel" \
		"ramdisk-recovery=$ISO_DIR/ramdisk-recovery.img" "system=$SYSTEM_IMG"
	psize=$(stat -c %s "$P/payload.bin")
	psha=$(sha256sum "$P/payload.bin" | cut -d' ' -f1)
	split -b "$SPLIT_SIZE" -d -a 2 "$P/payload.bin" "$OUT/release/$NAME.payload.part"
	rm -f "$P/payload.bin"
	base_url="https://github.com/$GITHUB_REPO/releases/download/$RELEASE_TAG"
	{
		echo "# SurfaceOS update feed (read by sp7d on the device)"
		echo "version=$RELEASE_TAG"
		echo "datetime=$BUILD_EPOCH"
		echo "base=$BLISS_FILE"
		echo "notes_url=https://github.com/$GITHUB_REPO/releases/tag/$RELEASE_TAG"
		echo "payload_size=$psize"
		echo "payload_sha256=$psha"
		sed 's/^/header_/' "$P/payload_properties.txt"
		for f in "$OUT/release/$NAME.payload.part"*; do
			echo "part=$base_url/$(basename "$f") $(stat -c %s "$f") $(sha256sum "$f" | cut -d' ' -f1)"
		done
	} > "$OUT/ota.txt"
	python3 -I - "$OUT/ota.txt" "$OUT/ota.json" <<'PY'
import json, sys
kv, parts, headers = {}, [], {}
for l in open(sys.argv[1]):
    l = l.strip()
    if not l or l.startswith("#"):
        continue
    k, v = l.split("=", 1)
    if k == "part":
        u, s, h = v.split()
        parts.append({"url": u, "size": int(s), "sha256": h})
    elif k.startswith("header_"):
        headers[k[7:]] = v
    else:
        kv[k] = v
# LineageOS Updater-style entry plus what sp7d needs
json.dump({"response": [{
    "datetime": int(kv["datetime"]), "version": kv["version"], "filename": kv["version"] + ".payload",
    "size": int(kv["payload_size"]), "sha256": kv["payload_sha256"], "parts": parts,
    "payload_properties": headers, "url": kv["notes_url"], "romtype": "release"}]},
    open(sys.argv[2], "w"), indent=2)
PY
	info "payload $(( psize / 1048576 )) MiB in $(ls "$OUT/release/$NAME.payload.part"* | wc -l) part(s)"
	endgroup
fi

# ------------------------------------------------------------- 7. ISO ------
if [ $DO_ISO = 1 ]; then
	group "system.efs"
	mkfs.erofs -zzstd,level=3 -C 262144 --all-root -T "$BUILD_EPOCH" "$WORK/system.efs" "$EFS_DIR" >/dev/null
	info "system.efs $(( $(stat -c %s "$WORK/system.efs") / 1048576 )) MiB"
	rm -rf "$EFS_DIR"
	endgroup

	group "ISO"
	maps=()
	for p in "$ISO_ADD"/*; do maps+=(-map "$p" "/$(basename "$p")"); done
	cp "$REPO_ROOT/README.md" "$WORK/README.txt" 2>/dev/null && maps+=(-map "$WORK/README.txt" /SURFACEOS-README.txt)
	rm -f "$OUT/$NAME.iso"
	# Same boot setup as BlissOS' grub-mkrescue ISO (BIOS El Torito + UEFI
	# efi.img + hybrid MBR/GPT), minus the Mac HFS+ hybrid: "-boot_image any
	# replay" would copy the old GPT, whose entries overlap once files move.
	xorriso -indev "$ISO" -outdev "$OUT/$NAME.iso" \
		-volid "$VOLID" \
		-boot_image any discard \
		-boot_image grub grub2_mbr=--interval:imported_iso:0s-15s:zero_mbrpt,zero_gpt,zero_apm:"$ISO" \
		-boot_image any partition_table=on -boot_image any partition_cyl_align=off \
		-boot_image any partition_offset=0 -boot_image any cat_path=/boot.catalog \
		-boot_image grub bin_path=/boot/grub/i386-pc/eltorito.img -boot_image any platform_id=0x00 \
		-boot_image any emul_type=no_emulation -boot_image any load_size=2048 \
		-boot_image any boot_info_table=on -boot_image grub grub2_boot_info=on \
		-boot_image any next \
		-boot_image any efi_path=/efi.img -boot_image any platform_id=0xef \
		-boot_image any emul_type=no_emulation -boot_image any efi_boot_part=--efi-boot-image \
		-map "$WORK/system.efs" /system.efs \
		"${maps[@]}" -end 2>&1 | grep -vE '^xorriso : UPDATE|^$' | tail -5
	rm -f "$WORK/system.efs"
	( cd "$OUT" && sha256sum "$NAME.iso" > "$NAME.iso.sha256" )
	isz=$(stat -c %s "$OUT/$NAME.iso")
	info "$NAME.iso $(( isz / 1048576 )) MiB"
	if [ "$isz" -gt 2000000000 ]; then
		split -b "$SPLIT_SIZE" -d -a 2 "$OUT/$NAME.iso" "$OUT/release/$NAME.iso.part"
	else
		cp "$OUT/$NAME.iso" "$OUT/release/"
	fi
	cp "$OUT/$NAME.iso.sha256" "$OUT/release/"
	endgroup
fi

# ------------------------------------------------------------- 8. notes ----
{
	echo "RELEASE_TAG=$RELEASE_TAG"
	echo "NAME=$NAME"
} > "$OUT/build.env"
python3 -I "$REPO_ROOT/scripts/release-notes.py" "$OUT" > "$OUT/release-notes.md"
log "Done: $OUT"
ls -la "$OUT/release"
