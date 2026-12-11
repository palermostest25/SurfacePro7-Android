# Source patches

Only used by `source-build/build.sh`. Put patches in a directory named after
the project path in the BlissOS tree; they are applied with `git am -3` after
`repo sync`, e.g.

    patches/kernel/x86_64/0001-mei-me-Add-Icelake-device-ID-for-iTouch.patch
    patches/device/generic/common/0001-....patch

The image-based build (`scripts/build.sh`) does not need any of this: it
adds the touch drivers as modules and changes everything else in the
finished image.
