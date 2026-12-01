#!/bin/bash
# ========================================================
# uninstall.sh - take skidbladnir off a Pi, keeping the
# Raspberry Pi OS install, its user, Wi-Fi and SSH.
# Runs as root on the Pi:
#
#   sudo bash uninstall.sh
#
# Removes what setup.sh added for the exit node: Tailscale
# (logged out first), the route advertiser, forwarding,
# the SSH firewall and the laptop-cable tweaks. Generic
# settings that any Pi benefits from (watchdog, logs in
# RAM, unattended upgrades) are left alone. Bluetooth and
# the activity LED, which setup.sh turned off, come back.
# Every step is safe to re-run. Reboot afterwards.
# ========================================================
set -eu

ok()   { printf '  [ ok ] %s\n' "$*"; }
hdr()  { printf '\n== %s\n' "$*"; }
die()  { printf '  [FAIL] %s\n' "$*"; exit 1; }

[ "$(id -u)" = 0 ] || die "run as root (sudo)"
CFG=/boot/firmware/config.txt

hdr "Tailscale"
if command -v tailscale >/dev/null; then
    # Logging out frees the node's key; remove the machine in the admin
    # console too if you no longer want it listed.
    tailscale logout >/dev/null 2>&1 || true
    systemctl disable --now tailscaled >/dev/null 2>&1 || true
    DEBIAN_FRONTEND=noninteractive apt-get -qq purge tailscale >/dev/null 2>&1 || true
fi
rm -f /etc/apt/sources.list.d/tailscale.list /usr/share/keyrings/tailscale-archive-keyring.gpg
rm -rf /var/lib/tailscale /etc/default/tailscaled
ok "removed (delete the machine in the Tailscale admin console if it's still listed)"

hdr "Exit node and routes"
systemctl disable --now skidbladnir-routes.service >/dev/null 2>&1 || true
rm -f /etc/systemd/system/skidbladnir-routes.service /usr/local/sbin/skidbladnir-routes \
      /etc/NetworkManager/dispatcher.d/90-tailscale-routes /etc/sysctl.d/99-skidbladnir.conf
sysctl -q -w net.ipv4.ip_forward=0 net.ipv6.conf.all.forwarding=0 >/dev/null 2>&1 || true
ok "route advertiser and forwarding off"

hdr "Firewall"
nft delete table inet skidbladnir >/dev/null 2>&1 || true
rm -rf /etc/systemd/system/nftables.service.d/skidbladnir.conf
rmdir /etc/systemd/system/nftables.service.d 2>/dev/null || true
if grep -q "skidbladnir" /etc/nftables.conf 2>/dev/null; then
    printf '#!/usr/sbin/nft -f\n\nflush ruleset\n' > /etc/nftables.conf
fi
systemctl disable nftables.service >/dev/null 2>&1 || true
ok "SSH reachable on any network again"

hdr "Network files"
rm -f /etc/NetworkManager/dnsmasq-shared.d/99-skidbladnir.conf \
      /etc/NetworkManager/conf.d/skidbladnir.conf \
      /etc/apt/apt.conf.d/52skidbladnir
nmcli general reload conf >/dev/null 2>&1 || true
ok "laptop-cable DHCP tweak, Wi-Fi tweak and update rule removed"

hdr "Hardware"
before=$(md5sum < "$CFG")
sed -i -e '/^dtoverlay=disable-bt$/d' \
       -e '/^dtparam=act_led_trigger=none$/d' \
       -e '/^dtparam=act_led_activelow=on$/d' "$CFG"
[ "$(md5sum < "$CFG")" = "$before" ] || echo "  config.txt changed: reboot to apply"
systemctl enable bluetooth.service >/dev/null 2>&1 || true
ok "Bluetooth and the activity LED back (after a reboot)"

systemctl daemon-reload
hdr "Done - reboot to finish: sudo reboot"
