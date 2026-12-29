#!/usr/bin/env python3
"""Creates the Shuffle workflows and starts their webhooks.

- "Wazuh alerts" receives the alerts of level 7 or higher and displays them.
- "Wazuh notifications" receives those of level 10 or higher and sends a message.
  It is only created if /opt/shuffle/notify_url holds a Discord, Slack or ntfy address.

Run with sudo on the shuffle machine. The API key is read from /opt/shuffle/.env.
The webhook identifiers are printed on the last line. Running the script again reuses the workflows.
With --list, only prints the runs of the workflows.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASE = os.environ.get("SHUFFLE_API", "http://localhost:5001/api/v1")
ENV = os.environ.get("SHUFFLE_ENV", "/opt/shuffle/.env")
NOTIFY_FILE = os.environ.get("SHUFFLE_NOTIFY", "/opt/shuffle/notify_url")
ALERTS = "Wazuh alerts"
NOTIFICATIONS = "Wazuh notifications"
MESSAGE = "SOC lab alert: $exec.title (rule $exec.rule_id, machine $exec.all_fields.agent.name)"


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


def find_app(name, action, version):
    # Shuffle downloads its apps on its first start.
    apps = [a for a in call("GET", "/apps") if a.get("name", "").replace("_", " ").lower() == name]
    apps = [a for a in apps if any(x.get("name") == action for x in a.get("actions") or [])]
    return next((a for a in apps if a.get("app_version") == version), apps[0] if apps else None)


def list_runs():
    for w in call("GET", "/workflows") or []:
        if w.get("name") not in (ALERTS, NOTIFICATIONS):
            continue
        print(w["name"])
        for e in call("GET", f"/workflows/{w['id']}/executions") or []:
            try:
                alert = json.loads(e.get("execution_argument") or "{}")
            except ValueError:
                alert = {}
            print(" ", time.strftime("%H:%M:%S", time.gmtime(e.get("started_at", 0))), "UTC", e.get("status"),
                  "rule", alert.get("rule_id", "?"), alert.get("title", ""))


def notification(url):
    """Address, headers and body of the message, in the format of each service."""
    host = urllib.parse.urlsplit(url).hostname or ""
    if host in ("discord.com", "discordapp.com"):
        return {"url": url, "headers": "Content-Type: application/json", "body": json.dumps({"content": MESSAGE})}
    if host == "hooks.slack.com":
        return {"url": url, "headers": "Content-Type: application/json", "body": json.dumps({"text": MESSAGE})}
    return {"url": url, "headers": "Title: SOC lab", "body": MESSAGE}


def create(name, description, app, action, label, values):
    flow = next((w for w in call("GET", "/workflows") or [] if w.get("name") == name), None)
    if flow is None:
        flow = call("POST", "/workflows", {"name": name, "description": description})
    flow = call("GET", "/workflows/" + flow["id"])
    hook = next((t["id"] for t in flow.get("triggers") or [] if t.get("trigger_type") == "WEBHOOK"), None) or str(uuid.uuid4())
    node = next((a["id"] for a in flow.get("actions") or [] if a.get("name") == action), None) or str(uuid.uuid4())
    url = "http://localhost:3001/api/v1/hooks/webhook_" + hook
    flow.update({
        "name": name,
        "start": node,
        "actions": [{
            "app_name": app["name"], "app_version": app["app_version"], "app_id": app["id"],
            "id": node, "label": label, "name": action,
            "environment": "Shuffle", "isStartNode": True, "is_valid": True,
            "large_image": app.get("large_image", ""),
            "parameters": [{"name": k, "value": v, "multiline": True, "required": True} for k, v in values.items()],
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
        "type": "webhook", "name": "Webhook_1", "description": name, "id": hook,
        "workflow": flow["id"], "start": node, "environment": "onprem", "auth": "",
    })
    if not rep.get("success"):
        sys.exit(f"The webhook did not start: {json.dumps(rep)[:300]}")
    print(f"{name}: workflow created and webhook started")
    return flow["id"], hook


def test(name, flow_id, hook):
    """Sends a test message: it must appear as a finished run in Shuffle."""
    rep = call("POST", "/hooks/webhook_" + hook, {
        "title": "Installation test message", "rule_id": "0", "all_fields": {"agent": {"name": "none"}},
    }, auth=False)
    run = rep.get("execution_id")
    if not run:
        sys.exit(f"{name}: the webhook does not start a run: {json.dumps(rep)[:300]}")

    def finished():
        runs = call("GET", f"/workflows/{flow_id}/executions")
        return next((e for e in runs if e.get("execution_id") == run and e.get("status") == "FINISHED"), None)

    try:
        return wait_for(name + ", test run", finished, 600)
    except SystemExit as e:
        print("WARNING:", e, "- the webhook answers, but check the run in the Shuffle interface.")
        return None


def sent(run):
    """True if the service accepted the message."""
    try:
        result = json.loads(run["results"][-1]["result"])
        return 200 <= int(result["status"]) < 300
    except (KeyError, IndexError, TypeError, ValueError):
        return False


if "--list" in sys.argv:
    list_runs()
    sys.exit(0)

wait_for("Administrator account", lambda: call("GET", "/getinfo").get("success"), 300)
print("Administrator account: ready")
tools = wait_for("Shuffle Tools app", lambda: find_app("shuffle tools", "repeat_back_to_me", "1.2.0"), 600)
print("Shuffle Tools app:", tools["app_version"])
alerts_id, alerts_hook = create(ALERTS, "Receives Wazuh alerts of level 7 or higher",
                                tools, "repeat_back_to_me", "Show_alert", {"call": "$exec"})
if test(ALERTS, alerts_id, alerts_hook):
    print("Test run: FINISHED")
hooks = ["webhook_" + alerts_hook]

if os.path.exists(NOTIFY_FILE):
    with open(NOTIFY_FILE, encoding="utf-8") as f:
        address = f.read().strip()
    http = wait_for("HTTP app", lambda: find_app("http", "POST", "1.4.0"), 600)
    notify_id, notify_hook = create(NOTIFICATIONS, "Sends a message for Wazuh alerts of level 10 or higher",
                                    http, "POST", "Send_message", notification(address))
    done = test(NOTIFICATIONS, notify_id, notify_hook)
    if done and sent(done):
        print("Test message: sent, check that you received it")
    elif done:
        print("WARNING: the test message was not accepted. Check NOTIFY_URL, and the run in the Shuffle interface.")
    hooks.append("webhook_" + notify_hook)
print(*hooks)
