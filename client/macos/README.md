# EcoWattSense for macOS (native app)

Swift app that shows the hardware power of this Mac live, for a MacBook.

| What | Where it comes from | Root? | Update |
|---|---|---|---|
| Whole Mac power | SMC key `PSTR` | no | every second |
| Adapter input, battery current | SMC `PDTR`, `B0AC`, `B0AV` | no | every second |
| Charge state, percent, time, adapter size, adapter loss | `AppleSmartBattery` (IOKit) | no | once a minute |
| CPU, GPU, Neural Engine | Apple's `powermetrics` | **yes** (password dialog) | every second |
| Rest of the Mac | whole Mac minus CPU, GPU and Neural Engine | derived | |
| From the wall | adapter input + adapter loss | estimate | |

The whole Mac part starts with the app and needs no password. CPU, GPU and Neural
Engine are only a part of the total (display, memory, storage, wireless and fans are
the rest), so they are read only when you press "Show CPU, GPU and Neural Engine".

"From the wall" is an estimate. A Mac cannot measure the AC side, so we take the DC
power the adapter delivers and add the adapter's own loss (about 9%). The loss is
stored by the battery controller in units of mW / 3.6. This was checked against the
controller's own `WallEnergyEstimate` on a real capture, not against a meter at the
socket. The SMC keys are not documented by Apple.

```
Sources/EcoWattSenseCore   parser, decoder, power sources, cost (no UI, fully tested)
Sources/EcoWattSenseApp    SwiftUI window, settings, theme
Sources/ewsprobe           small command line probe
Tests/                     run with: swift test
AppBundle/Info.plist       used by Scripts/build-app.sh
```

## Build and run

```bash
cd client/macos
swift test                  # 61 tests, no root needed
Scripts/build-app.sh        # builds .build/EcoWattSense.app (ad hoc signed)
open .build/EcoWattSense.app
```

The app is signed ad hoc, so it runs on the Mac that built it. A copy for other
people needs Developer ID signing and notarisation (paid Apple Developer account).

## Settings (menu EcoWattSense > Settings, or the gear button)

- Appearance: Match macOS (default, dark mode follows the Mac), Light, Dark
- Chart time range: 1, 2 or 5 minutes
- Which lines the chart shows (checkboxes): Whole Mac (default), From the wall, Battery,
  CPU, GPU, Neural Engine, Rest of the Mac. Lines that are an estimate or a difference
  (From the wall, Rest of the Mac) are dashed. Battery is signed: above 0 charging,
  below 0 draining. You can untick everything
- Electricity price in pence per kWh (default 25, a placeholder until the team decides)

## Look at the UI without a password

Demo data is synthetic and the window says so. It is not a measurement.

```bash
open -n .build/EcoWattSense.app --args -demo YES                      # synthetic data, on battery
open -n .build/EcoWattSense.app --args -demo YES -demoPower charging  # or: plugged
open -n .build/EcoWattSense.app --args -demo YES -appearance dark     # force a theme
open -n .build/EcoWattSense.app --args -demo YES -showSettings YES    # open Settings
open -n .build/EcoWattSense.app --args -demo YES -chartSeries wholeMac,wall,cpu,rest   # pick chart lines

.build/debug/ewsprobe --system      # print the whole Mac reading in the terminal (no root)
```

## Notes

- The password dialog source (`FifoPowerSource.administratorPrompt`) is temporary.
  Root `powermetrics` writes into a named pipe in a folder only this user can reach.
  The final design (launch daemon or sudoers rule) replaces it.
- We wrap `powermetrics` on purpose. On macOS 27 the IOReport energy counters need
  an Apple-only entitlement that our own binary cannot get.
- Light colors come from `docs/design/ui-tokens.json`. Dark colors are new and live
  in `Sources/EcoWattSenseApp/Palette.swift`.
