#!/bin/bash
# Simulates an intruder who is already on the victim. Undone with "cleanup".
set -euo pipefail
echo "Start: $(date -u +%FT%TZ)"
case "$1" in
  file)    echo "setting=changed-$(date +%s)" >> /opt/lab/config.txt; echo "/opt/lab/config.txt changed (rule 550)" ;;
  account) if id lab_intruder >/dev/null 2>&1; then userdel lab_intruder; fi
           useradd -M -s /sbin/nologin lab_intruder; echo "account lab_intruder created, without login (rule 5902)" ;;
  cleanup) if id lab_intruder >/dev/null 2>&1; then userdel lab_intruder; fi
           echo "setting=initial" > /opt/lab/config.txt; echo "victim cleaned up" ;;
  *) echo "unknown action"; exit 1 ;;
esac
