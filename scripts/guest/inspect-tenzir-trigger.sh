#!/usr/bin/env bash
# Read-only: who asked for Tenzir? Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-tenzir-trigger.sh'
echo "## backend"
docker logs shuffle-backend 2>&1 | grep -iE 'sigma handling|START_TENZIR|detections/|tenzir|lake' | head -10
echo "## orborus"
docker logs shuffle-orborus 2>&1 | grep -iE 'tenzir|START_|lake|sigma|pipeline' | head -15
echo "## orborus env (names only)"
docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' shuffle-orborus | cut -d= -f1 | sort | tr '\n' ' '
echo
