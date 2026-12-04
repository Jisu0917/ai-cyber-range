#!/usr/bin/env bash
# Read-only memory snapshot of the SOC guest and its containers.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/soc-mem.sh'
echo "## SOC guest ($(nproc) vCPU)"
free -m | head -2
echo
echo "## containers"
docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}'
total=$(docker stats --no-stream --format '{{.MemUsage}}' | awk '{v=$1; if (v ~ /GiB/) {sub("GiB","",v); s+=v*1024} else if (v ~ /MiB/) {sub("MiB","",v); s+=v} else if (v ~ /KiB/) {sub("KiB","",v); s+=v/1024}} END {printf "%.0f", s}')
echo "containers total: ${total} MiB"
echo
echo "## OOM kills since boot (expect 0)"
dmesg 2>/dev/null | grep -ci 'out of memory\|oom-kill'
echo "## container restarts (expect all 0)"
docker inspect -f '{{.Name}} restarts={{.RestartCount}} oomkilled={{.State.OOMKilled}}' $(docker ps -q)
