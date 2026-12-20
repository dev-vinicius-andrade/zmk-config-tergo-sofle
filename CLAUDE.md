# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A ZMK *user config* (not the firmware source) for the Tergo Sofle split keyboard, run in **dongle mode** with **multi-dongle support**. It is the test bed for the custom ZMK fork `dev-vinicius-andrade/zmk` (branch `feature/multiple-dongles`, checked out locally as the sibling folder `../zmk`). The original upstream-style config lives in `../zmk-config-tergo-sofle`; leave it alone unless porting a stable feature.

## Build / test

There is no local build. Firmware is built by GitHub Actions only:

- `.github/workflows/build.yml` calls the reusable workflow `dev-vinicius-andrade/zmk/.github/workflows/build-user-config.yml@feature/multiple-dongles`, so the **build logic itself lives in the fork**, not here.
- Runs on push to `master`, PRs and `workflow_dispatch`. A push to `master` also publishes a GitHub Release (`v<date>-<run>`) with all `.uf2` files plus `firmware.zip`.
- `build.yaml` is the build matrix. Artifacts: `sofle_dongle_{display,no_display}_{international,abnt2}`, `sofle_left`, `sofle_right`, `reset-firmware`. The international variants pass `-DDTS_EXTRA_CPPFLAGS=-DUSE_INTERNATIONAL_LAYOUT`. The halves are built with `CONFIG_ZMK_SPLIT_ROLE_CENTRAL=n`.
- Testing means flashing the artifacts onto real hardware (nice_nano_v2). The pairing procedure is in `README.en.md` (the full-reset flow is "Full pairing from scratch").

## Architecture (needs several files to see)

- `config/west.yml` pins the `zmk` project to the **fork** (`remote: dev-vinicius-andrade`, `revision: feature/multiple-dongles`), by branch and not by commit. Firmware behaviour changes (peripheral BLE logic, `&dongle_select` behavior, Kconfig `ZMK_SPLIT_PERIPHERAL_DONGLE_PROFILES`) are made in `../zmk`, pushed to that branch, and then a rebuild here picks them up.
- **Roles**: the *dongle* is the central. It loads `config/sofle.keymap` and `config/sofle.conf`. The two halves are peripherals, so most keymap and behavior edits only require reflashing the dongle. Changes to peripheral-side options (e.g. `CONFIG_ZMK_SPLIT_PERIPHERAL_DONGLE_PROFILES`) require reflashing the halves too.
- `config/sofle.conf` holds global options, including `CONFIG_ZMK_SPLIT_PERIPHERAL_DONGLE_PROFILES=3` (range 1–5, one bond slot per dongle).
- `boards/shields/sofle/sofle_dongle.conf` and `.overlay` hold dongle-only tuning: split-link connection parameters, larger position and run queues, and ACL buffers for burst traffic (gaming). Dongle-only settings go here and not in `config/sofle.conf`.
- `boards/shields/dongle_display/` is a custom status-screen shield (widgets: battery, bongo cat, layer, modifiers, HID indicators, output status). It is built only for the `display` dongle variants.

## Multi-dongle behaviour to keep in mind

Implemented in the fork's `app/src/split/bluetooth/peripheral.c`: the peripheral stores up to N dongle addresses, advertises directed to the active slot, and rotates to the next slot on `BT_HCI_ERR_ADV_TIMEOUT`. With a single known slot it periodically falls back to undirected advertising so a new dongle can pair. Day-to-day operation: only one dongle powered near the halves at a time. The `&dongle_select` behavior exists in the fork but is not currently used in `config/sofle.keymap`.

## Notes

- The `scripts/` folder is currently empty.
- If the halves stop connecting after a firmware change, the documented recovery is the full reset-and-repair flow in `README.en.md`.

## Keep the layout stable across deploys

- Firmware and BLE fixes must not touch `config/sofle.keymap`. Check with `git diff <last-deployed-commit> HEAD -- config/sofle.keymap` before pushing to `master`.
- Always flash the same layout variant that is already on the dongle (`abnt2` vs `international`, with or without display).
- A normal `.uf2` flash keeps the settings partition (bonds and keymap edits made with ZMK Studio). `reset-firmware` wipes both, so `flash.ps1` requires `-ConfirmReset` for it. Never run it unasked.
