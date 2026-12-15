#!/bin/bash
# Install the patched rtl8723be module through DKMS for the running kernel.
set -euo pipefail
[ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
PKG=rtl8723be-irqfix; VER=1.0
here=$(cd "$(dirname "$0")" && pwd)
k=$(uname -r)

if ! command -v dkms >/dev/null || ! command -v gcc >/dev/null || ! command -v make >/dev/null || [ ! -e /lib/modules/$k/build ]; then
  echo "Installing build dependencies (dkms, gcc, make, kernel headers)..."
  if   command -v apt-get >/dev/null; then apt-get install -y dkms gcc make "linux-headers-$k"
  elif command -v dnf     >/dev/null; then dnf install -y dkms gcc make "kernel-devel-$k"
  elif command -v pacman  >/dev/null; then pacman -S --needed --noconfirm dkms gcc make linux-headers
  else echo "Install dkms, gcc, make and the headers of $k, then re-run." >&2; exit 1; fi
fi

if dkms status "$PKG/$VER" 2>/dev/null | grep -q "$PKG"; then dkms remove "$PKG/$VER" --all || true; fi
rm -rf "/usr/src/$PKG-$VER"
cp -r "$here/dkms/$PKG-$VER" "/usr/src/$PKG-$VER"
dkms add "$PKG/$VER"
dkms build "$PKG/$VER" -k "$k"
dkms install "$PKG/$VER" -k "$k" --force

echo
echo "Module installed: $(modinfo -F filename rtl8723be)"
echo "Reload it now with:  sudo modprobe -r rtl8723be && sudo modprobe rtl8723be   (or reboot)"
