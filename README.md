# Luciole

A tiny, native macOS menu bar app that controls whether your MacBook stays awake when you close the lid — with built-in battery and thermal safety guardrails.

Built in pure Swift. Uses **0% CPU at idle** (no background polling, no Electron).

## Modes

| Mode | Lid closed on power | Lid closed on battery |
|---|---|---|
| **AC Awake** *(default)* | Stays awake (screen off, Wi-Fi & tasks keep running) | Sleeps normally |
| **Bag Mode** | Switches back to *AC Awake* once reconnected | Stays awake in Low Power Mode, with safety cutoffs |
| **Always Sleep** | Sleeps normally | Sleeps normally |

## Safety Guardrails

- **Unplugged while closed:** In *AC Awake*, unplugging the charger while the lid is already closed immediately puts the Mac to sleep so it never stays on inside a bag.
- **Low battery cutoff:** *Bag Mode* automatically stops and sleeps if battery drops to your chosen limit (default `20%`, configurable from `15%` to `30%`).
- **Overheat protection:** *Bag Mode* automatically stops and sleeps if the Mac gets hot for 30 seconds, or immediately on critical heat.
- **Anti-forget timers & auto-exit:** Pick `1 Hour`, `2 Hours`, `4 Hours`, or `No Limit`. Plugging back into power exits *Bag Mode* smoothly into *AC Awake* without interrupting running work.
- **Lock on lid close:** Optionally locks your screen whenever closing the lid without sleeping (automatically skipped when an external display is connected).
- **Safe exit:** Quitting Luciole always restores normal macOS sleep and your previous battery power mode.

## Install

Requires macOS 14+ (Apple Silicon) and Xcode Command Line Tools.

```bash
git clone https://github.com/0xpolarzero/luciole.git
cd luciole
make install
open -a Luciole
```

`make install` builds `/Applications/Luciole.app` and sets up a minimal permission rule so Luciole can toggle sleep without asking for your password every time.

To uninstall and restore normal sleep:

```bash
make uninstall
```

## Development

```bash
make test     # Run unit tests
make bundle   # Build build/Luciole.app without installing
```

## License

MIT
