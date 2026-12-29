#!/bin/bash
# On the victim, waits until the agent is connected and its first file scan is finished.
# Otherwise the change to /opt/lab/config.txt could go unnoticed.
log=/var/ossec/logs/ossec.log
sleep 45   # the agent reloads when Wazuh restarts
for _ in $(seq 1 60); do
  # Last scan event: 6008 = start, 6009 = end.
  last="$(grep -oE '\((6008|6009)\)' "$log" | tail -n 1)"
  if [ "$last" = "(6009)" ] && grep -q "^status='connected'" /var/ossec/var/run/wazuh-agentd.state; then
    echo "Agent connected, first file scan finished."; exit 0
  fi
  sleep 10
done
echo "WARNING: the agent is not ready after 10 minutes. Some alerts may be missing."
