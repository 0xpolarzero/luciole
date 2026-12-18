# Luciole

Ultra-lightweight native macOS menu bar utility for Apple Silicon MacBooks to control lid-closed sleep behavior with hardware safety guardrails.

Zero polling timers. Zero Electron/SwiftUI overhead. Pure Swift + AppKit + IOKit (**~0.0% CPU at idle**).

## Modes

| Mode | Lid closed on AC | Lid closed on Battery | Power modes |
|---|---|---|---|
| **Secteur actif** *(default)* | Stays awake (display off, Wi-Fi & background tasks uninterrupted) | Normal sleep *(forces immediate sleep if unplugged while already closed)* | Untouched (preserves High Power on AC) |
| **Bag Mode** | Hands off seamlessly to *Secteur actif* when plugged back in | Stays awake in **Low Power Mode** with active safety guardrails | Temporarily sets battery to Low Power (`powermode 1`), restores original value on exit |
| **Veille totale** | Normal sleep | Normal sleep | Untouched |

## Safety Guardrails

- **Battery floor (default 20%, configurable 15–30%):** Automatically exits Bag Mode, restores battery power mode, re-enables sleep, and forces sleep if the lid is closed. Refuses Bag Mode activation at or below threshold.
- **Thermal protection:** Monitors native macOS `ProcessInfo.ThermalState` with zero polling:
  - `.serious` sustained for 30s → exits Bag Mode + forces sleep if lid closed.
  - `.critical` → immediate (0s) cutoff + sleep.
- **Anti-forget duration:** Choose `1 h`, `2 h`, `4 h`, or `Sans limite` (single one-shot deadline timer, zero periodic ticks).
- **Auto-exit on AC reconnect:** If armed on AC before leaving, waits until battery power is actually seen, then seamlessly switches back to *Secteur actif* once plugged in again without interrupting running work.
- **Unplug while closed:** Instantly re-enables sleep and invokes `pmset sleepnow` if unplugged while already closed in *Secteur actif*.
- **Optional auto-lock on lid close:** Locks the macOS session (`SACLockScreenImmediate`) whenever closing the lid without sleeping (skipped when an external display is connected; toggleable in 1 click from the menu).
- **Crash & quit safety:** Restores normal sleep (`SleepDisabled = 0`) and original battery power mode synchronously on quit/`SIGTERM`/`SIGINT`/power-off, and recovers any persisted state on next launch.

## Architecture

- `Sources/LucioleCore`: Pure, deterministic Swift state machine (`GuardrailEngine`) with full unit test coverage (`Tests/LucioleCoreTests`).
- `Sources/Luciole`: Pure AppKit menu bar executable driven exclusively by kernel/IOKit callbacks (`IOPSNotification`, `IOPMrootDomain` clamshell interest, `ProcessInfo.thermalStateDidChangeNotification`, `NSWorkspace.didWakeNotification`).
- `Scripts/luciole-power-helper`: Root-owned (`0755`) whitelisted wrapper invoked via a strictly scoped `/etc/sudoers.d/luciole` entry — no background root daemon, no password prompts.

## Build & Install

```bash
make test      # Run unit tests
make bundle    # Build release binary, generate .icns, assemble build/Luciole.app
make install   # Install helper, scoped sudoers rule, and /Applications/Luciole.app
```

Uninstall cleanly (and restore normal sleep):

```bash
make uninstall
```
