#!/usr/bin/env bash
# debloat: remove the apps in remove.list (globs allowed in the last path
# element). Missing paths are reported, not fatal: upstream renames apps.
source "$REPO_ROOT/scripts/lib/common.sh"
sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$MODULE_DIR/remove.list" | while read -r p; do
	[ -n "$p" ] || continue
	dir=$SYS/$(dirname "$p"); pat=$(basename "$p")
	hits=$(img_ls "$dir" 2>/dev/null | sed 's|/$||' | while read -r n; do if [[ "$n" == $pat ]]; then echo "$n"; fi; done)
	if [ -z "$hits" ]; then warn "debloat: $p not in the image"; continue; fi
	for n in $hits; do op rm "$dir/$n"; info "remove $dir/$n"; done
done
