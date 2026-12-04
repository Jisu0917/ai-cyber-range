#!/usr/bin/env bash
# Read-only: show disk / partition / LVM layout inside a guest.
# Usage (from host): vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-disk.sh'
echo "## lsblk"
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
echo "## partition table (sda)"
sudo parted -s /dev/sda unit GB print free 2>/dev/null | sed -n '1,20p'
if command -v vgs >/dev/null 2>&1; then
  echo "## LVM volume groups (VFree = unallocated space in the VG)"
  sudo vgs
  echo "## LVM logical volumes"
  sudo lvs
fi
echo "## df /"
df -h /
echo "## memory / swap"
free -m
echo "## vm.max_map_count (OpenSearch needs >= 262144)"
sysctl vm.max_map_count
echo "## docker"
command -v docker >/dev/null 2>&1 && docker --version || echo "docker: not installed"
echo "## ansible"
command -v ansible >/dev/null 2>&1 && ansible --version | head -1 || echo "ansible: not installed"
