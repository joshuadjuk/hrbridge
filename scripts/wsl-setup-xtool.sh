#!/usr/bin/env bash
# Setup xtool di WSL Ubuntu 24.04 untuk build & install HRBridge ke iPhone tanpa Mac.
# Prasyarat Windows: WSL2 Ubuntu 24.04, app "Apple Devices", .wslconfig networkingMode=mirrored.
# Jalankan di dalam WSL:  bash scripts/wsl-setup-xtool.sh
# Langkah interaktif (Xcode.xip + login Apple ID) dilakukan oleh `xtool setup` di akhir.
set -euo pipefail

echo "==> Paket sistem (usbmuxd, libimobiledevice, FUSE untuk AppImage, dependency Swift)"
sudo apt-get update
sudo apt-get install -y \
  curl git zip unzip ca-certificates gnupg gnupg2 \
  usbmuxd libimobiledevice-utils libfuse2t64 \
  binutils libc6-dev libcurl4-openssl-dev libedit2 libgcc-13-dev libpython3-dev \
  libsqlite3-0 libstdc++-13-dev libxml2-dev libncurses-dev libz3-dev pkg-config tzdata zlib1g-dev

echo "==> Swift toolchain via swiftly"
# Jalankan dari $HOME supaya swiftly tidak menulis .swift-version ke folder repo.
SWIFTLY_ENV="$HOME/.local/share/swiftly/env.sh"
if [ ! -f "$SWIFTLY_ENV" ]; then
  tmp=$(mktemp -d)
  curl -fsSL "https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz" -o "$tmp/swiftly.tar.gz"
  tar -xzf "$tmp/swiftly.tar.gz" -C "$tmp"
  (cd "$HOME" && "$tmp/swiftly" init --quiet-shell-followup --assume-yes)
fi
# shellcheck disable=SC1090
. "$SWIFTLY_ENV"
# Pastikan proxy `swift` dkk. ter-link ke toolchain default.
(cd "$HOME" && swiftly link >/dev/null 2>&1 || true)
hash -r
swift --version

echo "==> xtool (AppImage terbaru dari GitHub)"
mkdir -p "$HOME/.local/bin"
curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$(uname -m).AppImage" \
  -o "$HOME/.local/bin/xtool"
chmod +x "$HOME/.local/bin/xtool"
grep -q '.local/bin' "$HOME/.bashrc" || echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
export PATH="$HOME/.local/bin:$PATH"
xtool --version || true

echo "==> Relay usbmuxd ke Apple Mobile Device Service Windows (bukan usbipd)"
sudo bash "$(dirname "$0")/wsl-usbmuxd-relay.sh"

cat <<'EOF2'

==> Selesai bagian otomatis. Langkah berikutnya (interaktif, kamu yang isi):
  1. Download Xcode .xip (versi stabil, format .xip, BUKAN .aea) dari
     https://developer.apple.com/download/all/  (login Apple ID gratis).
  2. Jalankan:  xtool setup
     - pilih 1 (Password); Apple ID, password & kode 2FA kamu ketik sendiri
     - beri path ke Xcode .xip, mis. /mnt/c/Users/<kamu>/Downloads/Xcode_27.2.xip
  3. Colok iPhone ke Windows (tap Trust). JANGAN di-attach dengan usbipd.
     Cek:  idevice_id -l      # harus muncul UDID iPhone
  4. cd /mnt/d/ProjectMe/hrbridge && xtool dev
Detail & troubleshooting: docs/06-xtool-wsl.md
EOF2
