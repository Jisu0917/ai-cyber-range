"""Train the SSH-attack classifier on SYNTHETIC 5-minute windows (fixed seed = reproducible).

Why synthetic: a short-lived lab has no real "normal" traffic history. The generator encodes
typical patterns of each behaviour; real alerts from the Kali attack are used only to check
the deployed model (scripts/guest/verify-ml.sh), never for training.

Classes: 0 = normal, 1 = attack.
Run: python train.py  -> model/model.joblib, model/metrics.json
"""
from __future__ import annotations

import json
import random
from pathlib import Path

import joblib
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import classification_report, confusion_matrix
from sklearn.model_selection import train_test_split

from features import FEATURES, vector

SEED = 42
WINDOW_MIN = 5
N_PER_SCENARIO = 1500
OUT = Path(__file__).parent / "model"


def window(fails, invalid, users, success, max_level, extra_rules=0, other=0):
    n = fails + success + other
    return {
        "n_alerts": n,
        "n_auth_fail": fails,
        "n_invalid_user": min(invalid, fails),
        "n_distinct_users": users,
        "n_auth_success": success,
        "max_level": max_level,
        "n_distinct_rules": max(1, min(n, 1 + extra_rules)),
        "fail_ratio": round(fails / n, 4) if n else 0.0,
        "alerts_per_min": round(n / WINDOW_MIN, 4),
    }


def scenarios(r: random.Random):
    """Each yields (feature dict, label, scenario name)."""
    # --- normal ---
    def normal_login():          # a user logs in a few times, maybe one typo
        f = r.randint(0, 2)
        return window(f, 0, 1, r.randint(1, 5), r.choice([3, 3, 5]), r.randint(0, 2), r.randint(0, 3)), 0
    def admin_typos():           # admin mistypes several times, then succeeds
        f = r.randint(2, 6)
        return window(f, 0, r.randint(1, 2), r.randint(1, 3), 5, r.randint(1, 3), r.randint(0, 2)), 0
    def wrong_username():        # someone types a wrong user name once or twice
        f = r.randint(1, 3)
        return window(f, r.randint(1, f), r.randint(1, 2), r.randint(0, 2), 5, r.randint(1, 3)), 0
    def system_noise():          # non-auth alerts (sudo, service restarts, syscheck)
        return window(0, 0, r.randint(0, 2), r.randint(0, 2), r.randint(2, 7), r.randint(1, 5), r.randint(1, 15)), 0
    # --- attack ---
    def brute_force():           # many attempts, mostly invalid users, no success
        f = r.randint(20, 400)
        return window(f, int(f * r.uniform(0.4, 1.0)), r.randint(1, 60), r.choice([0] * 9 + [1]), 10, r.randint(3, 6)), 1
    def slow_brute():            # low and slow: under the 5712 threshold
        f = r.randint(6, 18)
        return window(f, int(f * r.uniform(0.3, 1.0)), r.randint(3, 12), 0, r.choice([5, 5, 10]), r.randint(2, 4)), 1
    def spray():                 # password spraying: many users, 1-2 tries each
        u = r.randint(8, 60)
        f = u * r.randint(1, 2)
        return window(f, int(f * r.uniform(0.0, 0.6)), u, 0, r.choice([5, 10]), r.randint(2, 5)), 1
    def targeted_root():         # one real account hammered
        f = r.randint(10, 150)
        return window(f, 0, 1, r.choice([0] * 19 + [1]), 10, r.randint(2, 4)), 1

    return [normal_login, admin_typos, wrong_username, system_noise,
            brute_force, slow_brute, spray, targeted_root]


def main():
    r = random.Random(SEED)
    X, y, names = [], [], []
    for gen in scenarios(r):
        for _ in range(N_PER_SCENARIO):
            feat, label = gen()
            X.append(vector(feat)); y.append(label); names.append(gen.__name__)
    X_tr, X_te, y_tr, y_te = train_test_split(X, y, test_size=0.25, random_state=SEED, stratify=y)
    model = RandomForestClassifier(n_estimators=150, max_depth=8, random_state=SEED, n_jobs=1)
    model.fit(X_tr, y_tr)
    pred = model.predict(X_te)
    report = classification_report(y_te, pred, target_names=["normal", "attack"], output_dict=True)
    cm = confusion_matrix(y_te, pred).tolist()
    importances = dict(sorted(zip(FEATURES, (round(float(v), 4) for v in model.feature_importances_)),
                              key=lambda kv: -kv[1]))
    OUT.mkdir(exist_ok=True)
    joblib.dump({"model": model, "features": FEATURES, "window_min": WINDOW_MIN, "seed": SEED}, OUT / "model.joblib")
    metrics = {
        "data": "synthetic", "seed": SEED, "window_min": WINDOW_MIN,
        "samples": len(y), "train": len(y_tr), "test": len(y_te),
        "scenarios": sorted(set(names)),
        "accuracy": round(report["accuracy"], 4),
        "precision_attack": round(report["attack"]["precision"], 4),
        "recall_attack": round(report["attack"]["recall"], 4),
        "f1_attack": round(report["attack"]["f1-score"], 4),
        "confusion_matrix [[TN, FP], [FN, TP]]": cm,
        "feature_importance": importances,
    }
    (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2, ensure_ascii=False))
    print(json.dumps(metrics, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
