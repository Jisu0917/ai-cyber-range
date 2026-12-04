#!/usr/bin/env bash
# Read-only: count recent Windows 4625 (failed logon) alerts and show which Wazuh rules
# fired for range-win in the last 20 minutes, grouped by rule id (to find the brute-force rule).
set -e
I=$(sudo docker ps -qf name=wazuh.indexer)
ADMIN_PW="$(sudo cat /vagrant/soc/secrets/wazuh_admin_password).Aa9"
q() { sudo docker exec "$I" curl -s -k -u "admin:$ADMIN_PW" "https://localhost:9200/wazuh-alerts-*/_search" -H 'Content-Type: application/json' -d "$1"; }

echo "== 4625 (failed logon) alerts, range-win, 20m =="
q '{"size":0,"query":{"bool":{"must":[{"term":{"agent.name":"range-win"}},{"term":{"data.win.system.eventID":"4625"}}],"filter":[{"range":{"timestamp":{"gte":"now-20m"}}}]}}}' \
  | python3 -c 'import sys,json;print("  count:",json.load(sys.stdin)["hits"]["total"]["value"])'

echo "== rules fired for range-win, 20m (grouped by rule.id) =="
q '{"size":0,"query":{"bool":{"must":[{"term":{"agent.name":"range-win"}}],"filter":[{"range":{"timestamp":{"gte":"now-20m"}}}]}},"aggs":{"by_rule":{"terms":{"field":"rule.id","size":30,"order":{"_key":"asc"}},"aggs":{"lvl":{"max":{"field":"rule.level"}},"desc":{"top_hits":{"size":1,"_source":["rule.description"]}}}}}}' \
  | python3 -c '
import sys,json
d=json.load(sys.stdin)
for b in d["aggregations"]["by_rule"]["buckets"]:
    desc=b["desc"]["hits"]["hits"][0]["_source"]["rule"]["description"][:60]
    print("  rule %-7s level %-2s x%-4s %s" % (b["key"], int(b["lvl"]["value"]), b["doc_count"], desc))
'

echo "== source-IP fields in one 60122 and one 60204 (for Active Response targeting) =="
for RID in 60122 60204; do
  echo "  -- rule $RID --"
  q "{\"size\":1,\"sort\":[{\"timestamp\":\"desc\"}],\"query\":{\"bool\":{\"must\":[{\"term\":{\"agent.name\":\"range-win\"}},{\"term\":{\"rule.id\":\"$RID\"}}],\"filter\":[{\"range\":{\"timestamp\":{\"gte\":\"now-25m\"}}}]}}}" \
  | python3 -c '
import sys,json
h=json.load(sys.stdin)["hits"]["hits"]
if not h: print("    (none)"); sys.exit()
s=h[0]["_source"]
print("    data.srcip        :", s.get("data",{}).get("srcip","(absent)"))
w=s.get("data",{}).get("win",{}).get("eventdata",{})
print("    win.eventdata.ipAddress   :", w.get("ipAddress","(absent)"))
print("    win.eventdata.ipPort      :", w.get("ipPort","(absent)"))
print("    win.eventdata.workstationName:", w.get("workstationName","(absent)"))
'
done

echo "== level>=10 alerts for range-win, 20m (brute-force candidates) =="
q '{"size":10,"sort":[{"timestamp":"desc"}],"_source":["rule.id","rule.level","rule.description","data.srcip"],"query":{"bool":{"must":[{"term":{"agent.name":"range-win"}},{"range":{"rule.level":{"gte":10}}}],"filter":[{"range":{"timestamp":{"gte":"now-20m"}}}]}}}' \
  | python3 -c '
import sys,json
d=json.load(sys.stdin)
print("  count:",d["hits"]["total"]["value"])
for h in d["hits"]["hits"]:
    s=h["_source"];r=s["rule"]
    print("  level %-2s rule %-7s srcip %-15s %s" % (r.get("level"),r.get("id"),s.get("data",{}).get("srcip","-"),r.get("description","")[:60]))
'
