#!/usr/bin/env bash
#
# Detect the fingerprint sensor on an HP laptop (also works on other brands)
# and show whether stock fprintd/libfprint is expected to support it or which
# community route to try. Read-only; does not need root.
#
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SENSORS_TSV="$SCRIPT_DIR/sensors.tsv"
SUPPORTED_URL="https://fprint.freedesktop.org/supported-devices.html"
GAPMAP_URL="https://github.com/jedbillyb/linux-fingerprint-drivers/blob/master/docs/unsupported-devices.md"

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  cat <<'EOF'
Usage: ./detect-hp-fingerprint.sh

Reads DMI model data and /sys/bus/usb/devices to find fingerprint readers.
Classifies each sensor as stock-supported, community-driver, no-known-fix,
or unknown using sensors.tsv. No root required.
EOF
  exit 0
fi

dmi() { cat "/sys/class/dmi/id/$1" 2>/dev/null | tr -d '\n' || true; }

vendor="$(dmi sys_vendor)"
product="$(dmi product_name)"
version="$(dmi product_version)"
board="$(dmi board_name)"

echo "============================================================"
echo " HP / Linux Fingerprint Sensor Detector"
echo "============================================================"
echo "Laptop vendor : ${vendor:-unknown}"
echo "Laptop model  : ${product:-unknown}${version:+ ($version)}"
[[ -n "$board" ]] && echo "Board name    : $board"

case "${vendor,,}" in
  *hp*|*hewlett*) ;;
  *)
    echo
    echo "NOTE: this machine does not identify as HP in DMI."
    echo "      Sensor detection still works; the stock fprintd path is brand-agnostic."
    ;;
esac

match_row() {
  local id="${1,,}"
  awk -F'\t' -v id="$id" '!/^#/ && NF >= 5 && tolower($1) == id { print; exit }' "$SENSORS_TSV"
}

looks_like_fingerprint() {
  local vid="$1" pid="$2" manuf="$3" prod="$4" row="$5"
  local text="${manuf} ${prod}"
  text="${text,,}"

  [[ -n "$row" ]] && return 0
  [[ "$text" =~ (finger|fingerprint|biometric|metallica|prometheus|validity|vcsfw|tudor) ]] && return 0

  case "$vid" in
    27c6|10a5|138a|08ff|1c7a|298d) return 0 ;; # fingerprint-only vendors
    04f3) [[ "$pid" == 0c* ]] && return 0 ;;     # ELAN fingerprint PID range
    06cb) return 0 ;;                           # Synaptics (filtered by product/TSV above for pads)
    *) return 1 ;;
  esac
}

declare -a found_ids=()
declare -a found_vids=()
declare -a found_pids=()
declare -a found_manufs=()
declare -a found_prods=()
declare -a found_rows=()

