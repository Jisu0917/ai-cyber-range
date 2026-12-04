#!/usr/bin/env bash
# Read-only checks after stage 5a (base, disk, docker). Prints PASS/FAIL per item.
# Usage: vagrant ssh soc -c 'bash /vagrant/scripts/guest/verify-soc-base.sh'
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }

echo "## values"
echo "timezone       : $(timedatectl show -p Timezone --value)"
echo "root fs        : $(df -h / | awk 'NR==2{print $2" total, "$4" free"}')"
echo "VG free        : $(sudo vgs --noheadings -o vg_free | xargs)"
echo "max_map_count  : $(sysctl -n vm.max_map_count)"
echo "swappiness     : $(sysctl -n vm.swappiness)"
echo "docker         : $(docker --version)"
echo "compose        : $(docker compose version)"
echo "vagrant groups : $(id -nG vagrant)"
echo
echo "## checks"
check "timezone is Asia/Seoul"            '[ "$(timedatectl show -p Timezone --value)" = "Asia/Seoul" ]'
check "chrony active"                     'systemctl is-active --quiet chrony'
check "root fs >= 55G"                    '[ $(df -BG --output=size / | tail -1 | tr -dc 0-9) -ge 55 ]'
check "vm.max_map_count >= 262144"        '[ $(sysctl -n vm.max_map_count) -ge 262144 ]'
check "sysctl persisted in /etc/sysctl.d" 'grep -q max_map_count /etc/sysctl.d/90-range.conf'
check "docker service active+enabled"     'systemctl is-active --quiet docker && systemctl is-enabled --quiet docker'
check "vagrant in docker group"           'id -nG vagrant | grep -qw docker'
check "docker run hello-world"            'sudo docker run --rm hello-world'
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
