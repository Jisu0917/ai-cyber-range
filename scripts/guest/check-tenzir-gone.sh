#!/usr/bin/env bash
# Read-only TS-020 check: Tenzir must stay gone while orborus keeps running.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/check-tenzir-gone.sh'
echo "## orborus uptime"
docker ps --format '{{.Names}}  {{.Status}}' | grep orborus
echo "## tenzir containers : $(docker ps -aq --filter name=tenzir | wc -l)"
echo "## tenzir images     : $(docker images -q tenzir/tenzir | wc -l)"
echo "## orborus log lines 'Pulling image tenzir' since start: $(docker logs shuffle-orborus 2>&1 | grep -ci 'pulling image tenzir')"
echo
echo "## images on the SOC"
docker images --format '{{.Repository}}:{{.Tag}}|{{.Size}}' | sort
echo
echo "## disk used by docker"
docker system df
