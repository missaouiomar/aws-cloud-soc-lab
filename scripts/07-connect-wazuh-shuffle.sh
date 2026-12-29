#!/bin/bash
# Usage: 07-connect-wazuh-shuffle.sh <webhook_... for alerts> [webhook_... for notifications]
set -euo pipefail
base="http://10.1.2.20:3001/api/v1/hooks"
conf=/var/ossec/etc/ossec.conf
backup="$conf.before-shuffle"
rules=/var/ossec/etc/rules/soc_lab_rules.xml

integration() { # webhook, level
  cat <<CONF
  <integration>
    <name>shuffle</name>
    <hook_url>$base/$1</hook_url>
    <level>$2</level>
    <alert_format>json</alert_format>
  </integration>
CONF
}

timeout 5 bash -c '</dev/tcp/10.1.2.20/3001' || { echo "Shuffle does not answer on 10.1.2.20:3001."; exit 1; }

# Suricata alerts have level 3 in Wazuh. This rule raises the port scan to level 10.
cat > "$rules" <<'CONF'
<group name="ids,suricata,soc_lab,">
  <rule id="100100" level="10">
    <if_sid>86601</if_sid>
    <field name="alert.signature_id">^1000003$</field>
    <description>Suricata: port scan from $(src_ip)</description>
    <mitre>
      <id>T1046</id>
    </mitre>
  </rule>
</group>
CONF
chown wazuh:wazuh "$rules"; chmod 660 "$rules"

cp -p "$conf" "$backup"
sed -i '/<!-- LAB-SHUFFLE -->/,$d' "$conf"
{
  echo '<!-- LAB-SHUFFLE -->'
  echo '<ossec_config>'
  integration "$1" 7
  if [ -n "${2:-}" ]; then integration "$2" 10; fi
  cat <<'CONF'
  <!-- SSH brute force: the victim blocks the source address for 5 minutes. -->
  <active-response>
    <command>firewall-drop</command>
    <location>local</location>
    <rules_id>5712,5763</rules_id>
    <timeout>300</timeout>
  </active-response>
</ossec_config>
CONF
} >> "$conf"

if ! /var/ossec/bin/wazuh-analysisd -t; then
  cp -p "$backup" "$conf"; rm -f "$rules"
  echo "Configuration refused: the previous version was restored and Wazuh was not restarted."; exit 1
fi
systemctl restart wazuh-manager
for _ in $(seq 1 12); do
  sleep 5
  if pgrep -f wazuh-integratord >/dev/null; then echo "Integration active."; exit 0; fi
done
echo "wazuh-integratord is not running: see /var/ossec/logs/ossec.log"; exit 1
