# launchers boot hook: make the default launcher the home app once, on the
# first boot of a fresh install (the user changes it in Surface Center).
[ "$1" = bootcomplete ] || return 0
m=/data/vendor/surfaceos/launcher_set
[ -e $m ] && return 0
mkdir -p /data/vendor/surfaceos
l=$(getprop persist.sys.sp7.launcher)
/vendor/bin/sp7ctl launcher "${l:-$(getprop ro.surfaceos.default_launcher)}" > /dev/null 2>&1 && touch $m
