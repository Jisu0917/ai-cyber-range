#!/usr/bin/env python3
"""Slack <-> Shuffle approval bridge for the range (run on the SOC as root).

Polling model (approach A). The lab network is host-only and isolated, so Slack can never
reach us with an interactive button callback. Instead this bridge only makes OUTBOUND calls
to slack.com (the SOC has NAT internet on VMnet8), which preserves the isolation:

  1) notify  : when a Shuffle execution is WAITING for human approval, post the ML report
               to a Slack channel.
  2) approve : poll Slack for the analyst's decision on that message and feed it back into
               Shuffle (same answer call the CLI `shuffle-soar.py answer` uses).

  Decision signals (analyst does ONE of):
    - react :white_check_mark: (approve / block)  or  :x: (deny / keep open)
    - reply in the message thread: "yes"/"approve"/"block"  or  "no"/"deny"/"reject"

Secrets (read from /vagrant/soc/secrets, git-ignored, never printed):
    slack_bot_token   Slack bot token  (xoxb-...)   scopes: chat:write, reactions:read,
                      channels:history + groups:history  (channels:read to resolve a #name)
    slack_channel     target channel: an id (C0123ABCD) or a name (#soc-alerts); the bot
                      must be invited to it.

Usage:
    sudo bash -c 'LAB_IP=... python3 /vagrant/scripts/guest/slack-soar-bridge.py run'
    python3 slack-soar-bridge.py run [interval_s]   # loop (default 10s)
    python3 slack-soar-bridge.py once               # single poll cycle, then exit
    python3 slack-soar-bridge.py test               # auth.test + channel resolve, no changes
"""
from __future__ import annotations

import importlib.util
import json
import os
import sys
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
SECRETS = "/vagrant/soc/secrets"
STATE_FILE = os.environ.get("SLACK_STATE", "/tmp/range-slack-state.json")
SLACK_API = "https://slack.com/api/"

APPROVE_REACTIONS = {"white_check_mark", "heavy_check_mark", "+1", "thumbsup", "ok_hand"}
DENY_REACTIONS = {"x", "no_entry", "no_entry_sign", "-1", "thumbsdown"}
APPROVE_WORDS = {"yes", "y", "approve", "approved", "block", "ok", "ack"}
DENY_WORDS = {"no", "n", "deny", "denied", "reject", "rejected", "ignore"}


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


