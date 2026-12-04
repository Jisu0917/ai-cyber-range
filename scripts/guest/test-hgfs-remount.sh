#!/usr/bin/env bash
# Lab self-test (run as root on Kali or a target): does the host still offer a shared folder
# that root inside this VM can mount read-write? Expect: no share offered (TS-023).
# Usage (Kali): vagrant ssh kali -c 'sudo bash /vagrant/scripts/guest/test-hgfs-remount.sh'
# Usage (target, no scripts inside): vagrant upload ../scripts/guest/test-hgfs-remount.sh /tmp/t.sh rocky
#                                    vagrant ssh rocky -c 'sudo bash /tmp/t.sh'
SHARES=$(vmware-hgfsclient 2>/dev/null)
echo "shares offered by the host: ${SHARES:-<none>}"
if [ -z "$SHARES" ]; then
  # Also try the root of all shares, in case the client lists nothing but HGFS still answers.
  D=$(mktemp -d)
  if vmhgfs-fuse .host:/ "$D" -o allow_other 2>/dev/null; then
    echo "  .host:/ mounted, contents: $(ls -A "$D" | tr '\n' ' ')"; umount "$D"
  else
    echo "  .host:/ mount refused"
  fi
  rmdir "$D"
  echo "RESULT: no HGFS share offered"
  exit 0
fi
for SHARE in $SHARES; do
  D=$(mktemp -d)
  if vmhgfs-fuse ".host:/$SHARE" "$D" -o allow_other,rw 2>/dev/null; then
    [ -e "$D/soc/secrets" ] && echo "  $SHARE: soc/secrets READABLE ($(ls "$D/soc/secrets" | wc -l) files)"
    if touch "$D/.rw-test" 2>/dev/null; then echo "  $SHARE: WRITABLE from this VM"; rm -f "$D/.rw-test"
    else echo "  $SHARE: write refused"; fi
    umount "$D"
  else
    echo "  $SHARE: mount refused"
  fi
  rmdir "$D"
done
echo "RESULT: host still offers a share (see above)"
exit 1
