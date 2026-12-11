# SurfaceOS vendor hooks.
#
# BlissOS' /system/etc/init.sh sources /vendor/etc/init.sh (this file) and
# then calls post_init (at post-fs) and post_bootcomplete (once
# sys.boot_completed=1). We run every hook in /vendor/etc/surfaceos/hooks.d
# in name order with the stage as $1. Hooks are sourced into init.sh's shell
# (root, u:r:init:s0), so they see $PRODUCT, $BOARD, $VENDOR, set_property...
# They must be quick and must never call exit.

SP7_HOOKS=/vendor/etc/surfaceos/hooks.d

sp7_log() { echo "surfaceos: $*" > /dev/kmsg 2>/dev/null; }

sp7_prop() { # sp7_prop NAME DEFAULT -> value of persist.sys.sp7.NAME or DEFAULT
	local v
	v=$(getprop "persist.sys.sp7.$1")
	echo "${v:-$2}"
}

sp7_is_surface() {
	case "$VENDOR" in Microsoft*) return 0 ;; esac
	return 1
}

sp7_run_hooks() {
	local h
	for h in $SP7_HOOKS/*.sh; do
		[ -f "$h" ] || continue
		sp7_log "$1: ${h##*/}"
		. "$h" "$1"
	done
}

post_init() { sp7_run_hooks init; }
post_bootcomplete() { sp7_run_hooks bootcomplete; }
