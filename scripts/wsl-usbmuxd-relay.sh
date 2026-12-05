#!/usr/bin/env bash
# Hubungkan xtool di WSL ke iPhone lewat Apple Mobile Device Service milik Windows
# (bukan usbipd). usbipd-win merusak transfer besar ke iPhone
# ("asyncReadComplete, message was too large (65536 bytes, max = 65535)"), sehingga
# `xtool dev` macet di "Connecting".
#
# Prasyarat di Windows:
#   - App "Apple Devices" (Microsoft Store) atau iTunes terpasang -> service di 127.0.0.1:27015
#   - iPhone TIDAK di-bind/attach ke usbipd
#   - %USERPROFILE%\.wslconfig berisi:  [wsl2]  networkingMode=mirrored   (lalu `wsl --shutdown`)
#
# Jalankan sebagai root:  sudo bash scripts/wsl-usbmuxd-relay.sh
set -euo pipefail

apt-get install -y socat

# Matikan usbmuxd Linux supaya tidak memakai /var/run/usbmuxd.
systemctl disable --now usbmuxd.service 2>/dev/null || true
systemctl mask usbmuxd.service

cat > /etc/systemd/system/usbmuxd-relay.service <<'EOF'
[Unit]
Description=Relay /var/run/usbmuxd ke Apple Mobile Device Service Windows (127.0.0.1:27015)
After=network-online.target

[Service]
ExecStartPre=/bin/rm -f /var/run/usbmuxd
ExecStart=/usr/bin/socat UNIX-LISTEN:/var/run/usbmuxd,fork,mode=0666 TCP:127.0.0.1:27015
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now usbmuxd-relay.service
sleep 1
systemctl --no-pager status usbmuxd-relay.service | head -5
