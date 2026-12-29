#!/bin/bash
# Usage: 07-connect-wazuh-shuffle.sh <webhook_... identifier>
set -euo pipefail
hook="http://10.1.2.20:3001/api/v1/hooks/$1"
conf=/var/ossec/etc/ossec.conf
backup="$conf.before-shuffle"

timeout 5 bash -c '</dev/tcp/10.1.2.20/3001' || { echo "Shuffle does not answer on 10.1.2.20:3001."; exit 1; }
if grep -q 'LAB-SHUFFLE' "$conf"; then
  sed -i "s#<hook_url>.*</hook_url>#<hook_url>$hook</hook_url>#" "$conf"
else
  cp -p "$conf" "$backup"
  cat >> "$conf" <<CONF

<!-- LAB-SHUFFLE -->
<ossec_config>
  <integration>
    <name>shuffle</name>
    <hook_url>$hook</hook_url>
    <level>7</level>
    <alert_format>json</alert_format>
  </integration>
  <!-- SSH brute force: the victim blocks the source address for 5 minutes. -->
  <active-response>
    <command>firewall-drop</command>
    <location>local</location>
    <rules_id>5712,5763</rules_id>
    <timeout>300</timeout>
  </active-response>
</ossec_config>
CONF
fi

if ! /var/ossec/bin/wazuh-analysisd -t; then
  if [ -f "$backup" ]; then cp -p "$backup" "$conf"; fi
  echo "Configuration refused: the previous version was restored and Wazuh was not restarted."; exit 1
fi
systemctl restart wazuh-manager
sleep 5
if ! pgrep -f wazuh-integratord >/dev/null; then
  echo "wazuh-integratord is not running: see /var/ossec/logs/ossec.log"; exit 1
fi
echo "Integration active."
