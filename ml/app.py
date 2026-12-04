"""ML API for the range: score a source IP from its recent Wazuh alerts, and write a
rule-based report (no LLM). Called by Shuffle before asking a human to approve a block.

GET  /health                      no auth
GET  /model                       model metadata + training metrics
POST /score   {"srcip": "...", "minutes": 5}        or {"alerts": [...], "minutes": 5}
POST /report  same body -> score + Korean text report
Auth: header X-API-Key (soc/secrets/ml_api_key) on everything except /health.
"""
from __future__ import annotations

import json
import os
import ssl
import urllib.request
from base64 import b64encode
from datetime import datetime, timedelta, timezone
from ipaddress import ip_address
from pathlib import Path

import joblib
from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

from features import FEATURES, extract, vector

MODEL_DIR = Path(__file__).parent / "model"
BUNDLE = joblib.load(MODEL_DIR / "model.joblib")
MODEL = BUNDLE["model"]
METRICS = json.loads((MODEL_DIR / "metrics.json").read_text())
THRESHOLD = float(os.environ.get("ML_THRESHOLD", "0.5"))
API_KEY = os.environ["ML_API_KEY"]
INDEXER_URL = os.environ.get("INDEXER_URL", "https://wazuh.indexer:9200")
INDEXER_AUTH = "Basic " + b64encode(
    f"{os.environ['INDEXER_USERNAME']}:{os.environ['INDEXER_PASSWORD']}".encode()).decode()
CA_FILE = os.environ.get("INDEXER_CA", "/certs/root-ca.pem")
SSL_CTX = ssl.create_default_context(cafile=CA_FILE)

app = FastAPI(title="ai-cyber-range ML API", version="1.0.0")


def require_key(x_api_key: str = Header(default="")):
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="invalid API key")


class ScoreIn(BaseModel):
    srcip: str | None = None
    # Windows alerts carry the attacker IP in data.win.eventdata.ipAddress, not data.srcip.
    # Shuffle passes both; the effective IP is srcip or (if empty) winip.
    winip: str | None = None
    alerts: list[dict] | None = None
    minutes: float = Field(default=BUNDLE["window_min"], gt=0, le=60)


def fetch_alerts(srcip: str, minutes: float) -> list[dict]:
    since = (datetime.now(timezone.utc) - timedelta(minutes=minutes)).strftime("%Y-%m-%dT%H:%M:%S.000Z")
    # Match the IP in either the Linux field (data.srcip) or the Windows field
    # (data.win.eventdata.ipAddress), so one query covers both scenarios.
    q = {"size": 1000, "sort": [{"timestamp": "desc"}],
         "_source": ["timestamp", "rule.id", "rule.level", "rule.groups", "rule.description",
                     "data.srcip", "data.srcuser", "data.dstuser", "agent.name",
                     "data.win.eventdata.ipAddress", "data.win.eventdata.targetUserName",
                     "data.win.eventdata.subjectUserName"],
         "query": {"bool": {"filter": [{"range": {"timestamp": {"gte": since}}}],
                            "should": [{"term": {"data.srcip": srcip}},
                                       {"term": {"data.win.eventdata.ipAddress": srcip}}],
                            "minimum_should_match": 1}}}
    req = urllib.request.Request(f"{INDEXER_URL}/wazuh-alerts-*/_search", data=json.dumps(q).encode(),
                                 headers={"Content-Type": "application/json", "Authorization": INDEXER_AUTH})
    try:
        with urllib.request.urlopen(req, context=SSL_CTX, timeout=10) as r:
            hits = json.load(r)["hits"]["hits"]
    except Exception as e:  # noqa: BLE001 - report indexer problems to the caller
        raise HTTPException(status_code=502, detail=f"indexer query failed: {type(e).__name__}") from e
    return [h["_source"] for h in hits]


def score(body: ScoreIn) -> dict:
    effective_ip = body.srcip or body.winip  # Windows: srcip is empty, winip holds the attacker IP
    if body.alerts is None and not effective_ip:
        raise HTTPException(status_code=422, detail="give srcip (or winip) or alerts")
    if effective_ip:
        try:
            ip_address(effective_ip)
        except ValueError as e:
            raise HTTPException(status_code=422, detail="srcip/winip is not an IP address") from e
    alerts = body.alerts if body.alerts is not None else fetch_alerts(effective_ip, body.minutes)
    feat = extract(alerts, body.minutes)
    proba = float(MODEL.predict_proba([vector(feat)])[0][1]) if feat["n_alerts"] else 0.0
    agents = sorted({a.get("agent", {}).get("name") for a in alerts if a.get("agent")} - {None})
    return {
        "srcip": effective_ip, "window_min": body.minutes, "alerts_used": len(alerts), "agents": agents,
        "features": feat, "attack_probability": round(proba, 4), "threshold": THRESHOLD,
        "verdict": "attack" if proba >= THRESHOLD else "normal",
        "model": {"type": type(MODEL).__name__, "data": METRICS["data"], "f1_attack": METRICS["f1_attack"]},
    }


def report_text(s: dict) -> str:
    f = s["features"]
    src = s["srcip"] or "(알림 목록)"
    lines = [
        f"[분석 보고서] 출발지 {src}, 최근 {s['window_min']:g}분",
        f"- 관련 경보 {f['n_alerts']}건 (대상 에이전트: {', '.join(s['agents']) or '없음'})",
        f"- 인증 실패 {f['n_auth_fail']}건, 존재하지 않는 사용자 시도 {f['n_invalid_user']}건, "
        f"시도한 사용자명 {f['n_distinct_users']}개, 로그인 성공 {f['n_auth_success']}건",
        f"- 최고 경보 레벨 {f['max_level']}, 분당 경보 {f['alerts_per_min']:g}건",
        f"- 모델 판정: {'공격 의심' if s['verdict'] == 'attack' else '정상 범위'} "
        f"(공격 확률 {s['attack_probability']:.2f}, 기준 {s['threshold']:.2f})",
    ]
    if s["verdict"] == "attack":
        lines.append(f"- 권고: 담당자 승인 후 Active Response(리눅스 firewalld-drop / Windows netsh)로 {src} 차단")
        if f["n_auth_success"]:
            lines.append("- 주의: 로그인 성공 기록이 있다. 계정 탈취 여부를 먼저 확인할 것")
    else:
        lines.append("- 권고: 조치 불필요, 계속 관찰")
    return "\n".join(lines)


@app.get("/health")
def health():
    return {"status": "ok", "model": type(MODEL).__name__, "features": len(FEATURES)}


@app.get("/model", dependencies=[Depends(require_key)])
def model_info():
    return {"features": FEATURES, "threshold": THRESHOLD, "metrics": METRICS}


@app.post("/score", dependencies=[Depends(require_key)])
def score_endpoint(body: ScoreIn):
    return score(body)


@app.post("/report", dependencies=[Depends(require_key)])
def report_endpoint(body: ScoreIn):
    s = score(body)
    return {**s, "report": report_text(s)}
