#!/usr/bin/env bash
#
# HP laptop fingerprint reader setup for Kali/Debian Linux.
#
# Strategy:
#   1. Detect the sensor and show its likely support path.
#   2. Install stock fprintd + libpam-fprintd.
#   3. Restart fprintd and test whether stock libfprint recognizes the reader.
#   4. If recognized: enable PAM fingerprint auth and print enrollment steps.
#   5. If not recognized: print diagnostics and the matching community route.
#
# Usage:
#   sudo ./install-hp-fingerprint.sh
#   sudo ./install-hp-fingerprint.sh --no-pam
#
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENABLE_PAM=1

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
}

for arg in "$@"; do
  case "$arg" in
    --no-pam) ENABLE_PAM=0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: run this script as root:  sudo $0" >&2
  exit 1
fi

echo "==> [1/5] detecting fingerprint sensor"
# Informational only. If no sensor is detected, continue so the user still gets
# stock fprintd installed and a clear diagnostic.
"$SCRIPT_DIR/detect-hp-fingerprint.sh" || true

echo
echo "==> [2/5] checking for conflicting old fingerprint stacks"
if dpkg-query -W -f='${Status}' python3-validity 2>/dev/null | grep -q 'install ok installed'; then
  cat >&2 <<'EOF'
ERROR: python3-validity is installed. It conflicts with the stock fprintd stack.
Remove python3-validity / open-fprintd first (see README.md "Conflicts"), then re-run.
EOF
  exit 1
fi
if systemctl list-unit-files 2>/dev/null | grep -E '^(python3-validity|open-fprintd)\.service' >/dev/null; then
  cat >&2 <<'EOF'
ERROR: python3-validity / open-fprintd systemd units were found.
Disable and remove them first (see README.md "Conflicts"), then re-run.
EOF
  exit 1
fi

echo
echo "==> [3/5] installing stock fprintd stack"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends fprintd libpam-fprintd libfprint-2-2

echo
echo "==> [4/5] restarting fprintd and checking whether the reader is recognized"
systemctl unmask fprintd.service 2>/dev/null || true
systemctl daemon-reload
systemctl reset-failed fprintd.service 2>/dev/null || true
systemctl restart fprintd.service 2>/dev/null || systemctl start fprintd.service 2>/dev/null || true
sleep 2

# Calling the manager over D-Bus also D-Bus-activates fprintd if needed.
devices_out="$(busctl --system call net.reactivated.Fprint \
  /net/reactivated/Fprint/Manager \
  net.reactivated.Fprint.Manager GetDevices 2>&1 || true)"

if ! grep -q '/net/reactivated/Fprint/Device/' <<<"$devices_out"; then
  echo
  echo "Stock libfprint/fprintd did NOT recognize a fingerprint device."
  echo "Manager reply: ${devices_out:-<no output>}"
  echo
  echo "Recent fprintd log:"
  journalctl -u fprintd -b --no-pager -n 25 2>/dev/null | tail -25 || true
  cat <<'EOF'

What to do next:
  1. Look at the sensor category in the detector output above.
     - community: follow the matching sensor section in README.md
       (Synaptics Tudor MiS, Synaptics VCSFW, or ELAN MOC community drivers).
     - stock (for example 06cb:00df / 06cb:00f0): a sensor firmware update via
       fwupd may be required. See README.md "Fix 1: Synaptics firmware update".
     - no-fix / unknown: no known working driver yet; report your exact USB ID
       and HP model so the community can track it.
  2. Update this repo's sensors.tsv if you discover a new working ID.
  3. Do not install random vendor Windows drivers; they do not work on Linux.

PAM was NOT enabled because no working reader is available yet.
EOF
  exit 2
fi

echo "Reader recognized by stock fprintd:"
echo "$devices_out"

if [[ "$ENABLE_PAM" -eq 1 ]]; then
  echo
  echo "==> [5/5] enabling PAM fingerprint authentication"
  pam-auth-update --enable fprintd
  echo "PAM fingerprint auth enabled (password fallback remains active)."
else
  echo
  echo "==> [5/5] skipping PAM (--no-pam)"
  echo "Enable later with: sudo pam-auth-update --enable fprintd"
fi

cat <<'EOF'

===========================================================================
HP fingerprint setup complete.

Next steps (as your normal desktop user):
  1. Log out and back in (or reboot/restart the lock screen) after enabling PAM.
  2. Enroll a finger:
       fprintd-enroll -f right-index-finger
     First touch is a duplicate check; then touch 6-7 times, firm and centered,
     lifting completely between touches and varying position slightly.
  3. Verify:
       fprintd-verify -f right-index-finger
  4. List enrolled fingers:
       fprintd-list "$USER"

If enrollment fails with "protocol error" or "Open failed":
  - For Synaptics 06cb:00df / 06cb:00f0, try the fwupd firmware update steps in
    README.md ("Fix 1").
  - Check logs: journalctl -u fprintd -b --no-pager
  - Make sure password fallback still works before relying on fingerprint auth.

Manage PAM later:
  sudo pam-auth-update --enable fprintd
  sudo pam-auth-update --disable fprintd
===========================================================================
EOF
