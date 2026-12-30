# HP Laptop Fingerprint Reader Fix on Linux — EliteBook, ProBook, Envy, Spectre, Pavilion (Kali / Debian)

**HP fingerprint reader not working on Linux?** HP ships fingerprint drivers for Windows Hello only and does not publish Linux drivers, so support depends on the **specific fingerprint sensor** inside your laptop. Some HP readers work out of the box with the stock `fprintd` + `libfprint` stack, some need a firmware update, some need a community driver, and some have no known Linux fix yet.

This repository gives you:

- A **sensor detector** (`detect-hp-fingerprint.sh`) that reads your HP model and fingerprint USB ID and tells you which path to take.
- A **stock setup installer** (`install-hp-fingerprint.sh`) for sensors supported by stock `fprintd` + `libfprint`, including PAM login/`sudo` support.
- A **compatibility matrix** for common HP fingerprint sensors with working community-driver links and no-fix warnings.
- Step-by-step instructions for enrollment, verification, troubleshooting, and HP-specific sensor fixes.

---

## Quick start

```bash
git clone https://github.com/mineme3/hp-laptop-fingerprint-reader-linux-fix.git
cd hp-laptop-fingerprint-reader-linux-fix

# 1. See what sensor your HP laptop has and what route it needs
./detect-hp-fingerprint.sh

# 2. Try the stock fprintd setup (most HP models with supported sensors)
sudo ./install-hp-fingerprint.sh
```

Then log out and back in (or reboot) and enroll a finger as your normal desktop user:

```bash
fprintd-enroll -f right-index-finger
fprintd-verify -f right-index-finger
```

If your sensor is not stock-supported, `detect-hp-fingerprint.sh` and `install-hp-fingerprint.sh` will tell you which community route applies — follow the matching section below.

---

## Honest status / scope

- **HP does not provide official Linux fingerprint drivers.** Linux support comes from the open-source community (`libfprint` / `fprintd`) and community driver projects.
- The **stock install path** in `install-hp-fingerprint.sh` uses only standard distro packages (`fprintd`, `libpam-fprintd`, `libfprint-2-2`) and does not install third-party binaries automatically.
- The **sensor matrix** in `sensors.tsv` and this README was compiled from public community sources (libfprint supported-devices list, `jedbillyb/linux-fingerprint-drivers`, ArchWiki, upstream merge requests, and user reports) as of **December 2026**. Linux support changes; always confirm with `./detect-hp-fingerprint.sh` and the linked upstream project.
- **Detection and routing logic:** validated on Kali GNU/Linux Rolling (x86_64). The stock fprintd/PAM path is standard Debian/Kali tooling. Individual HP models were not physically tested by this repository's author; if your model works or needs a different driver, please open an issue with your HP model and `lsusb` line so the matrix can be improved.

---

## How HP fingerprint support works on Linux

The fingerprint reader is a separate device (usually USB, sometimes SPI/HID). Different HP models use completely different sensor chips:

| Sensor family | Common USB IDs | Stock libfprint? | Route |
| --- | --- | --- | --- |
| Synaptics Prometheus / FS7605 | `06cb:00df`, `06cb:00f0`, and many other `06cb:*` listed below | **Yes** | Stock fprintd; some units need a **fwupd** firmware update |
| Synaptics Tudor match-in-sensor | `06cb:00ff`, `00c9`, `00e7`, `00d1` (and `0124`/`0169` reports) | **No** (community) | `synaTudorMiS` or `synaTudor` |
| Synaptics/Validity VCSFW (HP G6 era) | `06cb:00b7`, `06cb:00cb`, `138a:00ab` | **No** (WIP) | libfprint MR !626 / `python-validity` route |
| ELAN | `04f3:0c4c`, `04f3:0c00` (community); many other `04f3:0cxx` are stock | **Mixed** | ELAN MOC community driver / stock for many IDs |
| Goodix | `27c6:xxxx` | **Many supported** | Try stock first; check supported list if missing |
| Older Validity / Synaptics | `138a:003a`, `138a:0092`, `138a:003c`, `138a:003d`, `138a:003f`, `06cb:00d8`, `06cb:00bb`, `04f3:0c5e` | **No known fix** | No working Linux driver reported yet |

