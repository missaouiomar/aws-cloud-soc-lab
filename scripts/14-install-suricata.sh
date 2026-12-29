#!/bin/bash
# Suricata on the victim, in a container. It detects the port scan, and the agent sends its alerts to Wazuh.
set -euo pipefail
IMAGE=jasonish/suricata:8.0.9
ip="$(ip -4 -o addr show scope global | awk '$4 ~ /^10\.2\./ {split($4, a, "/"); print a[1]; exit}')"
nic="$(ip -4 route show default | awk '{print $5; exit}')"

dnf install -y -q docker
systemctl enable --now docker

# The victim has only 1 GB of memory.
if [ ! -f /swapfile ]; then
  dd if=/dev/zero of=/swapfile bs=1M count=1024 status=none
  chmod 600 /swapfile; mkswap /swapfile >/dev/null
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
swapon -a

mkdir -p /etc/suricata-lab /var/log/suricata
cat > /etc/suricata-lab/suricata.yaml <<CONF
%YAML 1.1
---
vars:
  address-groups:
    HOME_NET: "[$ip/32]"
    EXTERNAL_NET: "any"
default-log-dir: /var/log/suricata/
stats:
  enabled: no
outputs:
  - eve-log:
      enabled: yes
      filetype: regular
      filename: eve.json
      types:
        - alert
logging:
  outputs:
    - console:
        enabled: yes
af-packet:
  - interface: $nic
    cluster-id: 99
    cluster-type: cluster_flow
    defrag: yes
default-rule-path: /etc/suricata-lab
rule-files:
  - lab.rules
CONF
# Ports 22 and 80 are left out: the SSH and web attacks also open many connections to them.
cat > /etc/suricata-lab/lab.rules <<'CONF'
alert tcp any any -> $HOME_NET ![22,80] (msg:"LAB suspicious SYN port scan"; flow:to_server; flags:S,CE; threshold:type both, track by_src, count 15, seconds 5; classtype:attempted-recon; metadata:mitre_technique T1046; sid:1000003; rev:1;)
CONF
printf 'config classification: attempted-recon,Attempted Information Leak,2\n' > /etc/suricata-lab/classification.config
printf '\nclassification-file: /etc/suricata-lab/classification.config\n' >> /etc/suricata-lab/suricata.yaml

docker pull -q "$IMAGE"
docker rm -f suricata >/dev/null 2>&1 || true
options=(--network host --cap-add NET_ADMIN --cap-add NET_RAW --cap-add SYS_NICE
  -v /etc/suricata-lab:/etc/suricata-lab:ro -v /var/log/suricata:/var/log/suricata)
docker run --rm "${options[@]}" "$IMAGE" -T -c /etc/suricata-lab/suricata.yaml
docker run -d --name suricata --restart unless-stopped --log-opt max-size=5m "${options[@]}" \
  "$IMAGE" -c /etc/suricata-lab/suricata.yaml -i "$nic" -k none >/dev/null

for _ in $(seq 1 12); do
  if [[ "$(docker logs suricata 2>&1)" == *"Engine started"* ]]; then
    echo "Suricata is listening on $nic for $ip."; exit 0
  fi
  sleep 5
done
docker logs --tail 20 suricata
echo "Suricata did not start."; exit 1
