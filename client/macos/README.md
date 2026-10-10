# EcoWattSense for macOS (native app)

Swift app that shows the hardware power of this Mac live, for a MacBook.

| What | Where it comes from | Password? | Update |
|---|---|---|---|
| Whole Mac power | SMC key `PSTR` | no | every second |
| Adapter input, battery current | SMC `PDTR`, `B0AC`, `B0AV` | no | every second |
| Charge state, percent, time, adapter size, adapter loss | `AppleSmartBattery` (IOKit) | no | once a minute |
| CPU, GPU, Neural Engine, memory, display engine | chip energy counters (IOReport), kept moving by a root `powermetrics` | **once** (setup), see below | every second |
| Rest of the Mac | whole Mac minus the chip parts | derived | |
| From the wall | adapter input + adapter loss | estimate | |

The whole Mac part starts with the app and never needs a password.

## The password, and how to get rid of it

CPU, GPU and memory power come from Apple's energy counters. We checked on a MacBook Pro
M4 Pro (macOS 27.2): reading them needs no root, **but the counters only move while a process
with an Apple entitlement runs**. powermetrics has it. In a test the CPU counter moved for the
3 seconds powermetrics ran and stood still for the next 15 minutes. So there is no way around
root for the chip detail on this macOS. What we can do is ask once instead of every time.

The app tries, in this order, and uses the first that works:

1. `powermetrics` through `sudo -n` as a pump, plus the IOReport counters (CPU, GPU, Neural Engine,
   **memory, display engine**). Needs the one-time setup below.
2. powermetrics through `sudo -n`, its own numbers (CPU, GPU, Neural Engine). Same setup.
3. The IOReport counters alone. Works only if something else keeps them moving.
4. If all of these fail, the card says what to do, and a button asks for the administrator
   password in the macOS dialog, for this session only.

**One-time setup (no password after that).** Run it yourself in Terminal. It changes a system
setting, so the app never does it for you:

```bash
cd client/macos
sudo Scripts/install-passwordless-powermetrics.sh      # adds /etc/sudoers.d/ecowattsense-powermetrics
sudo Scripts/uninstall-passwordless-powermetrics.sh    # removes it again
```

The rule lets your user run `/usr/bin/powermetrics` as root without a password with **exactly**
`--samplers cpu_power,gpu_power,ane_power --format plist -i 1000`. Any other powermetrics call still
asks. powermetrics is in `/usr/bin`, which macOS protects. The catch: any program that runs as you
can start that one command as root. It only reads power numbers. The script checks the rule with
`visudo` before installing it. A test keeps the script and `SudoPowerSource.arguments` in step.

## Are the readings in step?

Not by themselves. We measured it, and the app corrects for it.

- The SMC renews its keys once per tick (about 1.04 s). **PSTR (whole Mac) shows the
  previous tick**, while PDTR (adapter) and the battery current already show the current one.
  Read as they come, the numbers disagree by several watts when the load jumps:
  on battery the Mac used 15.6 W but the battery gave 24.7 W in the same reading.
  `TickAligner` waits for PSTR to change and takes the other keys from the poll before.
  After that `adapter - whole Mac - battery` is 0.00 W in every reading.
- The SMC numbers are also **late**: they describe the time about 0.9 s before they are
  read (`TickAligner.latency`, measured against the IOReport counters in two runs: 0.90 s and
  0.95 s). An earlier measurement against powermetrics gave 1.5 s, because powermetrics has its
  own time frame (`ChipMatcher.powermetricsDelay`). `ChipMatcher` pairs each whole Mac reading with
  the chip sample of the same second. With powermetrics "rest of the Mac" then jitters 4.7 W instead
  of 10.6 W (replayed from a real recording in `SynchronizationTests`). With the IOReport counters
  the newest sample already is the right one, and the jitter is about 5 W.
- So the whole Mac numbers on screen are about 1 s old. All of them are from the same second.
- The delay was measured on one Mac (MacBook Pro M4 Pro, macOS 27). To measure another one:
  `Tools/sync-check/run.sh` (asks for the administrator password, about 80 s, prints the best
  shift). Watch the balance live with `.build/debug/ewsprobe --watch 20`.

## Menu bar, Dock and start at login

- **Menu bar:** the power of the whole Mac sits in the menu bar (leaf icon and watts). Click it for
  a small window with the readings, "Open EcoWattSense", "Settings…" and "Quit".
  A MacBook with a notch hides menu bar items that do not fit. If your menu bar is full, the new
  item may not show. Drag other items out with ⌘, or quit some menu bar apps.
- **Hide to the menu bar:** the red button, ⌘W and the arrow button in the header only HIDE the
  window. The app keeps measuring. A click on the Dock icon, or "Open EcoWattSense", brings it back.
  Quit from the menu bar item, the Dock icon menu, or ⌘Q. With "Show power in the menu bar" off,
  the red button quits the app, as before.
- **Hide the Dock icon (off by default):** while the window is hidden only the menu bar item is
  left. Turn it on only if you can see the menu bar item, or there is no way back to the window.
