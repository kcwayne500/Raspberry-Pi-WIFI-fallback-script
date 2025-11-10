#!/bin/bash
# Raspberry Pi Wi-Fi Fallback Setup
# Automatically tries to join a main Wi-Fi network at boot.
# If that fails within TIMEOUT seconds, starts a fallback hotspot.

SSID_MAIN="YOUR_MAIN_WIFI"
PASS_MAIN="YOUR_MAIN_PASSWORD"
SSID_AP="YOUR_FALLBACK_WIFI"
PASS_AP="YOUR_FALLBACK_PASSWORD"
INTERFACE="wlan0"
TIMEOUT=20

SCRIPT_PATH="/usr/local/bin/wifi_fallback.sh"
SERVICE_PATH="/etc/systemd/system/wifi-fallback.service"

echo "Setting up Wi-Fi fallback service..."

sudo tee "$SCRIPT_PATH" >/dev/null <<EOF
#!/bin/bash
SSID_MAIN="${SSID_MAIN}"
PASS_MAIN="${PASS_MAIN}"
SSID_AP="${SSID_AP}"
PASS_AP="${PASS_AP}"
INTERFACE="${INTERFACE}"
TIMEOUT=${TIMEOUT}

systemctl stop hostapd 2>/dev/null
systemctl stop dnsmasq 2>/dev/null

ip link set "\$INTERFACE" up
wpa_cli -i "\$INTERFACE" reconfigure
echo "Trying to connect to \$SSID_MAIN..."
sleep "\$TIMEOUT"

if iwgetid -r | grep -q "\$SSID_MAIN"; then
    echo "Connected to \$SSID_MAIN"
else
    echo "No connection; starting hotspot."

    systemctl stop wpa_supplicant@\${INTERFACE}.service 2>/dev/null
    ip addr flush dev "\$INTERFACE"
    ip addr add 192.168.4.1/24 dev "\$INTERFACE"

    cat <<HCONF >/tmp/hostapd.conf
interface=\$INTERFACE
driver=nl80211
ssid=\$SSID_AP
hw_mode=g
channel=6
wmm_enabled=0
auth_algs=1
ignore_broadcast_ssid=0
wpa=2
wpa_passphrase=\$PASS_AP
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
HCONF

    cat <<DCONF >/tmp/dnsmasq.conf
interface=\$INTERFACE
dhcp-range=192.168.4.10,192.168.4.150,12h
DCONF

    hostapd -B /tmp/hostapd.conf
    dnsmasq -C /tmp/dnsmasq.conf
    echo "Hotspot active: \$SSID_AP (192.168.4.1)"
fi
EOF

sudo chmod +x "$SCRIPT_PATH"

sudo tee "$SERVICE_PATH" >/dev/null <<EOF
[Unit]
Description=Wi-Fi Fallback Hotspot
After=network.target

[Service]
Type=simple
ExecStart=$SCRIPT_PATH
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable wifi-fallback.service
sudo systemctl restart wifi-fallback.service

echo "Wi-Fi fallback installed."
echo "On boot, will try \$SSID_MAIN, or start \$SSID_AP if it fails."
