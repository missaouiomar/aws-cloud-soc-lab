#!/usr/bin/env python3
"""Creates the "Wazuh alerts" workflow in Shuffle and starts its webhook.

Run with sudo on the shuffle machine. The API key is read from /opt/shuffle/.env.
The webhook identifier is printed on the last line. Running the script again reuses the workflow.
With --list, only prints the runs of the workflow.
"""
import json
import sys
import time
import urllib.error
import urllib.request
import uuid

BASE = "http://localhost:5001/api/v1"
ENV = "/opt/shuffle/.env"
NAME = "Wazuh alerts"


def read_key():
    with open(ENV, encoding="utf-8") as f:
        for line in f:
            if line.startswith("SHUFFLE_DEFAULT_APIKEY="):
                return line.split("=", 1)[1].strip()
    return ""


KEY = read_key()
if not KEY:
    sys.exit("No API key in " + ENV)


def call(method, path, body=None, auth=True):
    data = None if body is None else json.dumps(body).encode()
    headers = {"Content-Type": "application/json"}
    if auth:
        headers["Authorization"] = "Bearer " + KEY
    req = urllib.request.Request(BASE + path, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=60) as rep:
            return json.load(rep)
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{method} {path}: HTTP {e.code} {e.read()[:300].decode(errors='replace')}") from e


def wait_for(what, function, seconds):
    end = time.time() + seconds
    while True:
        try:
            result = function()
            if result:
                return result
            reason = "not ready yet"
        except (RuntimeError, OSError, ValueError) as e:
            reason = str(e)
        if time.time() > end:
            raise SystemExit(f"{what}: gave up after {seconds} s ({reason})")
        time.sleep(5)


def find_app():
    # Shuffle downloads this app on its first start.
    apps = [a for a in call("GET", "/apps") if a.get("name", "").replace("_", " ").lower() == "shuffle tools"]
    apps = [a for a in apps if any(x.get("name") == "repeat_back_to_me" for x in a.get("actions") or [])]
    return next((a for a in apps if a.get("app_version") == "1.2.0"), apps[0] if apps else None)


def list_runs():
    for w in call("GET", "/workflows") or []:
        if w.get("name") != NAME:
            continue
        for e in call("GET", f"/workflows/{w['id']}/executions") or []:
            try:
                alert = json.loads(e.get("execution_argument") or "{}")
            except ValueError:
                alert = {}
            print(time.strftime("%H:%M:%S", time.gmtime(e.get("started_at", 0))), "UTC", e.get("status"),
                  "rule", alert.get("rule_id", "?"), alert.get("title", ""))


if "--list" in sys.argv:
    list_runs()
    sys.exit(0)

wait_for("Administrator account", lambda: call("GET", "/getinfo").get("success"), 300)
print("Administrator account: ready")
app = wait_for("Shuffle Tools app", find_app, 600)
print("Shuffle Tools app:", app["app_version"])

flow = next((w for w in call("GET", "/workflows") or [] if w.get("name") == NAME), None)
if flow is None:
    flow = call("POST", "/workflows", {"name": NAME, "description": "Receives Wazuh alerts of level 7 or higher"})
flow = call("GET", "/workflows/" + flow["id"])

hook = next((t["id"] for t in flow.get("triggers") or [] if t.get("trigger_type") == "WEBHOOK"), None) or str(uuid.uuid4())
node = next((a["id"] for a in flow.get("actions") or [] if a.get("name") == "repeat_back_to_me"), None) or str(uuid.uuid4())
url = "http://localhost:3001/api/v1/hooks/webhook_" + hook

flow.update({
    "name": NAME,
    "start": node,
    "actions": [{
        "app_name": app["name"], "app_version": app["app_version"], "app_id": app["id"],
        "id": node, "label": "Show_alert", "name": "repeat_back_to_me",
        "environment": "Shuffle", "isStartNode": True, "is_valid": True,
        "large_image": app.get("large_image", ""),
        "parameters": [{"name": "call", "value": "$exec", "multiline": True, "required": True}],
        "position": {"x": 450, "y": 300},
    }],
    "triggers": [{
        "app_name": "Webhook", "app_version": "1.0.0", "name": "Webhook", "trigger_type": "WEBHOOK",
        "id": hook, "label": "Webhook_1", "status": "running", "environment": "onprem", "is_valid": True,
        "parameters": [
            {"name": "url", "value": url}, {"name": "tmp", "value": ""}, {"name": "auth_headers", "value": ""},
            {"name": "custom_response_body", "value": ""}, {"name": "await_response", "value": "v1"},
        ],
        "position": {"x": 50, "y": 300},
    }],
    "branches": [{"id": str(uuid.uuid4()), "source_id": hook, "destination_id": node}],
})
rep = call("PUT", "/workflows/" + flow["id"], flow)
if not rep.get("success"):
    sys.exit(f"The workflow was not saved: {json.dumps(rep)[:300]}")
rep = call("POST", "/hooks/new", {
    "type": "webhook", "name": "Webhook_1", "description": NAME, "id": hook,
    "workflow": flow["id"], "start": node, "environment": "onprem", "auth": "",
})
if not rep.get("success"):
    sys.exit(f"The webhook did not start: {json.dumps(rep)[:300]}")
print("Workflow created and webhook started")

# Test message: it must appear as a finished run in Shuffle.
rep = call("POST", "/hooks/webhook_" + hook, {"title": "Installation test message", "rule_id": "0"}, auth=False)
run = rep.get("execution_id")
if not run:
    sys.exit(f"The webhook does not start a run: {json.dumps(rep)[:300]}")


def finished():
    runs = call("GET", f"/workflows/{flow['id']}/executions")
    return any(e.get("execution_id") == run and e.get("status") == "FINISHED" for e in runs)


if "--no-run-check" not in sys.argv:
    try:
        wait_for("Test run", finished, 600)
        print("Test run: FINISHED")
    except SystemExit as e:
        print("WARNING:", e, "- the webhook answers, but check the run in the Shuffle interface.")
print("webhook_" + hook)
