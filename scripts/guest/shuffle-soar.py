#!/usr/bin/env python3
"""Shuffle auto-block workflow for the range (run on the SOC as root).

  import            create the workflow + webhook if missing (idempotent), print JSON
  pending           list executions waiting for approval, with the ML report
  answer ID yes|no  approve (block) or reject a waiting execution
  last [N]          show the N latest executions with each step's status
  abort ID          abort a stuck execution

Workflow: Webhook (Wazuh alert) -> ml_report (ML API /report) -> approval (User Input, a human
decides) -> wazuh_auth (Wazuh API token) -> wazuh_block (PUT /active-response firewalld-drop).
Secrets are read from /vagrant/soc/secrets and never printed.
"""
from __future__ import annotations

import json
import os
import sys
import urllib.parse
import urllib.request
import uuid


def _resolve_lab_ip() -> str:
    """Lab IP is per-machine (the host-only subnet differs per laptop, see TS-008).
    Resolve it so this script never hardcodes a subnet:
      1) LAB_IP environment variable (set by the soar Ansible role), else
      2) /vagrant/soc/secrets/lab_ip (written by the soar role, for manual CLI runs), else
      3) a last-resort fallback.
    """
    env = os.environ.get("LAB_IP")
    if env and env.strip():
        return env.strip()
    try:
        with open("/vagrant/soc/secrets/lab_ip", encoding="utf-8") as f:
            val = f.read().strip()
            if val:
                return val
    except OSError:
        pass
    return "192.168.3.10"


LAB_IP = _resolve_lab_ip()
SHUFFLE = f"http://{LAB_IP}:5001"
WF_NAME = "range-auto-block (Wazuh -> ML -> approval -> Active Response)"
# Bump when build_workflow() changes: import updates an existing workflow whose description
# lacks this marker (and reuses its webhook id so the ossec.conf hook_url stays valid).
WF_VERSION = "v7-uname-branch"
SECRETS = "/vagrant/soc/secrets"


def secret(name: str, suffix: str = "") -> str:
    """Read a secret value. When access control is on (VAULT_ADDR + VAULT_TOKEN in the env), read
    it from Vault (secret/range/<name>); otherwise, or on any Vault error, fall back to the
    git-ignored file in /vagrant/soc/secrets. The value is never printed."""
    addr = os.environ.get("VAULT_ADDR")
    token = os.environ.get("VAULT_TOKEN")
    if addr and token:
        try:
            req = urllib.request.Request(
                f"{addr.rstrip('/')}/v1/secret/data/range/{name}",
                headers={"X-Vault-Token": token})
            with urllib.request.urlopen(req, timeout=3) as resp:
                val = json.load(resp)["data"]["data"].get("value")
            if val:
                return val.strip() + suffix
        except Exception:
            pass
    with open(f"{SECRETS}/{name}") as f:
        return f.read().strip() + suffix


def _api_key() -> str:
    # Shuffle registers the admin API key in UUID form (36 chars). Our secret is a 32-char hex
    # string, so shape it 8-4-4-4-12 to match what the shuffle Ansible role seeds (TS-024);
    # a key already stored in UUID form (or any non-hex form) is used as is.
    k = secret("shuffle_api_key").strip()
    if len(k) == 32 and all(c in "0123456789abcdefABCDEF" for c in k):
        k = k.lower()
        return f"{k[0:8]}-{k[8:12]}-{k[12:16]}-{k[16:20]}-{k[20:32]}"
    return k


KEY = _api_key()


