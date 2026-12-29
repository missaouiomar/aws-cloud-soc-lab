#!/bin/bash
# Configures a lab firewall: routing, NAT, filtering and IPsec tunnel (Libreswan).
# Usage: 10-configure-firewall.sh <soc|victim> <public IP of the other firewall>
# The shared key is read from standard input, so it appears neither on screen nor in "ps".
set -euo pipefail
site="$1"; peer="$2"
IFS= read -r key
[ "${#key}" -ge 32 ] || { echo "The shared key is missing or too short."; exit 1; }
case "$site" in
  soc)     other=victim; local_net=10.1.0.0/16; private=10.1.2.0/24; remote_net=10.2.0.0/16 ;;
  victim)  other=soc;    local_net=10.2.0.0/16; private=10.2.2.0/24; remote_net=10.1.0.0/16 ;;
  *) echo "unknown site"; exit 1 ;;
esac
nic="$(ip -4 route show default | awk '{print $5; exit}')"

if [ -z "${SKIP_INSTALL:-}" ]; then
  dnf install -y -q libreswan nftables
fi

# 1. Routing
cat > /etc/sysctl.d/90-lab-firewall.conf <<CONF
net.ipv4.ip_forward = 1
net.ipv4.conf.all.rp_filter = 0
net.ipv4.conf.default.rp_filter = 0
net.ipv4.conf.$nic.rp_filter = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.$nic.send_redirects = 0
net.ipv4.conf.all.accept_redirects = 0
CONF
sysctl -q -p /etc/sysctl.d/90-lab-firewall.conf

# 2. Filtering and NAT. Inbound traffic to the firewall itself is filtered by the AWS security group.
mkdir -p /etc/nftables
cat > /etc/nftables/lab.nft <<CONF
table inet lab
delete table inet lab
table inet lab {
  chain forward {
    type filter hook forward priority filter; policy drop;
    # The tunnel crosses the internet (1500 bytes): limit the size of TCP segments.
    ip saddr $local_net ip daddr $remote_net tcp flags syn tcp option maxseg size set 1350
    ip saddr $remote_net ip daddr $local_net tcp flags syn tcp option maxseg size set 1350
    ct state established,related accept
    ct state invalid drop
    ip saddr $local_net ip daddr $remote_net accept
    ip saddr $remote_net ip daddr $local_net accept
    ip saddr $private ip daddr != 10.0.0.0/8 accept
    limit rate 5/minute log prefix "LAB-DROP "
  }
  chain postrouting {
    type nat hook postrouting priority srcnat; policy accept;
    ip saddr $private ip daddr != 10.0.0.0/8 oifname "$nic" masquerade
  }
}
CONF
nft -c -f /etc/nftables/lab.nft
nft -f /etc/nftables/lab.nft

# 3. IPsec tunnel
umask 077
printf '@fw-%s @fw-%s : PSK "%s"\n' "$site" "$other" "$key" > /etc/ipsec.d/lab.secrets
cat > /etc/ipsec.d/lab.conf <<CONF
conn lab
    auto=start
    type=tunnel
    authby=secret
    ikev2=insist
    left=%defaultroute
    leftid=@fw-$site
    leftsubnet=$local_net
    right=$peer
    rightid=@fw-$other
    rightsubnet=$remote_net
CONF
grep -qE '^include /etc/ipsec.d/\*.conf' /etc/ipsec.conf || echo 'include /etc/ipsec.d/*.conf' >> /etc/ipsec.conf
grep -qE '^include /etc/ipsec.d/\*.secrets' /etc/ipsec.secrets 2>/dev/null || echo 'include /etc/ipsec.d/*.secrets' >> /etc/ipsec.secrets

if [ -z "${SKIP_INSTALL:-}" ]; then
  # Dedicated service: reloads the nftables rules at every start.
  cat > /etc/systemd/system/lab-nft.service <<'CONF'
[Unit]
Description=SOC lab nftables rules
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/nftables/lab.nft
[Install]
WantedBy=multi-user.target
CONF
  systemctl daemon-reload
  systemctl enable -q lab-nft.service ipsec
  systemctl restart ipsec
fi
echo "Firewall $site configured."