So there is no single HP fingerprint driver for every HP laptop. This repo routes you to the right path based on the exact sensor ID.

---

## Step 1 — Find your HP model and fingerprint sensor ID

Run the detector (no root needed):

```bash
./detect-hp-fingerprint.sh
```

Or manually:

```bash
# HP model
cat /sys/class/dmi/id/sys_vendor
cat /sys/class/dmi/id/product_name
cat /sys/class/dmi/id/product_version

# Fingerprint USB device
lsusb | grep -Ei 'synaptics|elan|goodix|validity|fpc|fingerprint|06cb|04f3|27c6|138a'
```

Example detector output for a supported HP sensor:

```text
Laptop vendor : HP
Laptop model  : HP EliteBook 850 G7 Notebook PC
Fingerprint sensor found: 06cb:00df
  Descriptor : Synaptics, Inc. Synaptics FP Sensors
  Sensor     : Synaptics
  Category   : stock
  Guidance   : Try the stock fprintd setup first. If fprintd cannot open it or enrollment fails, update firmware via fwupd.
```

> If `lsusb`/the detector shows nothing, the reader may be connected over SPI/HID instead of USB, or disabled in BIOS. Check `lsusb`, `dmesg | grep -i finger`, and BIOS security settings.

---

## Step 2 — Try the stock fprintd setup first

Most HP readers with stock-supported IDs work with the normal Debian/Kali packages. The installer automates this:

```bash
sudo ./install-hp-fingerprint.sh
```

What it does:

1. Shows the sensor detection report.
2. Refuses to continue if conflicting `python3-validity` / `open-fprintd` packages/units are present.
3. Installs `fprintd`, `libpam-fprintd`, `libfprint-2-2`.
4. Restarts `fprintd` and asks the Fprint D-Bus manager whether a device is recognized.
5. If recognized: enables PAM (`pam-auth-update --enable fprintd`) and prints enrollment steps.
6. If **not** recognized: does **not** enable PAM; prints logs and the matching sensor route from the matrix.

Options:

```bash
sudo ./install-hp-fingerprint.sh --no-pam   # install/test stock fprintd, leave PAM untouched
```

### Manual stock install (if you prefer commands)

```bash
sudo apt update
sudo apt install -y fprintd libpam-fprintd libfprint-2-2
sudo systemctl unmask fprintd.service 2>/dev/null || true
sudo systemctl restart fprintd.service

# Does fprintd see a device?
busctl --system call net.reactivated.Fprint \
  /net/reactivated/Fprint/Manager \
  net.reactivated.Fprint.Manager GetDevices
# Expected: as 1 "/net/reactivated/Fprint/Device/0"
```

If a device is listed:

```bash
sudo pam-auth-update --enable fprintd
```

If no device is listed, **stop here and go to Step 3** — do not enable PAM yet.

---

## Step 3 — Enroll and verify (after a device is recognized)

Log out and back in (or reboot) so PAM changes apply, then as your normal desktop user:

```bash
fprintd-enroll -f right-index-finger
fprintd-verify -f right-index-finger
```

**Enrollment tips:**

- Expect **one duplicate-check touch** first, then about **6–7 good enrollment touches** (some drivers need 8–12).
- Press **firm, flat, and centered** on the sensor.
- **Lift your finger completely** between touches.
- **Vary your finger position slightly** each touch (a little higher/lower/left/right).
- `enroll-retry-scan` is normal — lift and touch again.

Successful verify prints:

```text
Verify result: verify-match (done)
```

Check logs any time:

```bash
journalctl -u fprintd -b --no-pager -n 80
```

---

## Step 4 — Sensor-specific fixes if stock fprintd does not recognize your HP reader

### Fix 1: Synaptics `06cb:00df` / `06cb:00f0` — firmware update via fwupd

These Synaptics Prometheus sensors are **supported by stock libfprint**, but many HP units ship with older firmware that fails with errors like `Open failed with error: The driver encountered a protocol error with the device`. Updating the sensor firmware through **fwupd** fixes it for many HP EliteBook / ProBook models.

```bash
sudo apt install -y fwupd
sudo fwupdmgr refresh --force
sudo fwupdmgr get-devices
sudo fwupdmgr get-updates
sudo fwupdmgr update
```

