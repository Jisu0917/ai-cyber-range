#!/usr/bin/env bash
# v2 (lite GUI): light XFCE desktop + auto login as 'vagrant', so the VMware window shows a
# desktop with a mouse pointer and a terminal. Run by Vagrant as root (provisioner "desktop").
#   - Kali  (kalilinux/rolling): usually ships XFCE already -> only auto login is set
#   - Ubuntu 22.04 (SOC, ubuntu target): xfce4 + lightdm, no recommends (smallest set)
#   - Rocky 8 (target): EPEL Xfce group + lightdm
# Idempotent: exits at once when the marker exists (provisioner runs on every 'vagrant up').
# Needs the NAT adapter (internet) the first time: run prepare.ps1 at home before class.
set -euo pipefail
MARK=/etc/range-desktop.done
log() { echo "[desktop] $*"; }

start_dm() {
  systemctl set-default graphical.target >/dev/null
  systemctl enable lightdm >/dev/null 2>&1 || true
  # --no-block: do not hold the provisioner while X starts
  systemctl is-active --quiet lightdm || systemctl start --no-block lightdm || true
}

if [ -f "$MARK" ]; then
  start_dm
  log "already installed -> skip ($(cat "$MARK"))"
  exit 0
fi

. /etc/os-release
log "installing desktop on $PRETTY_NAME (this takes a few minutes the first time)"

case "$ID" in
  kali)
    export DEBIAN_FRONTEND=noninteractive
    if ! dpkg -s xfce4-session >/dev/null 2>&1; then
      apt-get update -qq
      apt-get install -y -qq kali-desktop-xfce
    fi
    apt-get install -y -qq --no-install-recommends fonts-nanum open-vm-tools-desktop || true
    ;;
  ubuntu|debian)
    export DEBIAN_FRONTEND=noninteractive
    echo "lightdm shared/default-x-display-manager select lightdm" | debconf-set-selections
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends \
      xserver-xorg xinit dbus-x11 xfce4 xfce4-terminal xfce4-whiskermenu-plugin mousepad \
      lightdm lightdm-gtk-greeter open-vm-tools-desktop fonts-nanum at-spi2-core
    echo /usr/sbin/lightdm > /etc/X11/default-display-manager
    ;;
  rocky|rhel|almalinux|centos)
    dnf -y -q install epel-release
    dnf -y -q groupinstall "base-x"
    dnf -y -q --enablerepo=epel groupinstall "Xfce"
    dnf -y -q --enablerepo=epel install lightdm lightdm-gtk xfce4-terminal mousepad \
      open-vm-tools-desktop google-noto-sans-cjk-ttc-fonts || \
      dnf -y -q --enablerepo=epel install lightdm lightdm-gtk xfce4-terminal mousepad open-vm-tools-desktop
    # gdm may come with base-x on some mirrors; lightdm is the lighter one
    systemctl disable gdm >/dev/null 2>&1 || true
    ;;
  *)
    log "unsupported distro '$ID' -> no desktop"; exit 0 ;;
esac

# Auto login as vagrant into XFCE (password is still 'vagrant' for sudo / screen lock).
groupadd -f autologin
usermod -aG autologin vagrant
mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/50-range-autologin.conf <<'EOF'
[Seat:*]
autologin-user=vagrant
autologin-user-timeout=0
autologin-session=xfce
user-session=xfce
EOF
# Rocky's lightdm reads only lightdm.conf unless the .d folder is included; write both.
if [ -f /etc/lightdm/lightdm.conf ] && ! grep -q '^autologin-user=vagrant' /etc/lightdm/lightdm.conf; then
  sed -i 's/^\[Seat:\*\]$/[Seat:*]\nautologin-user=vagrant\nautologin-session=xfce\nuser-session=xfce/' /etc/lightdm/lightdm.conf
fi

# No screen blanking / lock during class (XFCE power manager + screensaver off for vagrant).
install -d -o vagrant -g vagrant /home/vagrant/.config /home/vagrant/.config/autostart
cat > /home/vagrant/.config/autostart/range-nolock.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=range-nolock
Exec=sh -c "xset s off -dpms; xfconf-query -c xfce4-screensaver -p /saver/enabled -n -t bool -s false; xfconf-query -c xfce4-screensaver -p /lock/enabled -n -t bool -s false; xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-enabled -n -t bool -s false"
X-GNOME-Autostart-enabled=true
EOF
chown vagrant:vagrant /home/vagrant/.config/autostart/range-nolock.desktop

echo "$(date '+%F %T') $PRETTY_NAME" > "$MARK"
start_dm
log "done: XFCE + lightdm auto login (user vagrant)"
