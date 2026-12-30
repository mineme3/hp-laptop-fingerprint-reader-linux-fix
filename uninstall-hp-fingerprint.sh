#!/usr/bin/env bash
#
# Disable fingerprint PAM authentication installed by install-hp-fingerprint.sh.
#
# Usage:
#   sudo ./uninstall-hp-fingerprint.sh
#   sudo ./uninstall-hp-fingerprint.sh --remove-packages
#
set -euo pipefail

REMOVE_PACKAGES=0
for arg in "$@"; do
  case "$arg" in
    --remove-packages) REMOVE_PACKAGES=1 ;;
    -h|--help)
      echo "Usage: sudo $0 [--remove-packages]"
      echo "  (default)          disable pam_fprintd; keep fprintd packages"
      echo "  --remove-packages  also apt remove fprintd libpam-fprintd"
      exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: run as root: sudo $0" >&2
  exit 1
fi

echo "==> disabling PAM fingerprint auth"
pam-auth-update --disable fprintd || true

if [[ "$REMOVE_PACKAGES" -eq 1 ]]; then
  echo "==> removing fprintd packages"
  export DEBIAN_FRONTEND=noninteractive
  apt-get remove -y fprintd libpam-fprintd
else
  systemctl restart fprintd.service 2>/dev/null || true
fi

cat <<'EOF'

Done.
- PAM fingerprint auth is disabled; password login/sudo remains unchanged.
- Enrolled fingerprints are stored in /var/lib/fprint and on the sensor.
  Delete them before uninstalling (or while fprintd is still installed) with:
      fprintd-delete "$USER"
- Log out and back in if a login screen still shows a fingerprint prompt.
EOF
