#!/usr/bin/env python3
"""On wazuh, checks that the expected rules raised an alert.

Usage: 12-check-alerts.py <UTC start time, YYYY-MM-DDTHH:MM:SS>
"""
import json
import sys

EXPECTED = [
    ("31103", "SQL injection"),
    ("31151", "web page discovery"),
    ("100100", "port scan, seen by Suricata"),
    ("550", "change to a monitored file"),
    ("5902", "new account"),
    ("5712", "SSH brute force"),
    ("651", "automatic block of the attacker"),
]
start = sys.argv[1]
seen = {}
with open("/var/ossec/logs/alerts/alerts.json", encoding="utf-8", errors="replace") as f:
    for line in f:
        try:
            a = json.loads(line)
            rule, when = str(a["rule"]["id"]), a["timestamp"][:19]
        except (ValueError, KeyError, TypeError):
            continue
        if when >= start and a.get("agent", {}).get("name") == "victim":
            seen.setdefault(rule, when)
missing = 0
for rule, name in EXPECTED:
    if rule in seen:
        print(f"OK       rule {rule:<6} {seen[rule]} UTC  {name}")
    else:
        missing += 1
        print(f"MISSING  rule {rule:<6} {name}")
sys.exit(1 if missing else 0)