If no update is offered for the fingerprint device (often reported as `Prometheus IOTA Config`), the community fix is to enable the LVFS testing remote:

```bash
sudo fwupdmgr enable-remote lvfs-testing
sudo fwupdmgr refresh --force
sudo fwupdmgr get-updates
sudo fwupdmgr update
```

Notes:

- Keep the laptop on AC power and do not interrupt the firmware update.
- `lvfs-testing` is experimental firmware; understand the risk before enabling it.
- Reboot after the firmware update, then run `sudo systemctl restart fprintd` and test with `fprintd-enroll`.
- Confirm the reader is now recognized with the `busctl ... GetDevices` command above.

### Fix 2: Synaptics Tudor match-in-sensor (`06cb:00ff`, `00c9`, `00e7`, `00d1`, possibly `0124` / `0169`)

These are widely used in HP EliteBook / ProBook / Envy / Spectre models (for example `06cb:00ff`). Stock `libfprint` does not drive them properly. There are two community routes:

1. **`synaTudorMiS` — native open-source driver (no vendor blob)**
   - Repo: <https://github.com/vojtapl/synaTudorMiS>
   - Author reports it works on `06cb:00c9`, `00e7`, `00ff`; some FIXMEs/leaks remain and it is not upstreamed.
   - Build/install instructions are in that repository's README; it uses standard meson/ninja and provides a TOD driver.
2. **`synaTudor` — relinks Synaptics' own Windows driver binaries at runtime**
   - Repo: <https://github.com/Popax21/synaTudor>
   - Wider reported compatibility across HP/Lenovo; requires you to supply the vendor Windows driver files yourself.
   - Follow that project's build/install instructions.

After installing either route, use standard `fprintd` + PAM:

```bash
sudo pam-auth-update --enable fprintd   # if not already enabled
fprintd-enroll -f right-index-finger
```

Keep password fallback enabled; these are community/experimental drivers.

### Fix 3: Synaptics/Validity VCSFW (`06cb:00b7`, `06cb:00cb`, `138a:00ab`)

Common in HP G6-era EliteBook / ProBook / ZBook and Pavilion models:

- `06cb:00b7` — HP EliteBook 840 G6, x360 1040 G6, ProBook 450 G6, ZBook 17 G6, other HP G6 models
- `06cb:00cb` — HP Pavilion x360 14-dh
- `138a:00ab` — HP ZBook Studio x360 G5, EliteBook 840/850 G5

There is no stable stock libfprint driver yet. Community options:

- **Upstream libfprint merge request !626 (native VCSFW / Validity driver):**
  - MR: <https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/626>
  - Runtime data: <https://gitlab.freedesktop.org/ggiesen/libfprint-validity-data>
  - Reported hardware-validated on HP EliteBook 840 G6 and x360 1040 G6; may require building libfprint from the MR branch and providing the runtime data.
- **`python-validity` + `open-fprintd`:**
  - Repo: <https://github.com/uunicorn/python-validity>
  - This is the older userspace daemon route. It replaces `fprintd` with `open-fprintd`, so **do not** run it together with this repo's stock `fprintd` setup. Remove/mask the stock stack first if you choose this route, and follow the project README carefully.

Because these are WIP/community routes, check the linked project pages for current install commands and status before starting.

### Fix 4: ELAN (`04f3:0c4c`, `04f3:0c00`)

Many ELAN `04f3:0cxx` IDs are supported by stock libfprint — try `./detect-hp-fingerprint.sh` and `sudo ./install-hp-fingerprint.sh` first. For `04f3:0c4c` (common on HP Envy) and `04f3:0c00`:

- Ubuntu: a community PPA package exists:

  ```bash
  sudo add-apt-repository ppa:libfprint-tod1-group/ppa
  sudo apt update
  sudo apt install libfprint-2-tod1-elan
  ```

- Build from source (Debian / Kali / Ubuntu), using Depau's `elanmoc2` branch:

  ```bash
  sudo apt-get install -y git meson ninja-build libgusb-dev \
    libgirepository1.0-dev libnss3-dev libgudev-1.0-dev gtk-doc-tools valgrind libssl-dev
  git clone https://gitlab.freedesktop.org/depau/libfprint.git
  cd libfprint
  git switch elanmoc2
  meson setup builddir --prefix=/usr
  meson compile -C builddir
  sudo meson install -C builddir
  sudo ldconfig
  sudo systemctl restart fprintd
  ```

