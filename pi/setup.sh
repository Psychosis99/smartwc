#!/usr/bin/env bash
# SmartWC — Raspberry Pi one-shot setup
# Run ONCE as root from the cloned repo:  sudo bash pi/setup.sh
#
# After this script completes and the Pi reboots, every component
# (AP, DNS, web server, serial relay, SSH) starts automatically on
# every subsequent boot — no further intervention needed.
#
# Supports:  Raspberry Pi OS Bullseye  (dhcpcd as network manager)
#            Raspberry Pi OS Bookworm  (NetworkManager as network manager)
# Hardware:  Raspberry Pi 3 B / B+, built-in wlan0

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AP_IP="192.168.4.1"
SSID="smartwc"
WEB_ROOT="/var/www/smartwc"
APP_DIR="/opt/smartwc"
RELAY_PORT=8765

# ── Colour helpers ────────────────────────────────────────────────────────
log()  { printf '\n\033[1;34m[%s]\033[0m %s\n' "$(date +%T)" "$*"; }
ok()   { printf '  \033[1;32m✓\033[0m %s\n' "$*"; }
info() { printf '  \033[1;33m→\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# ── Preflight checks ──────────────────────────────────────────────────────
[[ $EUID -eq 0 ]]               || die "Run as root:  sudo bash pi/setup.sh"
[[ -f "$REPO_DIR/index.html" ]] || die "index.html not found in $REPO_DIR"
[[ -f "$REPO_DIR/relay.py"   ]] || die "relay.py not found in $REPO_DIR"

# Detect whether this is a Bookworm (NetworkManager) or Bullseye (dhcpcd) system
if systemctl is-active --quiet NetworkManager 2>/dev/null; then
  BACKEND="nm"
  info "Detected Raspberry Pi OS Bookworm (NetworkManager)"
else
  BACKEND="dhcpcd"
  info "Detected Raspberry Pi OS Bullseye (dhcpcd)"
fi

# ─────────────────────────────────────────────────────────────────────────
# 1. Packages
# ─────────────────────────────────────────────────────────────────────────
log "1/9  Installing packages"
apt-get update -qq
apt-get install -y --no-install-recommends \
  hostapd dnsmasq dhcpcd5 rfkill \
  python3-serial python3-websockets \
  nginx \
  openssh-server
ok "Packages installed"

# ─────────────────────────────────────────────────────────────────────────
# 2. SSH — enable it so devices on the AP can connect
# ─────────────────────────────────────────────────────────────────────────
log "2/9  Enabling SSH"
# Raspberry Pi OS disables SSH by default; enable it permanently
systemctl enable ssh 2>/dev/null || systemctl enable sshd 2>/dev/null
systemctl start  ssh 2>/dev/null || systemctl start  sshd 2>/dev/null
ok "SSH enabled (connect at pi@${AP_IP} once AP is up)"

# ─────────────────────────────────────────────────────────────────────────
# 3. Release wlan0 from NetworkManager (Bookworm only)
# ─────────────────────────────────────────────────────────────────────────
log "3/9  Checking NetworkManager"
if [[ "$BACKEND" == "nm" ]]; then
  mkdir -p /etc/NetworkManager/conf.d
  cat > /etc/NetworkManager/conf.d/99-smartwc.conf << 'EOF'
[keyfile]
unmanaged-devices=interface-name:wlan0
EOF
  systemctl reload-or-restart NetworkManager
  ok "wlan0 released from NetworkManager"
else
  ok "Bullseye / dhcpcd — nothing to release"
fi

# ─────────────────────────────────────────────────────────────────────────
# 4. Unblock WiFi; stop anything holding wlan0 in client mode
# ─────────────────────────────────────────────────────────────────────────
log "4/9  Unblocking WiFi"
# Stop dhcpcd before we edit its config
systemctl stop dhcpcd 2>/dev/null || true
rfkill unblock wifi 2>/dev/null   || true
# Kill any interface-specific wpa_supplicant (client mode) for wlan0
systemctl stop    "wpa_supplicant@wlan0" 2>/dev/null || true
systemctl disable "wpa_supplicant@wlan0" 2>/dev/null || true
# Remove any wlan0-specific wpa_supplicant config so it can't restart
if [[ -f /etc/wpa_supplicant/wpa_supplicant-wlan0.conf ]]; then
  mv /etc/wpa_supplicant/wpa_supplicant-wlan0.conf \
     /etc/wpa_supplicant/wpa_supplicant-wlan0.conf.bak
  info "Backed up wpa_supplicant-wlan0.conf"
fi
ok "WiFi unblocked"

# ─────────────────────────────────────────────────────────────────────────
# 5. Static IP on wlan0 via dhcpcd
# ─────────────────────────────────────────────────────────────────────────
log "5/9  Configuring static IP for wlan0"
DHCPCD=/etc/dhcpcd.conf

if ! grep -q '# smartwc-ap' "$DHCPCD" 2>/dev/null; then
  {
    echo ""
    echo "# smartwc-ap — written by SmartWC setup.sh, do not edit by hand"
    # On Bookworm, NM owns eth0; tell dhcpcd to leave it alone.
    # On Bullseye, dhcpcd is the only manager; eth0 stays managed normally.
    if [[ "$BACKEND" == "nm" ]]; then
      echo "denyinterfaces eth0 eth1"
    fi
    echo "interface wlan0"
    echo "    static ip_address=${AP_IP}/24"
    echo "    nohook wpa_supplicant"
  } >> "$DHCPCD"
  ok "dhcpcd.conf updated"
else
  ok "dhcpcd.conf already configured — skipping"
fi

# Make sure dhcpcd itself is enabled so it runs on every boot
systemctl enable dhcpcd

# ─────────────────────────────────────────────────────────────────────────
# 6. hostapd — WiFi access point
# ─────────────────────────────────────────────────────────────────────────
log "6/9  Configuring hostapd"
cat > /etc/hostapd/hostapd.conf << EOF
interface=wlan0
driver=nl80211
ssid=${SSID}
hw_mode=g
channel=6
ieee80211n=1
wmm_enabled=1
macaddr_acl=0
auth_algs=1
ignore_broadcast_ssid=0
EOF

# Point the SysV init script at the config file (some Pi OS versions need this)
sed -i 's|#\?DAEMON_CONF=.*|DAEMON_CONF="/etc/hostapd/hostapd.conf"|' \
  /etc/default/hostapd

# hostapd must start AFTER dhcpcd has assigned the static IP to wlan0.
# ExecStartPre unblocks the radio on every boot — systemd-rfkill restores
# the soft-blocked state at startup and would otherwise keep hostapd failing.
mkdir -p /etc/systemd/system/hostapd.service.d
cat > /etc/systemd/system/hostapd.service.d/after-dhcpcd.conf << 'EOF'
[Unit]
After=dhcpcd.service

[Service]
ExecStartPre=/usr/sbin/rfkill unblock wifi
EOF

systemctl unmask hostapd
ok "hostapd configured (SSID: ${SSID}, open, channel 6)"

# ─────────────────────────────────────────────────────────────────────────
# 7. dnsmasq — DHCP + DNS spoofing
# ─────────────────────────────────────────────────────────────────────────
log "7/9  Configuring dnsmasq"

# Back up the stock config once; subsequent runs just overwrite ours
[[ -f /etc/dnsmasq.conf && ! -f /etc/dnsmasq.conf.bak ]] && \
  mv /etc/dnsmasq.conf /etc/dnsmasq.conf.bak

cat > /etc/dnsmasq.conf << EOF
# SmartWC — dnsmasq config (managed by setup.sh)
interface=wlan0
bind-interfaces

# DHCP: hand out addresses on the AP subnet
dhcp-range=${AP_IP%.*}.2,${AP_IP%.*}.50,255.255.255.0,12h
dhcp-option=option:router,${AP_IP}
dhcp-option=option:dns-server,${AP_IP}

# DNS: resolve the app domain directly
address=/smartwc.test/${AP_IP}

# DNS: redirect every other hostname to the Pi (captive-portal spoof)
address=/#/${AP_IP}
EOF

# dnsmasq binds to wlan0 — it must start after both dhcpcd and hostapd
# so that wlan0 already has its IP and is in AP mode.
mkdir -p /etc/systemd/system/dnsmasq.service.d
cat > /etc/systemd/system/dnsmasq.service.d/after-ap.conf << 'EOF'
[Unit]
After=dhcpcd.service hostapd.service
EOF

ok "dnsmasq configured"

# ─────────────────────────────────────────────────────────────────────────
# 8. nginx — serves the frontend; proxies WebSocket to relay
# ─────────────────────────────────────────────────────────────────────────
log "8/9  Configuring nginx"
mkdir -p "$WEB_ROOT"
cp "$REPO_DIR/index.html" "$WEB_ROOT/index.html"

rm -f /etc/nginx/sites-enabled/default

cat > /etc/nginx/sites-available/smartwc << EOF
server {
    listen 80 default_server;
    server_name _;
    root ${WEB_ROOT};
    index index.html;

    # WebSocket → relay daemon
    location /ws {
        proxy_pass         http://127.0.0.1:${RELAY_PORT};
        proxy_http_version 1.1;
        proxy_set_header   Upgrade \$http_upgrade;
        proxy_set_header   Connection "upgrade";
        proxy_set_header   Host \$host;
        proxy_read_timeout 86400;
    }

    location / {
        try_files \$uri /index.html;
    }
}
EOF

ln -sf /etc/nginx/sites-available/smartwc /etc/nginx/sites-enabled/smartwc
ok "nginx configured"

# ─────────────────────────────────────────────────────────────────────────
# 9. smartwc-relay — WebSocket ↔ Arduino serial bridge
# ─────────────────────────────────────────────────────────────────────────
log "9/9  Installing relay daemon"
mkdir -p "$APP_DIR"
cp "$REPO_DIR/relay.py" "$APP_DIR/relay.py"

# Add the system user running the relay to the dialout group so it can
# open /dev/ttyACM0 etc. without running as root.
# We still set User= below; change it if your Pi username differs.
RELAY_USER="${SUDO_USER:-root}"
if [[ "$RELAY_USER" != "root" ]]; then
  usermod -aG dialout "$RELAY_USER"
  info "Added $RELAY_USER to dialout group"
else
  info "Running relay as root (no SUDO_USER set)"
fi

cat > /etc/systemd/system/smartwc-relay.service << EOF
[Unit]
Description=SmartWC WebSocket-to-Serial Relay
# Starts independently of the AP — serial works as soon as the OS is up.
After=multi-user.target

[Service]
ExecStart=/usr/bin/python3 ${APP_DIR}/relay.py
Restart=always
RestartSec=3
User=${RELAY_USER}
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

# ─────────────────────────────────────────────────────────────────────────
# Enable all services — they will start on every boot from here on
# ─────────────────────────────────────────────────────────────────────────
systemctl daemon-reload
systemctl enable dhcpcd hostapd dnsmasq nginx smartwc-relay
ok "All services enabled for auto-start"

# ── Summary ───────────────────────────────────────────────────────────────
printf '\n\033[1;32m╔══════════════════════════════════════════════════╗\033[0m\n'
printf '\033[1;32m║  SmartWC setup complete!                         ║\033[0m\n'
printf '\033[1;32m║                                                  ║\033[0m\n'
printf '\033[1;32m║  WiFi SSID : %-36s║\033[0m\n' "${SSID}"
printf '\033[1;32m║  App URL   : http://smartwc.test                 ║\033[0m\n'
printf '\033[1;32m║  Direct IP : http://%-29s║\033[0m\n' "${AP_IP}"
printf '\033[1;32m║  SSH       : ssh %s@%-28s║\033[0m\n' "${RELAY_USER}" "${AP_IP}"
printf '\033[1;32m║                                                  ║\033[0m\n'
printf '\033[1;32m║  Everything starts automatically on every boot.  ║\033[0m\n'
printf '\033[1;32m╚══════════════════════════════════════════════════╝\033[0m\n'
printf '\nRebooting in 10 s — Ctrl+C to cancel and reboot manually\n'
sleep 10
reboot
