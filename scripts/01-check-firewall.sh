#!/bin/bash
# Read-only. Does not use "ip xfrm state", because that command shows the VPN keys.
echo "-- IPv4 routing (must be 1)"; sysctl -n net.ipv4.ip_forward
echo "-- Addresses and MTU"; ip -br addr; ip -o link | awk '{print $2, $4, $5}'
echo "-- IPsec selectors (expected: 10.1.0.0/16 <-> 10.2.0.0/16)"
ip xfrm policy | grep -A1 -E '^src 10\.' || echo "no IPsec policy in the kernel"
echo "-- Tunnel traffic (Libreswan)"; ipsec trafficstatus 2>/dev/null || echo "Libreswan is missing or stopped"
echo "-- Services"
for s in ipsec lab-nft; do printf '%-10s %s\n' "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done
echo "-- nftables rules"; nft list ruleset 2>/dev/null || echo "nft is missing"
