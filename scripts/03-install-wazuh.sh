#!/bin/bash
# Wazuh 4.14 all-in-one (indexer, manager, dashboard) on Amazon Linux 2023.
set -euo pipefail
umask 077

overwrite=""
if [ -d /var/ossec ]; then
  if systemctl is-active -q wazuh-indexer && systemctl is-active -q wazuh-manager && systemctl is-active -q wazuh-dashboard; then
    echo "Wazuh is already installed and active: nothing to do."; exit 0
  fi
  echo "A previous installation is incomplete: installing again."
  overwrite="-o"
fi

# Grow the partition if the disk was extended.
part="$(findmnt -no SOURCE /)"
disk="/dev/$(lsblk -no PKNAME "$part" | head -1)"
num="$(cat "/sys/class/block/$(basename "$part")/partition")"
growpart "$disk" "$num" || true
xfs_growfs / >/dev/null

ram="$(free -m | awk '/^Mem:/{print $2}')"
echo "Memory: ${ram} MB"
[ "$ram" -ge 3700 ] || { echo "At least 4 GB of memory is needed."; exit 1; }
if [ "$ram" -lt 7000 ]; then
  echo "WARNING: less than 8 GB of memory, Wazuh will be slow. Adding 4 GB of swap."
  if [ ! -f /swapfile ]; then
    dd if=/dev/zero of=/swapfile bs=1M count=4096 status=none
    chmod 600 /swapfile; mkswap /swapfile >/dev/null
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
  fi
  swapon -a
fi
free_gb="$(df -BG --output=avail / | tail -1 | tr -dc 0-9)"
total_gb="$(df -BG --output=size / | tail -1 | tr -dc 0-9)"
echo "Disk: ${total_gb} GB, with ${free_gb} GB free before the installation"
if [ -z "$overwrite" ] && [ "$free_gb" -lt 12 ]; then
  echo "Less than 12 GB free: installation refused, because it could fill the disk."; exit 1
fi

cd /root
curl -fsSO https://packages.wazuh.com/4.14/wazuh-install.sh
echo "Installing. The output goes to /root/wazuh-install-console.log, because it contains the password."
# shellcheck disable=SC2086
if ! bash ./wazuh-install.sh -a $overwrite > /root/wazuh-install-console.log 2>&1; then
  echo "Installation failed:"; grep -E 'ERROR|WARNING' /root/wazuh-install-console.log | grep -vi password | tail -15
  exit 1
fi
if [ -f /etc/yum.repos.d/wazuh.repo ]; then sed -i 's/^enabled=1/enabled=0/' /etc/yum.repos.d/wazuh.repo; fi

if [ "$total_gb" -lt 40 ]; then
  echo "Small disk: vulnerability detection turned off (its database takes several GB), logs limited, cache cleared."
  systemctl stop wazuh-manager
  sed -i '/<vulnerability-detection>/,/<\/vulnerability-detection>/s#<enabled>yes</enabled>#<enabled>no</enabled>#' /var/ossec/etc/ossec.conf
  rm -rf /var/ossec/queue/vd_updater/* /var/ossec/queue/vd/* /var/ossec/tmp/vd_*
  mkdir -p /etc/systemd/journald.conf.d
  printf '[Journal]\nSystemMaxUse=200M\n' > /etc/systemd/journald.conf.d/lab.conf
  systemctl restart systemd-journald
  dnf clean all -q
  systemctl start wazuh-manager
fi
df -h / | tail -1 | awk '{print "Disk used: " $3 " of " $2 " (" $5 ")"}'

for s in wazuh-indexer wazuh-manager wazuh-dashboard; do echo "$s: $(systemctl is-active "$s")"; done
rpm -q wazuh-manager