- Debian/Ubuntu `.deb` packaging by Greek64: <https://github.com/Greek64/libfprint-elanmoc2-deb>
- Upstream merge request !330: <https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/330>
- Note: `elanmoc2` is a community fork and will be replaced if/when upstream libfprint merges ELAN MoC support. Some users also report that resetting the fingerprint memory in HP BIOS before enrolling helps.
- If verify/lock-screen unlock times out after roughly 10 seconds, a newer community fork (`Knyllahsyhn/libfprint-elanmoc2`) includes a fix for `04f3:0c4c`: <https://github.com/Knyllahsyhn/libfprint-elanmoc2>

Check that the package/branch matches your distro and libfprint version; keep password fallback enabled.

### Fix 5: Goodix (`27c6:xxxx`)

Many Goodix match-on-chip fingerprint readers are supported by stock `libfprint` / `fprintd`. Run `sudo ./install-hp-fingerprint.sh` first. If your exact ID is not detected, check the libfprint supported-devices list, update `libfprint` from your distro/backports if available, and report the exact ID if still unsupported.

### Fix 6: No known working Linux driver (as of December 2026)

The community gap map lists these HP-related IDs as having **no known Linux fix**:

```text
06cb:00bb   (HP Spectre x360 13-ap0...)
06cb:00d8   (HP ProBook 430 G7 / 445 G7)
04f3:0c5e   (HP ProBook 450 G8)
138a:003a   (HP 640 G4)
138a:0092   (HP EliteBook 1040 G4)
138a:003c   (HP EliteBook 8560w)
138a:003d   (HP EliteBook 8770w)
138a:003f   (HP ZBook 15 G2 / ProBook 430)
```

There is no reliable Linux driver for these at the moment. Do not waste time installing random Windows `.exe` drivers; keep using password login and report your laptop model + `lsusb` ID to the community projects so support can be tracked. References:

- Libfprint supported devices: <https://fprint.freedesktop.org/supported-devices.html>
- Community gap map: <https://github.com/jedbillyb/linux-fingerprint-drivers/blob/master/docs/unsupported-devices.md>

### Unknown / unlisted sensor ID

1. Run `./detect-hp-fingerprint.sh` and copy the detected USB ID (e.g. `04f3:0c7d`).
2. Try the stock installer — newer libfprint versions support many IDs not listed in this matrix.
3. Search the ID in the libfprint supported list and <https://github.com/jedbillyb/linux-fingerprint-drivers>.
4. Open an issue in this repo with your HP model name and the `lsusb` line so the matrix can be updated.

---

## Using fingerprint login later

```bash
# Enroll another finger (self, no sudo needed)
fprintd-enroll -f left-index-finger

# Re-enroll the same finger
fprintd-enroll -f right-index-finger

# List enrolled fingers
fprintd-list "$USER"

# Verify
fprintd-verify -f right-index-finger

# Delete one finger
fprintd-delete "$USER" -f right-index-finger

# Delete all your fingerprints
fprintd-delete "$USER"
```

Valid finger names:

```text
left-thumb, left-index-finger, left-middle-finger, left-ring-finger, left-little-finger
right-thumb, right-index-finger, right-middle-finger, right-ring-finger, right-little-finger
```

PAM on/off:

```bash
sudo pam-auth-update --enable fprintd
sudo pam-auth-update --disable fprintd
```

Changes apply to new login/unlock/`sudo` sessions after you log out and back in (or reboot). **Keep password auth working** — fingerprint is an additional convenience factor, not a replacement.

---

## Troubleshooting

### `No devices available` / `GetDevices` returns an empty array

```bash
# Is the sensor visible on USB?
lsusb | grep -Ei 'synaptics|elan|goodix|validity|fpc|06cb|04f3|27c6|138a'

# Is fprintd running, and what does its log say?
systemctl status fprintd.service --no-pager
journalctl -u fprintd -b --no-pager -n 80
```