for dev in /sys/bus/usb/devices/*; do
  [[ -f "$dev/idVendor" && -f "$dev/idProduct" ]] || continue
  vid="$(cat "$dev/idVendor" 2>/dev/null || true)"
  pid="$(cat "$dev/idProduct" 2>/dev/null || true)"
  [[ -n "$vid" && -n "$pid" ]] || continue
  vid="${vid,,}"
  pid="${pid,,}"
  id="$vid:$pid"
  manuf="$(cat "$dev/manufacturer" 2>/dev/null || true)"
  prod="$(cat "$dev/product" 2>/dev/null || true)"
  row="$(match_row "$id")"

  # For Synaptics 06cb, many non-fingerprint devices (touchpads, trackpoints)
  # share the vendor ID, so require a TSV row or a fingerprint-like descriptor.
  if [[ "$vid" == "06cb" && -z "$row" ]]; then
    text="${manuf} ${prod}"
    text="${text,,}"
    [[ "$text" =~ (finger|fingerprint|biometric|metallica|prometheus|validity|vcsfw|tudor) ]] || continue
  fi

  if looks_like_fingerprint "$vid" "$pid" "$manuf" "$prod" "$row"; then
    found_ids+=("$id")
    found_vids+=("$vid")
    found_pids+=("$pid")
    found_manufs+=("$manuf")
    found_prods+=("$prod")
    found_rows+=("$row")
  fi
done

if [[ ${#found_ids[@]} -eq 0 ]]; then
  echo
  echo "No fingerprint sensor detected on USB."
  echo "Things to check:"
  echo "  1. Run: lsusb | grep -Ei 'synaptics|elan|goodix|validity|fpc|fingerprint|06cb|04f3|27c6|138a'"
  echo "  2. Some HP models expose the reader over SPI/HID rather than USB;"
  echo "     check 'lsusb' and 'dmesg | grep -i finger'."
  echo "  3. If your sensor ID is not recognized, open an issue with your"
  echo "     laptop model and the matching 'lsusb' line."
  exit 1
fi

echo
idx=0
for id in "${found_ids[@]}"; do
  vid="${found_vids[$idx]}"
  pid="${found_pids[$idx]}"
  manuf="${found_manufs[$idx]}"
  prod="${found_prods[$idx]}"
  row="${found_rows[$idx]}"

  if [[ -n "$row" ]]; then
    s_vendor="$(awk -F'\t' '{print $2}' <<<"$row")"
    s_category="$(awk -F'\t' '{print $3}' <<<"$row")"
    s_guidance="$(awk -F'\t' '{print $4}' <<<"$row")"
    s_ref="$(awk -F'\t' '{print $5}' <<<"$row")"
  else
    s_vendor="Unknown (${manuf:-USB device})"
    s_ref="$SUPPORTED_URL"
    case "$vid" in
      27c6)
        s_category="likely-stock"
        s_guidance="Goodix MOC sensor. Many Goodix IDs are supported by stock libfprint; run the stock installer first and check the supported-devices list if it is not detected."
        ;;
      04f3)
        s_category="likely-stock"
        s_guidance="ELAN fingerprint sensor in the 04f3:0cxx range. Most are stock-supported; try the stock installer first. If it is an ELAN MOC unit that is not detected, see the ELAN community route in README.md."
        ;;
      06cb)
        s_category="unknown"
        s_guidance="Unknown Synaptics ID not in the local HP matrix. Try the stock installer first; if no device is detected, check the supported-devices list and linux-fingerprint-drivers before assuming it is unsupported."
        s_ref="$SUPPORTED_URL"
        ;;
      138a)
        s_category="unknown"
        s_guidance="Validity/Synaptics sensor not in the local HP matrix. Try the stock installer first; if no device is detected, check the supported list and the gap map."
        s_ref="$GAPMAP_URL"
        ;;
      *)
        s_category="likely-stock"
        s_guidance="Not in the HP-specific matrix, but this vendor commonly has stock libfprint support. Run the stock installer first and check the supported list if it is not detected."
        ;;
    esac
  fi

  case "$s_category" in
    stock|likely-stock) cat_label="STOCK LIBFPRINT CANDIDATE — try ./install-hp-fingerprint.sh" ;;
    community)          cat_label="COMMUNITY DRIVER NEEDED — not installed automatically" ;;
    no-fix)             cat_label="NO KNOWN WORKING LINUX DRIVER (as of 2026-12)" ;;
    other)              cat_label="SEE DEDICATED REPOSITORY" ;;
    *)                  cat_label="UNKNOWN SENSOR — test stock route first" ;;
  esac

  echo "Fingerprint sensor found: $id"
  echo "  Descriptor : ${manuf:-?} ${prod:-?}"
  echo "  Sensor     : $s_vendor"
  echo "  Category   : $s_category  —  $cat_label"
  echo "  Guidance   : $s_guidance"
  echo "  Reference  : $s_ref"
  echo
  idx=$((idx + 1))
done

cat <<EOF
Next steps:
  - If the sensor is a STOCK candidate, run:  sudo ./install-hp-fingerprint.sh
  - If it is a COMMUNITY sensor, follow the matching section in README.md.
  - If it is NO-FIX, no working driver is known yet; report your exact USB ID
    and laptop model to the community projects so support can be added.
  - Supported devices list: $SUPPORTED_URL
EOF
