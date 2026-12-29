#!/bin/bash
# Read-only. Usage: 02-test-network.sh <target IP>
target="$1"
result() { if [ "$1" -eq 0 ]; then echo "OK      $2"; else echo "FAILED  $2"; fi; }

ping -c 3 -W 2 "$target" >/dev/null 2>&1; result $? "ping $target"
# EC2 interfaces use 9001-byte packets, but the tunnel crosses the internet at 1500.
ping -c 2 -W 2 -M 'do' -s 1300 "$target" >/dev/null 2>&1; result $? "1328-byte packet, not fragmented"
ping -c 2 -W 2 -s 4000 "$target" >/dev/null 2>&1; result $? "4028-byte packet, fragmentation allowed (known to fail through the tunnel)"
timeout 5 bash -c "</dev/tcp/$target/22" 2>/dev/null; result $? "TCP 22 to $target"
if [ "$target" = "10.1.2.10" ]; then
  for p in 1514 1515; do
    timeout 5 bash -c "</dev/tcp/$target/$p" 2>/dev/null; result $? "TCP $p to $target (fails normally before Wazuh is installed)"
  done
fi
curl -sS -o /dev/null -m 10 https://packages.wazuh.com/key/GPG-KEY-WAZUH 2>/dev/null; result $? "Internet (packages.wazuh.com)"