# --- reuse shuffle-soar.py (hyphen in the name -> load by path) ----------------------------
def _load_soar():
    spec = importlib.util.spec_from_file_location("shuffle_soar", os.path.join(HERE, "shuffle-soar.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)  # runs module-level setup (reads LAB_IP + Shuffle API key)
    return mod


soar = _load_soar()


# --- secrets -------------------------------------------------------------------------------
def secret(name: str) -> str:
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
                return val.strip()
        except Exception:
            pass
    with open(f"{SECRETS}/{name}", encoding="utf-8") as f:
        return f.read().strip()


TOKEN = secret("slack_bot_token")
CHANNEL_RAW = secret("slack_channel")


# --- Slack web API (outbound only) ---------------------------------------------------------
def slack(method: str, **params) -> dict:
    data = urllib.parse.urlencode({k: v for k, v in params.items() if v is not None}).encode()
    req = urllib.request.Request(SLACK_API + method, data=data,
                                 headers={"Authorization": f"Bearer {TOKEN}",
                                          "Content-Type": "application/x-www-form-urlencoded"})
    with urllib.request.urlopen(req, timeout=30) as r:
        res = json.loads(r.read())
    if not res.get("ok"):
        raise RuntimeError(f"slack {method} failed: {res.get('error')}")
    return res


def resolve_channel(raw: str) -> str:
    """Accept a channel id (C.../G...) as is; look up a #name via conversations.list."""
    name = raw.strip().lstrip("#")
    if raw.strip()[:1] in ("C", "G") and " " not in raw.strip():
        return raw.strip()
    cursor = ""
    while True:
        res = slack("conversations.list", types="public_channel,private_channel",
                    limit=200, cursor=cursor or None)
        for c in res.get("channels", []):
            if c.get("name") == name:
                return c["id"]
        cursor = (res.get("response_metadata") or {}).get("next_cursor") or ""
        if not cursor:
            raise RuntimeError(f"channel '{raw}' not found (is the bot invited?)")


# --- state (which executions we already posted / resolved) ---------------------------------
def load_state() -> dict:
    try:
        with open(STATE_FILE, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {"posted": {}, "handled": []}


def save_state(st: dict) -> None:
    try:
        with open(STATE_FILE, "w", encoding="utf-8") as f:
            json.dump(st, f)
    except OSError as e:
        log(f"warn: cannot save state ({e})")


# --- Shuffle side (reuse shuffle-soar.py) --------------------------------------------------
def ml_report(ex: dict) -> str:
    r = soar.result_of(ex, "ml_report")
    if not r:
        return "(no ML report yet)"
    try:
        body = json.loads(r["result"]).get("body")
        body = json.loads(body) if isinstance(body, str) else body
        return body.get("report") if isinstance(body, dict) else str(body)
    except Exception:  # noqa: BLE001
        return str(r.get("result"))[:800]


def answer(wf: dict, ex: dict, yes: bool) -> None:
    approval = next(t for t in wf["triggers"] if t["trigger_type"] == "USERINPUT")
    q = urllib.parse.urlencode({"authorization": ex["authorization"],
                                "reference_execution": ex["execution_id"],
                                "answer": "true" if yes else "false",
                                "start": approval["id"]})
    soar.api("GET", f"/api/v1/workflows/{wf['id']}/execute?{q}")


# --- decision reading (reactions + threaded replies) ---------------------------------------
def read_decision(channel: str, ts: str):
    """Return True (approve), False (deny), or None (no decision yet)."""
    try:
        msg = slack("reactions.get", channel=channel, timestamp=ts).get("message", {})
        names = {r.get("name") for r in msg.get("reactions", [])}
        if names & APPROVE_REACTIONS:
            return True
        if names & DENY_REACTIONS:
            return False
    except RuntimeError as e:
        log(f"warn: reactions.get: {e}")
    try:
        replies = slack("conversations.replies", channel=channel, ts=ts, limit=50).get("messages", [])
        for m in replies[1:]:  # [0] is the bot's own parent message
            if m.get("bot_id"):
                continue
            words = {w.strip(".,!:").lower() for w in (m.get("text") or "").split()}
            if words & APPROVE_WORDS:
                return True
            if words & DENY_WORDS:
                return False
    except RuntimeError as e:
        log(f"warn: conversations.replies: {e}")
    return None


# --- one poll cycle ------------------------------------------------------------------------
def poll_once(channel: str, st: dict) -> None:
    wf = soar.find_workflow()
    if not wf:
        log("workflow not imported yet (run shuffle-soar.py import); skipping")
        return
    exs = {e["execution_id"]: e for e in soar.executions(wf)}
    waiting = {eid: e for eid, e in exs.items() if e.get("status") == "WAITING"}

    # 1) notify: post any new WAITING execution
    for eid, ex in waiting.items():
        if eid in st["posted"] or eid in st["handled"]:
            continue
        text = (":rotating_light: *Range auto-block - approval needed*\n```\n"
                + ml_report(ex).strip()
                + "\n```\nReact :white_check_mark: to *block* or :x: to *allow*, "
                  "or reply `yes`/`no` in this thread.")
        res = slack("chat.postMessage", channel=channel, text=text, unfurl_links="false")
        st["posted"][eid] = res["ts"]
        save_state(st)
        log(f"posted approval request for execution {eid}")

    # 2) approve: read decisions for posted-but-unresolved executions
    for eid, ts in list(st["posted"].items()):
        if eid in st["handled"]:
            continue
        if eid not in waiting:
            # resolved outside Slack (web UI / CLI) or expired
            status = exs.get(eid, {}).get("status", "GONE")
            slack("chat.postMessage", channel=channel, thread_ts=ts,
                  text=f":information_source: resolved outside Slack (status={status}).")
            st["handled"].append(eid)
            save_state(st)
            log(f"execution {eid} resolved elsewhere (status={status})")
            continue
        decision = read_decision(channel, ts)
        if decision is None:
            continue
        answer(wf, waiting[eid], decision)
        st["handled"].append(eid)
        save_state(st)
        note = (":white_check_mark: *Approved* - blocking the attacker (Active Response)."
                if decision else ":x: *Denied* - no block applied.")
        slack("chat.postMessage", channel=channel, thread_ts=ts, text=note)
        log(f"execution {eid} -> {'APPROVE' if decision else 'DENY'}")


def main() -> None:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "run"
    if cmd == "test":
        who = slack("auth.test")
        ch = resolve_channel(CHANNEL_RAW)
        log(f"auth ok: team={who.get('team')} bot={who.get('user')}")
        log(f"channel resolved: {CHANNEL_RAW} -> {ch}")
        log(f"Shuffle={soar.SHUFFLE} LAB_IP={soar.LAB_IP}")
        return
    channel = resolve_channel(CHANNEL_RAW)
    st = load_state()
    if cmd == "once":
        poll_once(channel, st)
        return
    interval = int(sys.argv[2]) if len(sys.argv) > 2 else 10
    log(f"bridge running: channel={channel} interval={interval}s Shuffle={soar.SHUFFLE}")
    while True:
        try:
            poll_once(channel, st)
        except Exception as e:  # noqa: BLE001  keep the loop alive across transient errors
            log(f"cycle error: {e}")
        time.sleep(interval)


if __name__ == "__main__":
    main()
