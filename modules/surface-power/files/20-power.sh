# surface-power boot hook (sourced by /vendor/etc/init.sh; $1 = init|bootcomplete)
[ "$1" = init ] || return 0
sp7_is_surface || return 0
# Decode video in hardware: c2.ffmpeg with VA-API (iHD). BlissOS ships the
# codec2 ffmpeg service disabled (rank 4294967295); software decode of 1080p
# H.264 costs ~4x the CPU (PickleHik3 measured 214% -> 55%, HEVC 4K 326% ->
# 66%), which is most of the heat when watching video. The ffmpeg audio
# decoders stay off: listing them aborts mediaserver.
if [ "$(getprop persist.sys.sp7.hw_video)" != 0 ]; then
	setprop debug.ffmpeg-codec2.rank 0
	setprop debug.ffmpeg-codec2.rank.audio 4294967295
	setprop debug.ffmpeg-codec2.rank.video 0
fi
