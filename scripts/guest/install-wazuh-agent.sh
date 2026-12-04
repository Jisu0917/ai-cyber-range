#!/usr/bin/env bash
# Install and enroll the Wazuh agent on a target VM (Rocky/RHEL = rpm, Ubuntu/Debian = deb).
# Run by the Vagrant shell provisioner (uploaded, not via a shared folder). Inputs (env):
#   WAZUH_MANAGER                manager address on the lab network (e.g. 192.168.3.10)
#   WAZUH_REGISTRATION_PASSWORD  enrollment password (soc/secrets/wazuh_enroll_password)
#   WAZUH_AGENT_VERSION          must not be newer than the manager (4.14.11)
#   WAZUH_AGENT_NAME             agent name (default: hostname)
# Safe to re-run: does nothing when the right version is installed, enrolled and running.
# Never prints the password.
set -euo pipefail
: "${WAZUH_MANAGER:?}" "${WAZUH_REGISTRATION_PASSWORD:?}" "${WAZUH_AGENT_VERSION:?}"
WAZUH_AGENT_NAME="${WAZUH_AGENT_NAME:-$(hostname)}"
export WAZUH_MANAGER WAZUH_REGISTRATION_PASSWORD WAZUH_AGENT_NAME
KEYS=/var/ossec/etc/client.keys

installed_version() {
  if command -v rpm >/dev/null 2>&1 && rpm -q wazuh-agent >/dev/null 2>&1; then
    rpm -q --qf '%{VERSION}' wazuh-agent
  elif command -v dpkg-query >/dev/null 2>&1 && dpkg-query -W -f '${Status}' wazuh-agent 2>/dev/null | grep -q 'install ok installed'; then
    dpkg-query -W -f '${Version}' wazuh-agent | cut -d- -f1
  fi
}

if [ "$(installed_version)" = "$WAZUH_AGENT_VERSION" ] && [ -s "$KEYS" ] && systemctl is-active --quiet wazuh-agent; then
  echo "[agent] wazuh-agent $WAZUH_AGENT_VERSION already installed, enrolled and running - nothing to do"
  exit 0
fi

# The package's install scripts read WAZUH_MANAGER / WAZUH_REGISTRATION_PASSWORD / WAZUH_AGENT_NAME
# and write ossec.conf + authd.pass; the agent enrolls itself on first start.
if command -v dnf >/dev/null 2>&1; then
  rpm --import https://packages.wazuh.com/key/GPG-KEY-WAZUH
  cat > /etc/yum.repos.d/wazuh.repo <<'EOF'
[wazuh]
gpgcheck=1
gpgkey=https://packages.wazuh.com/key/GPG-KEY-WAZUH
enabled=1
name=EL-$releasever - Wazuh
baseurl=https://packages.wazuh.com/4.x/yum/
protect=1
EOF
  dnf -y -q install "wazuh-agent-${WAZUH_AGENT_VERSION}-1"
  # Keep the version pinned: no upgrades past the manager (Wazuh docs recommend disabling the repo).
  sed -i 's/^enabled=1/enabled=0/' /etc/yum.repos.d/wazuh.repo
elif command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq && apt-get install -y -qq gnupg curl apt-transport-https >/dev/null
  curl -fsSL https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --dearmor --yes -o /usr/share/keyrings/wazuh.gpg
  echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list
  apt-get update -qq
  apt-get install -y -qq "wazuh-agent=${WAZUH_AGENT_VERSION}-1" >/dev/null
  apt-mark hold wazuh-agent >/dev/null
else
  echo "[agent] unsupported OS (needs dnf or apt-get)" >&2; exit 1
fi

# Re-run case: package present but not enrolled -> make sure manager/password are configured.
sed -i "s|<address>.*</address>|<address>${WAZUH_MANAGER}</address>|" /var/ossec/etc/ossec.conf
umask 027; printf '%s\n' "$WAZUH_REGISTRATION_PASSWORD" > /var/ossec/etc/authd.pass
chown root:wazuh /var/ossec/etc/authd.pass; chmod 640 /var/ossec/etc/authd.pass

systemctl daemon-reload
systemctl enable --now wazuh-agent >/dev/null 2>&1
systemctl restart wazuh-agent

for i in $(seq 1 30); do [ -s "$KEYS" ] && break; sleep 2; done
if [ -s "$KEYS" ]; then
  echo "[agent] enrolled as '$(awk '{print $2}' "$KEYS")' (id $(awk '{print $1}' "$KEYS")) with manager $WAZUH_MANAGER, version $(installed_version)"
else
  echo "[agent] enrollment failed - see /var/ossec/logs/ossec.log" >&2
  grep -iE 'authd|enroll|password|error' /var/ossec/logs/ossec.log | tail -5 >&2
  exit 1
fi
