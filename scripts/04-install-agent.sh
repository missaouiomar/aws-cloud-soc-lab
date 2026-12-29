#!/bin/bash
# Usage: 04-install-agent.sh <manager IP> [version]
set -euo pipefail
manager="$1"; version="${2:-4.14.12}"

for p in 1514 1515; do
  timeout 5 bash -c "</dev/tcp/$manager/$p" || { echo "Port $p cannot be reached on $manager: stopping before the installation."; exit 1; }
done

rpm --import https://packages.wazuh.com/key/GPG-KEY-WAZUH
cat > /etc/yum.repos.d/wazuh.repo <<REPO
[wazuh]
gpgcheck=1
gpgkey=https://packages.wazuh.com/key/GPG-KEY-WAZUH
enabled=1
name=Wazuh
baseurl=https://packages.wazuh.com/4.x/yum/
priority=1
REPO
WAZUH_MANAGER="$manager" WAZUH_AGENT_NAME="victim" dnf install -y "wazuh-agent-$version"
sed -i 's/^enabled=1/enabled=0/' /etc/yum.repos.d/wazuh.repo

# httpd: target of the web scenario. iptables-nft: needed by the automatic block (firewall-drop).
dnf install -y httpd iptables-nft
echo "SOC lab" > /var/www/html/index.html
systemctl enable --now httpd

mkdir -p /opt/lab
[ -f /opt/lab/config.txt ] || echo "setting=initial" > /opt/lab/config.txt

conf=/var/ossec/etc/ossec.conf
if ! grep -q 'SOC-LAB' "$conf"; then
  cp -p "$conf" "$conf.before-lab"
  cat >> "$conf" <<'CONF'

<!-- SOC-LAB -->
<ossec_config>
  <syscheck>
    <directories realtime="yes" report_changes="yes" check_all="yes">/opt/lab</directories>
  </syscheck>
  <localfile>
    <log_format>apache</log_format>
    <location>/var/log/httpd/access_log</location>
  </localfile>
  <localfile>
    <log_format>json</log_format>
    <location>/var/log/suricata/eve.json</location>
  </localfile>
</ossec_config>
CONF
fi
# Amazon Linux 2023 does not write /var/log/secure: SSH logs are in journald.
grep -q '<location>journald</location>' "$conf" || echo "WARNING: the agent does not read journald, so the ssh and account scenarios will not be detected."

systemctl daemon-reload
systemctl enable wazuh-agent
systemctl restart wazuh-agent
sleep 15
grep '^status' /var/ossec/var/run/wazuh-agentd.state || true
echo "Expected: status='connected'"