- **Start at login:** Settings > Startup. It uses the login items of macOS, so macOS may ask you to
  allow it in System Settings > General > Login Items. The app should stay in one place:
  `Scripts/install-app.sh` copies it to `~/Applications`.
- **Icon:** `AppBundle/AppIcon.icns`, made by `swift Scripts/make-icon.swift`.

Why the window is hidden and not closed: SwiftUI loops forever (stack overflow) when a window it saw
closed is shown again, and SwiftUI's `MenuBarExtra` made it loop at launch (1 crash in 6 to 20 starts).
So the menu bar item is plain AppKit (`StatusItemController`), the models are not `@StateObject`s of
the App, and the window is hidden with `orderOut`.

## How much the app costs

An energy monitor should not waste energy. Measured on a MacBook Pro M4 Pro (macOS 27), CPU of the
app as a share of one core, with `top -pid <pid> -stats pid,cpu,idlew` (4 s apart):

| | before | after |
|---|---|---|
| Window visible | 8 to 9% | **3.2%** |
| Window hidden, menu bar only | 8 to 9% | **0.4%** |
| Wakeups per second (hidden) | 5 | **2.4** |
| powermetrics next to it (root, the pump) | 2.5% | **0% while hidden**, 1.9% while visible |

What was found, by profiling with `sample`, per thread CPU (`ps -M`) and small benchmarks:

- **One reading of the IOReport counters costs about 5 ms of CPU, almost whatever the number of
  channels** (278 channels: 5.0% at 8 readings per second, 8 channels: 4.0%, 4 per second: 1.9%,
  2.5 per second: 1.2%). Most of it is kernel time, which `sample` does not show. So the app reads twice
  a second, not eight times. Replayed on a real recording, that is as accurate (1.7 W mean error
  against powermetrics, against 1.8 W at 8 readings) and 1 per second is only a little worse (2.1 W).
  It also subscribes only to the 8 channels it uses.
- **The window was redrawn six to eight times a second**, because the model published every number
  on its own. A third of the CPU was SwiftUI rebuilding the view tree and the chart. Now the screen is
  redrawn at most once a second (`RefreshGate`), and not at all while nobody can see the window.
- **Nobody looks, nothing is read.** While the window is hidden or covered, and the menu bar window is
  closed, the app stops reading CPU, GPU and memory, and the root powermetrics ends. It starts again when
  the window is shown. The whole Mac power (the SMC) and the menu bar title keep running.
  Setting: General > Energy use. The password dialog path is never paused, because it cannot ask again by itself.
- **The menu bar title** is the average of the last 3 seconds, not a number that changes every second. Each
  change makes the menu bar redraw the item for itself and its copies, and that was the only work left
  on the main thread while the window was hidden.
- **SMC:** a key is described once and then read with one call (two before). After a new tick the app waits
  0.75 s before looking again, because the next tick is at least 0.9 s away. The wakeups are given a little
  room so the system can run them together with other work.
- **Not worth it:** reading single properties of the battery instead of all of them. The whole read is 0.23 ms
  once a second (0.02% of a core).

Still open: the root powermetrics costs 1.9% of a core while the window is visible. The counters keep moving
as long as powermetrics runs, and it is not known if a longer interval or fewer samplers would be enough.
The sudoers rule allows exactly one command line, so trying it needs the rule to change.

To measure again:

```bash
open -n .build/EcoWattSense.app
top -l 7 -s 4 -pid $(pgrep -f Contents/MacOS/EcoWattSense | head -1) -stats pid,command,cpu,idlew,power
sample $(pgrep -f Contents/MacOS/EcoWattSense | head -1) 8 -file profile.txt     # where the time goes
```

## Settings (menu EcoWattSense > Settings, ⌘, or the gear button)

Built like System Settings: a sidebar with General, Appearance, Chart, Electricity and About, and grouped settings on the right.


- Appearance: Match macOS (default, dark mode follows the Mac), Light, Dark
- Chart time range: 1, 2 or 5 minutes
- Which lines the chart shows (checkboxes): Whole Mac (default), From the wall, Battery,
  CPU, GPU, Neural Engine, Memory, Display engine, Rest of the Mac. Lines that are an estimate or a difference
  (From the wall, Rest of the Mac) are dashed. Battery is signed: above 0 charging,
  below 0 draining. You can untick everything
- Electricity price in pence per kWh (default 25, a placeholder until the team decides)

## Look at the UI without a password

Demo data is synthetic and the window says so. It is not a measurement.

```bash
open -n .build/EcoWattSense.app --args -demo YES                      # synthetic data, on battery
open -n .build/EcoWattSense.app --args -demo YES -demoPower charging  # or: plugged
open -n .build/EcoWattSense.app --args -demo YES -appearance dark     # force a theme
open -n .build/EcoWattSense.app --args -demo YES -showSettings YES -settingsPage chart   # open Settings on a page (general, appearance, chart, electricity, about)
open -n .build/EcoWattSense.app --args -closeWindowAfter 4 -reopenAfter 3   # try hide and show
open -n .build/EcoWattSense.app --args -showInMenuBar NO -hideDockIcon YES  # settings from the command line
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
