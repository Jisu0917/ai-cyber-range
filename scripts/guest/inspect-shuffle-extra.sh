#!/usr/bin/env bash
# Read-only: what extra containers/images did Shuffle create by itself?
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-shuffle-extra.sh'
echo "## containers not defined in our compose files"
docker ps -a --format '{{.Names}}|{{.Image}}|{{.Status}}|{{.CreatedAt}}' | grep -vE '^(shuffle-(backend|frontend|orborus|opensearch|security)|wazuh-)'
echo
echo "## images on the SOC"
docker images --format '{{.Repository}}:{{.Tag}}|{{.Size}}|{{.CreatedSince}}' | sort
echo
echo "## disk used by docker"
docker system df
echo
echo "## backend log: tenzir"
docker logs shuffle-backend 2>&1 | grep -i tenzir | tail -10
echo
echo "## backend/orborus log: app download / build / pull (last 15)"
( docker logs shuffle-backend 2>&1; docker logs shuffle-orborus 2>&1 ) | grep -iE 'build|pull|download|app_sdk|429|too many' | tail -15
