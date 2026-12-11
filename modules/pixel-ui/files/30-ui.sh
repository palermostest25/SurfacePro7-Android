# pixel-ui boot hook (sourced by /vendor/etc/init.sh; $1 = init|bootcomplete)
case "$1" in
init)
	# Screen density by model, unless DPI= was given on the kernel command
	# line. The values give a Pixel Tablet / Galaxy Tab class layout:
	# SP7 2736x1824 @320 -> 1368x912 dp.
	if [ -z "$(getprop ro.sf.lcd_density)" ]; then
		case "$(cat /sys/class/dmi/id/product_name 2>/dev/null)" in
		"Surface Pro 7"*) d=$(getprop ro.surfaceos.density_sp7) ;;
		"Surface Laptop 3"*) d=$(getprop ro.surfaceos.density_sl3) ;;
		*) d="" ;;
		esac
		[ -n "$d" ] && setprop ro.sf.lcd_density "$d"
	fi
	;;
bootcomplete)
	# First boot of a fresh install only: tablet defaults the user can change.
	m=/data/vendor/surfaceos/ui_defaults
	[ -e $m ] && return 0
	mkdir -p /data/vendor/surfaceos
	cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.gestural > /dev/null 2>&1
	settings put system status_bar_show_battery_percent 1
	settings put secure doze_always_on 0
	# keep the screen on a bit longer than the 30 s phone default
	settings put system screen_off_timeout 120000
	touch $m
	;;
esac
