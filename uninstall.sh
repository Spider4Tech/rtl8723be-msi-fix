#!/bin/bash
# Remove the patched module and fall back to the in-tree rtl8723be driver.
set -euo pipefail
[ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
PKG=rtl8723be-irqfix; VER=1.0
dkms remove "$PKG/$VER" --all || true
rm -rf "/usr/src/$PKG-$VER"
depmod -a
echo "Removed. Reload the driver or reboot to use the stock module."
