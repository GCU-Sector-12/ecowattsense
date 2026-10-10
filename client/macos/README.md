# EcoWattSense for macOS (native app)

Swift app that shows the hardware power of this Mac live. It reads CPU, GPU and
Neural Engine power from Apple's `powermetrics` (Apple Silicon). `powermetrics`
needs root, so the app asks for the administrator password when you press Start.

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
swift test                  # 28 tests, no root needed
Scripts/build-app.sh        # builds .build/EcoWattSense.app (ad hoc signed)
open .build/EcoWattSense.app
```

The app is signed ad hoc, so it runs on the Mac that built it. A copy for other
people needs Developer ID signing and notarisation (paid Apple Developer account).

## Settings (menu EcoWattSense > Settings, or the gear button)

- Appearance: Match macOS (default, dark mode follows the Mac), Light, Dark
- Chart time range: 1, 2 or 5 minutes
- Electricity price in pence per kWh (default 25, a placeholder until the team decides)

## Look at the UI without a password

Demo data is synthetic and the window says so. It is not a measurement.

```bash
open -n .build/EcoWattSense.app --args -demo YES                      # synthetic data
open -n .build/EcoWattSense.app --args -demo YES -appearance dark     # force a theme
open -n .build/EcoWattSense.app --args -demo YES -showSettings YES    # open Settings
```

## Notes

- The password dialog source (`FifoPowerSource.administratorPrompt`) is temporary.
  Root `powermetrics` writes into a named pipe in a folder only this user can reach.
  The final design (launch daemon or sudoers rule) replaces it.
- We wrap `powermetrics` on purpose. On macOS 27 the IOReport energy counters need
  an Apple-only entitlement that our own binary cannot get.
- Light colors come from `docs/design/ui-tokens.json`. Dark colors are new and live
  in `Sources/EcoWattSenseApp/Palette.swift`.