- Check `./detect-hp-fingerprint.sh` for the sensor's category.
- If it says **stock** and it is `06cb:00df` or `06cb:00f0`, try the **fwupd firmware update** (Fix 1).
- If **community**, follow the matching fix section.
- Some HP sensors appear only after a reboot/reconnect, not after `systemctl restart fprintd`.

### Reader detected, but enrollment fails with `protocol error` / `Open failed`

- For Synaptics `06cb:00df` / `06cb:00f0`: update firmware via fwupd (Fix 1).
- For unsupported sensors, the in-tree driver may claim the device but not actually work; check the matrix.
- Check logs:

  ```bash
  journalctl -u fprintd -b --no-pager | tail -80
  ```

### `verify-no-match` or templates from Windows Hello

- If the fingerprint was enrolled under Windows and Linux matches the wrong template, delete and re-enroll on Linux:

  ```bash
  fprintd-delete "$USER"
  fprintd-enroll -f right-index-finger
  ```

- Some match-on-chip sensors can store both Windows and Linux records; deleting in Windows Hello / resetting the sensor from BIOS may help if conflicts persist.

### Conflict with `python-validity` / `open-fprintd`

```bash
sudo systemctl disable --now python3-validity.service open-fprintd.service 2>/dev/null || true
sudo systemctl unmask fprintd.service 2>/dev/null || true
sudo apt remove python3-validity open-fprintd 2>/dev/null || true
sudo apt install --reinstall fprintd libpam-fprintd
```

Then re-run `sudo ./install-hp-fingerprint.sh`.

### Fingerprint prompt does not appear at login or `sudo`

```bash
grep -n fprintd /etc/pam.d/common-auth
# Look for pam_fprintd.so with [success=2 default=ignore]

sudo pam-auth-update --enable fprintd
```

Log out and back in, and test password fallback in a spare terminal before closing your session.

---

## Uninstall / rollback

```bash
# Disable PAM fingerprint auth; keep the fprintd packages
sudo ./uninstall-hp-fingerprint.sh

# Disable PAM and remove fprintd/libpam-fprintd packages
sudo ./uninstall-hp-fingerprint.sh --remove-packages
```

To remove enrolled prints first:

```bash
fprintd-delete "$USER"
```

---

## Files in this repository

| File | Purpose |
| --- | --- |
| `detect-hp-fingerprint.sh` | Read-only sensor/model detector and route reporter |
| `install-hp-fingerprint.sh` | Install stock `fprintd` stack, test device recognition, enable PAM if supported |
| `uninstall-hp-fingerprint.sh` | Disable PAM; optionally remove `fprintd` packages |
| `sensors.tsv` | HP/community sensor compatibility table used by the detector |
| `LICENSE` | MIT license for this repo's scripts and docs |

---

## Related project

For Lenovo ThinkPad `06cb:009a` (T480s/T480/T580/X280/P52s/X1 Carbon 6th, etc.) there is a separate dedicated native fix:

- <https://github.com/mineme3/thinkpad-synaptics-06cb-009a-fingerprint-linux>

---

## References and credits

- libfprint supported devices: <https://fprint.freedesktop.org/supported-devices.html>
- fprintd / PAM: <https://gitlab.freedesktop.org/libfprint/fprintd>
- Community fingerprint driver index and laptop model list: <https://github.com/jedbillyb/linux-fingerprint-drivers>
- Community unsupported gap map: <https://github.com/jedbillyb/linux-fingerprint-drivers/blob/master/docs/unsupported-devices.md>
- ArchWiki Fprint (Synaptics Tudor/ELAN notes): <https://wiki.archlinux.org/title/Fprint>
- Synaptics Tudor MiS native driver: <https://github.com/vojtapl/synaTudorMiS>
- Synaptics Tudor vendor relink: <https://github.com/Popax21/synaTudor>
- libfprint VCSFW MR !626: <https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/626>
- python-validity: <https://github.com/uunicorn/python-validity>
- ELAN MOC fork: <https://gitlab.freedesktop.org/depau/libfprint/-/tree/elanmoc2>
- ELAN MOC upstream MR !330: <https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/330>
- ELAN MOC Debian/Ubuntu packaging: <https://github.com/Greek64/libfprint-elanmoc2-deb>

Scripts and documentation in this repository are provided under the MIT license (see `LICENSE`). Use at your own risk; no warranty for hardware or authentication behavior.
