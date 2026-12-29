#!/bin/bash
# Read-only: known agents, then the last 25 alerts of level 5 or higher.
/var/ossec/bin/agent_control -l
tail -n 5000 /var/ossec/logs/alerts/alerts.json | python3 -c '
import json, sys
rows = []
for l in sys.stdin:
    try: a = json.loads(l)
    except ValueError: continue
    r = a.get("rule", {})
    if r.get("level", 0) >= 5:
        rows.append((a["timestamp"][:19], str(r["level"]), str(r["id"]), a.get("agent", {}).get("name", "-"),
                     a.get("data", {}).get("srcip", "-"), r.get("description", "")))
for l in rows[-25:]: print("  ".join(l))
'
