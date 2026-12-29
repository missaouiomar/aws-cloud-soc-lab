#!/bin/bash
# Lab attacks. The target is fixed: the lab's victim, and nothing else.
set -uo pipefail
TARGET=10.2.2.10
echo "Start: $(date -u +%FT%TZ)   source: $(hostname -I | awk '{print $1}')   target: $TARGET"
case "$1" in
  ssh)
    # 12 logins with accounts that do not exist: rule 5710, then 5712 (level 10).
    for i in $(seq 1 12); do
      out="$(ssh -n -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
          -o ConnectTimeout=4 -o LogLevel=ERROR "intruder$i@$TARGET" true 2>&1)"
      if grep -qi 'timed out' <<< "$out"; then
        echo "attempt $i: timed out (address probably blocked)"
      else
        echo "attempt $i: refused"
      fi
    done ;;
  scan)
    command -v nmap >/dev/null || dnf install -y -q nmap
    # 100 ports: Suricata raises its alert from 15 connection attempts in 5 seconds.
    nmap -sV -Pn --top-ports 100 "$TARGET" ;;
  web)
    # Rule 31103 (SQL injection), then 31151 (burst of 404 errors).
    curl -s -o /dev/null -m 5 -w 'SQL injection: HTTP %{http_code}\n' "http://$TARGET/product.php?id=1+union+select+null,null"
    for i in $(seq 1 25); do curl -s -o /dev/null -m 5 "http://$TARGET/admin$i"; done
    echo "25 pages that do not exist were requested" ;;
  *) echo "unknown attack"; exit 1 ;;
esac
echo "End: $(date -u +%FT%TZ)"
