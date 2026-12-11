#!/usr/bin/env bash
# surface-power: thermald config, hardware video decode. The power/sleep
# logic itself (PL1, EPP, runtime PM, hybrid sleep) is sp7-power in _base.
source "$REPO_ROOT/scripts/lib/common.sh"
F=$MODULE_DIR/files
op mkdir "$VENDOR/etc/thermal-daemon" 0755 0 0 -
op put "$F/thermal-conf.xml" "$VENDOR/etc/thermal-daemon/thermal-conf.xml" 0644 0 0 -
op put "$F/thermal-cpu-cdev-order.xml" "$VENDOR/etc/thermal-daemon/thermal-cpu-cdev-order.xml" 0644 0 0 -
hook 20-power "$F/20-power.sh"
