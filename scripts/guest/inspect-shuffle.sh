#!/usr/bin/env bash
# Read-only diagnostics for Shuffle. Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-shuffle.sh'
cd /opt/range/shuffle || exit 1
echo "## restart counts / OOM"
for c in shuffle-backend shuffle-opensearch shuffle-frontend shuffle-orborus shuffle-security; do
  docker inspect -f '{{.Name}} restarts={{.RestartCount}} oomkilled={{.State.OOMKilled}} started={{.State.StartedAt}}' "$c"
done
echo
echo "## backend log: user / login / opensearch related (last 40)"
docker logs shuffle-backend 2>&1 | grep -iE 'user|login|default|admin|opensearch|elastic|error|fail' | grep -viE 'password' | tail -40
echo
echo "## opensearch log: warnings (last 15)"
docker logs shuffle-opensearch 2>&1 | grep -E 'WARN|ERROR|OutOfMemory|circuit' | tail -15
