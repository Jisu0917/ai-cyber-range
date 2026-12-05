#!/usr/bin/env bash
# v2: install the student lab files uploaded to /tmp/range-lab (from scripts/lab/<role>/)
# into /home/vagrant/lab, and put README.txt + a "Lab Terminal" launcher on the desktop.
# Run by Vagrant as root on every 'vagrant up'. It only copies files: nothing is executed.
set -euo pipefail
SRC=/tmp/range-lab
H=/home/vagrant
[ -d "$SRC" ] || { echo "[lab] $SRC missing -> skip"; exit 0; }

rm -rf "$H/lab"
mkdir -p "$H/lab"
cp -r "$SRC"/. "$H/lab/"
find "$H/lab" -name '*.sh' -exec chmod 755 {} +
chown -R vagrant:vagrant "$H/lab"
rm -rf "$SRC"

# Desktop: README + launcher that opens a terminal already in ~/lab
DESK="$H/Desktop"
install -d -o vagrant -g vagrant "$DESK"
install -m 644 -o vagrant -g vagrant "$H/lab/README.txt" "$DESK/README.txt"
cat > "$DESK/lab-terminal.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Lab Terminal
Comment=Open a terminal in ~/lab
Exec=exo-open --working-directory /home/vagrant/lab --launch TerminalEmulator
Icon=utilities-terminal
Terminal=false
EOF
chmod 755 "$DESK/lab-terminal.desktop"
chown vagrant:vagrant "$DESK/lab-terminal.desktop"
# XFCE 4.18+ asks before running an untrusted launcher; mark it trusted when gio is there.
if command -v gio >/dev/null 2>&1; then
  sudo -u vagrant gio set "$DESK/lab-terminal.desktop" metadata::trusted true 2>/dev/null || true
  sum=$(sha256sum "$DESK/lab-terminal.desktop" | cut -d' ' -f1)
  sudo -u vagrant gio set -t string "$DESK/lab-terminal.desktop" metadata::xfce-exe-checksum "$sum" 2>/dev/null || true
fi

# Hint in every new terminal (once). Kali's default shell is zsh, the others bash.
for rc in "$H/.bashrc" "$H/.zshrc"; do
  [ -f "$rc" ] || continue
  grep -q 'range-lab-hint' "$rc" && continue
  cat >> "$rc" <<'EOF'
# range-lab-hint
[ -t 1 ] && [ -d ~/lab ] && echo "[AI Cyber Range] lab scripts: ~/lab   (guide: cat ~/lab/README.txt)"
EOF
  chown vagrant:vagrant "$rc"
done
echo "[lab] installed $(find "$H/lab" -type f | wc -l) files in $H/lab (nothing was run)"