def api(method: str, path: str, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(SHUFFLE + path, data=data, method=method,
                                 headers={"Authorization": f"Bearer {KEY}", "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        raw = r.read()
    return json.loads(raw) if raw else {}


def app_id(name: str, version: str) -> str:
    for a in api("GET", "/api/v1/apps"):
        if a["name"].lower() == name.lower() and a["app_version"] == version:
            return a["id"]
    raise SystemExit(f"app {name} {version} not found in Shuffle")


def p(name, value):
    return {"name": name, "value": value, "variant": "STATIC_VALUE"}


def build_workflow(hook_id: str | None = None) -> dict:
    http = app_id("http", "1.4.0")
    ids = {k: str(uuid.uuid4()) for k in ("hook", "ml", "approval", "auth", "agent_os", "block_win", "block_lin")}
    if hook_id:
        ids["hook"] = hook_id  # keep the webhook id so the ossec.conf hook_url stays valid
    ml_key = secret("ml_api_key")
    wazuh_pw = secret("wazuh_api_password", ".Aa9")
    ar_url = f"https://{LAB_IP}:55000/active-response?agents_list=$exec.all_fields.agent.id"
    # Wazuh API os.platform: "windows" on the Windows agent, otherwise a Linux id ("rocky", "ubuntu").
    # Use the list path (.#.) + contains: Shuffle branch conditions did not resolve a .0. index (it
    # came back empty, so an "equals" test always failed and everything routed to the Linux branch).
    os_path = "$agent_os.body.data.affected_items.#.os.platform"
    uname_path = "$agent_os.body.data.affected_items.#.os.uname"
    # Attacker IP: Linux alerts use data.srcip; Windows (4625) uses data.win.eventdata.ipAddress.
    lin_ip = "$exec.all_fields.data.srcip"
    win_ip = "$exec.all_fields.data.win.eventdata.ipAddress"

    def http_action(aid, label, method, params, x, y=200):
        return {"app_name": "http", "app_version": "1.4.0", "app_id": http, "id": aid, "name": method,
                "label": label, "environment": "Shuffle", "is_valid": True, "isStartNode": aid == ids["ml"],
                "parameters": params, "position": {"x": x, "y": y}}

    def block_action(aid, label, command, srcip, y):
        return http_action(aid, label, "PUT", [
            p("url", ar_url),
            p("headers", "Authorization: Bearer $wazuh_auth.body\nContent-Type: application/json"),
            p("body", '{"command": "!' + command + '", "alert": {"data": {"srcip": "' + srcip + '"}}}'),
            p("verify", "false")], 1000, y)

    actions = [
        http_action(ids["ml"], "ml_report", "POST", [
            p("url", f"http://{LAB_IP}:8000/report"),
            p("headers", f"X-API-Key: {ml_key}\nContent-Type: application/json"),
            p("body", '{"srcip": "' + lin_ip + '", "winip": "' + win_ip + '", "minutes": 5}'),
            p("verify", "false")], 200),
        http_action(ids["auth"], "wazuh_auth", "POST", [
            p("url", f"https://{LAB_IP}:55000/security/user/authenticate?raw=true"),
            p("username", "wazuh-wui"), p("password", wazuh_pw), p("verify", "false")], 600),
        # Which OS is the agent that saw the attack? Decides the Active Response command below.
        http_action(ids["agent_os"], "agent_os", "GET", [
            p("url", f"https://{LAB_IP}:55000/agents?agents_list=$exec.all_fields.agent.id&select=os.platform,os.uname"),
            p("headers", "Authorization: Bearer $wazuh_auth.body"),
            p("verify", "false")], 800),
        # Windows -> netsh.exe AR (default command on the manager); Linux -> firewalld-drop.
        # Each uses the attacker IP from its own alert shape.
        block_action(ids["block_win"], "wazuh_block_win", "netsh", win_ip, 80),
        block_action(ids["block_lin"], "wazuh_block_linux", "firewalld-drop", lin_ip, 320),
    ]
    triggers = [
        {"app_name": "Webhook", "app_version": "1.0.0", "id": ids["hook"], "name": "Webhook",
         "label": "wazuh_alert", "environment": "onprem", "trigger_type": "WEBHOOK", "is_valid": True,
         "parameters": [], "position": {"x": 0, "y": 200}},
        {"app_name": "User Input", "app_version": "1.0.0", "id": ids["approval"], "name": "User Input",
         "label": "approval", "environment": "Shuffle", "trigger_type": "USERINPUT", "is_valid": True,
         "parameters": [p("alertinfo", "## 차단 승인 요청\n\n$ml_report.body.report"), p("options", "boolean"),
                        p("type", ""), p("email", ""), p("sms", ""), p("subflow", ""), p("subflow_failure", "")],
         "position": {"x": 400, "y": 200}},
    ]

    def cond(op, left, right):
        # Each condition needs its own id, or Shuffle collapses a branch's list down to one.
        return {"id": str(uuid.uuid4()), "source": p("source", left),
                "destination": p("destination", right), "condition": p("condition", op)}

    def branch(s, d, conds=None):
        # Shuffle runs a branch when AT LEAST ONE of its conditions is true (OR).
        b = {"id": str(uuid.uuid4()), "source_id": s, "destination_id": d}
        if conds:
            b["conditions"] = conds
        return b

    # Shuffle branch conditions proved finicky: "does not contain" never matched, and a branch
    # keeps only ONE condition. So use a single "contains" per branch on mutually exclusive fields:
    #   Windows -> os.platform contains "windows";  Linux -> os.uname contains "Linux" (e.g.
    #   "Linux |range-rocky |4.18...."). A Windows uname has no "Linux", a Linux platform no "windows".

    return {
        "name": WF_NAME,
        "description": f"[{WF_VERSION}] Wazuh level>=10 brute-force alert -> ML API report -> human approval "
                       "-> OS-aware Wazuh Active Response (Windows: netsh, Linux: firewalld-drop) on the "
                       "agent that saw the attack",
        "start": ids["ml"], "is_valid": True, "execution_environment": "onprem",
        "actions": actions, "triggers": triggers,
        "branches": [
            branch(ids["hook"], ids["ml"]), branch(ids["ml"], ids["approval"]),
            branch(ids["approval"], ids["auth"]), branch(ids["auth"], ids["agent_os"]),
            branch(ids["agent_os"], ids["block_win"], [cond("contains", os_path, "windows")]),
            branch(ids["agent_os"], ids["block_lin"], [cond("contains", uname_path, "Linux")]),
        ],
    }


def find_workflow():
    for w in api("GET", "/api/v1/workflows"):
        if w.get("name") == WF_NAME:
            return w
    return None


def cmd_import():
    changed = False
    wf = find_workflow()
    if wf is None:
        wf = api("POST", "/api/v1/workflows", build_workflow())
        wf = api("GET", f"/api/v1/workflows/{wf['id']}")
        changed = True
    elif WF_VERSION not in (wf.get("description") or ""):
        # Workflow exists but is an older definition: update it in place, keeping the webhook id.
        old_hook = next(t for t in wf["triggers"] if t["trigger_type"] == "WEBHOOK")
        new_def = build_workflow(hook_id=old_hook["id"])
        new_def["id"] = wf["id"]
        api("PUT", f"/api/v1/workflows/{wf['id']}", new_def)
        wf = api("GET", f"/api/v1/workflows/{wf['id']}")
        changed = True
    hook = next(t for t in wf["triggers"] if t["trigger_type"] == "WEBHOOK")
    if hook.get("status") != "running":
        api("POST", "/api/v1/hooks/new", {"name": "wazuh_alert", "type": "webhook", "id": hook["id"],
                                          "workflow": wf["id"], "start": wf["start"], "environment": "onprem",
                                          "auth": "", "version_timeout": 15})
        changed = True
    print(json.dumps({"changed": changed, "workflow_id": wf["id"], "hook_id": hook["id"],
                      "hook_url": f"{SHUFFLE}/api/v1/hooks/webhook_{hook['id']}"}))


def executions(wf):
    res = api("GET", f"/api/v1/workflows/{wf['id']}/executions")
    return res if isinstance(res, list) else res.get("executions", [])


def result_of(ex, label):
    for r in ex.get("results") or []:
        if (r.get("action") or {}).get("label") == label:
            return r
    return None


def cmd_pending():
    wf = find_workflow() or sys.exit("workflow not imported")
    rows = 0
    for ex in executions(wf):
        if ex.get("status") != "WAITING":
            continue
        rows += 1
        print(f"execution {ex['execution_id']}  status=WAITING  started={ex.get('started_at')}")
        ml = result_of(ex, "ml_report")
        report = None
        if ml:
            try:
                body = json.loads(ml["result"]).get("body")
                body = json.loads(body) if isinstance(body, str) else body
                report = body.get("report") if isinstance(body, dict) else str(body)
            except Exception:  # noqa: BLE001
                report = str(ml.get("result"))[:500]
        print("  " + (report or "(no ML report)").replace("\n", "\n  "))
    if not rows:
        print("no executions waiting for approval")


def cmd_last(n: int = 1):
    wf = find_workflow() or sys.exit("workflow not imported")
    exs = sorted(executions(wf), key=lambda e: e.get("started_at", 0), reverse=True)[:n]
    for ex in exs:
        print(f"execution {ex['execution_id']}  status={ex.get('status')}  started={ex.get('started_at')}")
        for r in ex.get("results") or []:
            label = (r.get("action") or {}).get("label")
            res = str(r.get("result", ""))
            if label == "wazuh_auth":
                res = "(token hidden)" if r.get("status") == "SUCCESS" else res[:200]
            print(f"  - {label:<12} {r.get('status'):<10} {res[:300]}")


def cmd_answer(exec_id: str, yes: bool):
    wf = find_workflow() or sys.exit("workflow not imported")
    ex = next((e for e in executions(wf) if e["execution_id"] == exec_id), None) or sys.exit("execution not found")
    approval = next(t for t in wf["triggers"] if t["trigger_type"] == "USERINPUT")
    q = urllib.parse.urlencode({"authorization": ex["authorization"], "reference_execution": exec_id,
                                "answer": "true" if yes else "false", "start": approval["id"]})
    print(json.dumps(api("GET", f"/api/v1/workflows/{wf['id']}/execute?{q}"))[:300])


def cmd_abort(exec_id: str):
    wf = find_workflow() or sys.exit("workflow not imported")
    print(json.dumps(api("GET", f"/api/v1/workflows/{wf['id']}/executions/{exec_id}/abort"))[:300])


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "import":
        cmd_import()
    elif len(sys.argv) >= 2 and sys.argv[1] == "pending":
        cmd_pending()
    elif len(sys.argv) >= 2 and sys.argv[1] == "last":
        cmd_last(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    elif len(sys.argv) == 3 and sys.argv[1] == "abort":
        cmd_abort(sys.argv[2])
    elif len(sys.argv) == 4 and sys.argv[1] == "answer" and sys.argv[3] in ("yes", "no"):
        cmd_answer(sys.argv[2], sys.argv[3] == "yes")
    else:
        sys.exit(__doc__)
