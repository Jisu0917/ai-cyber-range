"""Turn the Wazuh alerts of ONE source IP in a time window into a fixed feature vector.

Used by both train.py (on synthetic windows) and app.py (on real alerts from the indexer),
so the model always sees features computed the same way.
"""
from __future__ import annotations

FEATURES = [
    "n_alerts",          # all alerts with this srcip in the window
    "n_auth_fail",       # authentication_failed / invalid_login groups
    "n_invalid_user",    # login attempts with a user that does not exist (sshd 5710)
    "n_distinct_users",  # distinct user names tried
    "n_auth_success",    # authentication_success group
    "max_level",         # highest Wazuh rule level
    "n_distinct_rules",  # distinct rule ids
    "fail_ratio",        # n_auth_fail / n_alerts
    "alerts_per_min",    # n_alerts / window minutes
]

FAIL_GROUPS = {"authentication_failed", "invalid_login", "authentication_failures"}
SUCCESS_GROUPS = {"authentication_success"}
INVALID_USER_RULES = {"5710", "5712"}


def _get(d: dict, path: str, default=None):
    for part in path.split("."):
        if not isinstance(d, dict) or part not in d:
            return default
        d = d[part]
    return d


def extract(alerts: list[dict], window_min: float) -> dict:
    """alerts: Wazuh alert documents (as stored in wazuh-alerts-*)."""
    n = len(alerts)
    fails = invalid = success = 0
    users: set[str] = set()
    rules: set[str] = set()
    max_level = 0
    for a in alerts:
        groups = set(_get(a, "rule.groups", []) or [])
        rid = str(_get(a, "rule.id", ""))
        rules.add(rid)
        max_level = max(max_level, int(_get(a, "rule.level", 0) or 0))
        if groups & FAIL_GROUPS:
            fails += 1
        if groups & SUCCESS_GROUPS:
            success += 1
        if rid in INVALID_USER_RULES:
            invalid += 1
        # Linux: data.srcuser/dstuser; Windows: data.win.eventdata.targetUserName/subjectUserName.
        user = (_get(a, "data.srcuser") or _get(a, "data.dstuser")
                or _get(a, "data.win.eventdata.targetUserName")
                or _get(a, "data.win.eventdata.subjectUserName"))
        if user and user not in ("-", "ANONYMOUS LOGON"):
            users.add(str(user))
    return {
        "n_alerts": n,
        "n_auth_fail": fails,
        "n_invalid_user": invalid,
        "n_distinct_users": len(users),
        "n_auth_success": success,
        "max_level": max_level,
        "n_distinct_rules": len(rules),
        "fail_ratio": round(fails / n, 4) if n else 0.0,
        "alerts_per_min": round(n / window_min, 4) if window_min else float(n),
    }


def vector(feat: dict) -> list[float]:
    return [float(feat[k]) for k in FEATURES]
