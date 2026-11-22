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

## The main window

The window has the look of the Windows tray client (same sizes, same colors, same words). Default size 1000 x 700, minimum 900 x 660.

- **Sidebar** (210 wide): "EcoWattSense", "Computer Energy Monitor", the items "This computer" and "Settings", and the slogan at the bottom.
  "Settings" shows the settings page of the suite. The Settings window of the Mac (menu bar item, ⌘,) is still there.
- **Page "This computer"**: the title row (name of this Mac, the cloud of the server status, the button "Hide to the menu bar"), six cards in
  two columns, the heading "Last 24 hours" with the 24 hour chart, and the heading "This Mac in detail" with "Where the power goes",
  "Power over time" and "Energy since start". The page scrolls when it is taller than the window.
  - **Monitoring** (green): "Measuring", "Not measuring" or "Demo data", the last measurement, and the donut "Energy by state (24 h)" with the legend.
  - **Level**: "L1" when the whole Mac is read, "L4" when only parts are, "Unknown" before the first reading.
  - **Power**: the power of the newest history row (less than 3 minutes old), else the live reading; the energy of today; the source (Mains, Battery).
  - **Last report** (amber): the time and the result word (ok, network, unauthorised, rejected, server_error), the number of waiting reports,
    and the button "Send now" (one try in 30 seconds). "Sending is off" while sending is off.
  - **Device id**: the first 8 characters of the id in `device.json`. **From the wall (estimate)**: as before.
- **History.** Every whole Mac reading feeds a minute builder. Each finished minute is one row in `<files folder>/history/<yyyy-MM-dd>.csv`
  (UTC day, the same file form as the Windows client, files older than 2 days are deleted). The open minute is written when the Mac goes to
  sleep and when the app quits. The demo mode writes nothing. The 24 hour views read the files again when a row was written, and only while the
  window is visible. A value that cannot be read is shown as "Unknown" or "No data", never as 0.
- **Local version.** At launch (not in demo mode) the app answers `GET http://127.0.0.1:47613/version` with its version, for the dashboard. A busy port is skipped.
- **Look at it without a real history.** Use the demo flags below with `-filesFolder <empty folder>`. The demo mode writes no history, so put a
  history file into `<folder>/history/` first (see the file form in `Sources/EcoWattSenseCore/History/HistoryRowFormat.swift`).

## Menu bar, Dock and start at login

- **Only one copy runs.** A second start does not open a second program: it asks the running copy to show its
  window (like a click on the icon in the Dock) and ends at once. The rule is "one copy for each folder of
  files", kept with a lock on `instance.lock` in the folder (`InstanceLock`). The system gives the lock back
  by itself when the app quits or crashes, so there is no old lock to clean up. Two copies started at the
  same moment cannot both pass. A copy with its own folder (`-filesFolder`, `Scripts/first-launch-test.sh`)
  is another program on purpose, so the first start can be tried next to the real app.

- **Menu bar:** the power of the whole Mac sits in the menu bar (leaf icon and watts). Click it for
  a small window with the readings, "Open EcoWattSense", "Settings…" and "Quit".
  A MacBook with a notch hides menu bar items that do not fit. If your menu bar is full, the new
  item may not show. Drag other items out with ⌘, or quit some menu bar apps.
- **Hide to the menu bar:** the red button, ⌘W and the button "Hide to the menu bar" on the page only HIDE the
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
| Window visible | 9 to 11% | **3.2%** |
| Window hidden, menu bar only | 8 to 10% (measured after the first change) | **0.4%** |
| Wakeups per second | 5 (visible) | **2.4** (hidden) |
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

## Settings (menu bar item > Settings…, or ⌘,)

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
open -n .build/EcoWattSense.app --args -demo YES -showSettings YES -settingsPage chart   # open Settings on a page (general, appearance, chart, electricity, server, about)
open -n .build/EcoWattSense.app --args -closeWindowAfter 4 -reopenAfter 3   # try hide and show
open -n .build/EcoWattSense.app --args -showInMenuBar NO -hideDockIcon YES  # settings from the command line
open -n .build/EcoWattSense.app --args -demo YES -chartSeries wholeMac,wall,cpu,rest   # pick chart lines

.build/debug/ewsprobe --system      # print the whole Mac reading in the terminal (no root)
```

## Connect and the Settings page of the main window

- **Connect (Settings > Server, under the key row).** The button asks the server for a code instead of
  typing the key. It shows "Code: ABCD-EFGH", opens `<address>/connect?code=...` in the default browser,
  and waits while the admin approves this Mac in the dashboard. The key is saved with the same code as the
  Save button (Keychain), the line says "Connected." and the key is never shown. It uses the name in the
  "This Mac" field. After the approval the key is saved first, then the same name (same code as the Save
  button of the name row), only when it is valid and not the stored one; an empty field never clears the
  stored name; a failed name save keeps the key and the line says "Connected. The name was not saved."
  Cancel, a change of the address, or closing the Settings window ends the wait.
  A failure shows one line. The logic is `ConnectModel` (tests with a fake client and a fake key store),
  the talking to the server is `ConnectClient` in Core. Do not press Connect against a real server to test it.
- **Settings page (`SuiteSettingsPage`).** Read only: the server, this computer and the client version, with
  "Change..." and "Rename..." that open the Settings window on its Server page
  (`SettingsWindow.open(.server)`). The texts are in `SuiteSettingsText`. A value the app does not know says
  "unknown". The key line asks the Keychain if the item exists (never for the key itself).
- To draw the page into PNG files: `EWS_SNAPSHOT_DIR=/some/folder swift test --filter writeTheSuiteSettingsSnapshots`.

## Sending reports to the server (off by default)

The app can send a report every few minutes to the team server. Nothing is sent until you turn it on:
Settings > Server, switch on "Send reports to the server", enter the address and paste the key.
The key goes to the macOS Keychain, not to the settings.

**What a report holds, and nothing else:** a random ID of this Mac (made at the first start), the time,
the seconds the report covers, the state (active, idle, unused), seconds since the last key or mouse
move, CPU load, whether the screen is locked, whether the Mac runs on its battery (`on_battery`, a JSON true or false), `macos` and `laptop`, and three energies in microjoules:

| Field | Meaning |
|---|---|
| `energy_uj` | what the Mac took from the grid (the wall socket): its own work, the charging and the adapter loss. **0 on the battery.** This is the number that is billed (estimate) |
| `battery_energy_uj` | what went into the battery (above 0, charging) or came out of it (below 0, on battery) (measured) |
| `device_energy_uj` | what the Mac used for its own work, from the grid or the battery. For analysis, not billed (measured) |

**The rule: we count what comes from the wall socket.** A Mac on its battery takes nothing from the grid, so
its energy is 0. The battery is only a buffer. What it gave is paid when it is charged again, and that
charging is in `energy_uj` then. If we counted the work on the battery too, the same energy would count
twice. Charging is a big part of what a plugged in laptop draws: on the real capture of this Mac (96 W
adapter, battery at 95%) it used 14.5 W, but the socket gave about 45 W. A report with only the work would
show a third of the draw. Measured live while charging: the Mac used 11 to 13 W, about 60 W went into
the battery and about 80 W came from the socket.

Roughly, `energy_uj` is `device_energy_uj` plus `battery_energy_uj` plus the adapter loss, while the
charger is connected. The sums run second by second, so an interval in which the charger was unplugged
keeps both parts.

**A report is sent on the battery too.** The state (active, idle, unused) and the "no data" check of the
server depend on reports, and a laptop used on its battery is in use. On the battery `energy_uj` is a plain
0. It is never left out: the server fills a missing number from its table, which would invent energy.
A laptop that is charged at home shows its energy at home. Telling the site from home is left for the
evaluation (YouTrack EWS-14).

Never sent: your name, the name of this Mac, its network address,
window titles, files, or anything you type. The format is the contract of the API example
(`report.schema.json`). The tests read its examples from `Tests/EcoWattSenseCoreTests/Fixtures/contract`.

How it works:

- **On connecting** the app pulls the settings from the server: report interval, ping interval, the
  idle and unused limits, the price and the CO2 factor. Keys it does not know are ignored. The last
  settings are kept in a file, so the next start works without the server.
- **The reports** are made from the same whole Mac readings as the chart (SMC), also while the window
  is hidden. Energy is the sum of power times time. When the report interval has passed, the interval
  ends and a report is written to the file `reports.json`. The state comes from the idle seconds and the
  limits of the server (default: idle after 10 minutes, unused after 60 minutes).
- **A report is marked as sent** only when the answer of the server says it has it. A web page, an error or
  a half answer is not a "sent".
- **The file is a circular buffer of the last 7 days.** When it is full, or a report is older than 7 days,
  the oldest go first, also when they were not sent. Settings > Server counts them ("Lost").
- **Sleep.** When the Mac goes to sleep, the interval so far becomes a short report with its real length
  (`interval_seconds` is the time the report covers, not the setting). The first reading after waking
  starts a new interval. The night is not in any report, so the dashboard shows "No data" for it.
- **The name of this Mac.** Settings > Server > This Mac. The name is what you type there, for the
  dashboard (for example "Lab 1 PC 03"). It is empty by default, and the app never reads the network name
  of the Mac. It goes to the server (`PUT /api/devices/{id}`) when the Mac first connects, and again each time
  you press Save, also when the name did not change (that also registers the Mac again if the server lost it).
  An empty name removes the name. If the server is away, it is sent when it is back. If the server lost its data
  (the answer to the ping says `registered: false`), the name is sent again by itself. If the server refuses a
  name, the screen says so, and the reports go on.
- **Where the name shows.** The name is a small tag at the top right of the page "This computer", next to the title, and a line
  at the top of the menu bar window. Nothing is shown when there is no name.
- **Price and CO2.** While sending is on, the price of the server is used for the cost per day. The price in
  Settings > Electricity is used when sending is off, or when no server ever gave one.
- **Ping and commands.** Every ping interval (default 60 s) the app asks the server if there is
  anything to do. The commands are `set_interval`, `report_now`, `flush_buffer`, `clear_buffer`
  (empties the whole buffer) and `pull_settings`. Each is answered in the next ping, and a command that
  comes twice runs once. A command the app does not know is answered "unsupported".

What happens when something is wrong (the status is in Settings > Server and as a small cloud at the top right of the page "This computer"):

| Situation | Status | What the app does |
|---|---|---|
| Wi-Fi off or not connected | No network | Does not try. Tries when the network is back. |
| Login page of a public Wi-Fi (status 200 with a web page), or another service | Network blocked | Nothing is marked as sent. Tries later. |
| DNS, timeout, refused, 5xx, tunnel down (530) | Server unreachable | Tries again after 10 s, then 20, 40 ... up to 5 min. |
| Certificate problem | Secure connection failed | Same, and the check is never skipped. |
| 503 from the server | Maintenance | Waits for `Retry-After` (5 s to 5 min). |
| 401 | Wrong key | Tries again every 5 min. A new key or address starts it at once. |
| 422 | Data refused | Tries again every 5 min. |
| Report refused by the server | (in the count "refused") | Marked, never sent again. |

A server on this Mac (`localhost`, `127.0.0.1`) is used even when the Mac has no network. `http://` is only
accepted for this Mac and the local network, so the key never travels in the open over the internet.

Files: `~/Library/Application Support/EcoWattSense/` has `device.json` (the ID, kept even if the settings
are reset), `reports.json`, `server-settings.json` and `registration.json` (what the server confirmed about this Mac). The key is in the Keychain (service
`uk.co.ecowattsense.mac`, account `server-key`). After a new build, macOS may ask once if the new
version may use the key, because the app is signed ad hoc. Choose "Always Allow".

Trying it against the API example (the project outside the repository):

```bash
# the key is read from the environment, not from the command line, so it does not show in `ps`
EWS_CLIENT_KEY=... .build/EcoWattSense.app/Contents/MacOS/EcoWattSense \
  -sendReports YES -serverURL http://127.0.0.1:8000 -reportInterval 10 -pingInterval 5
# the same without a window, with the real readings. Files go to a new temporary folder.
EWS_CLIENT_KEY=... .build/debug/ewsprobe --send 35 --server http://127.0.0.1:8000 --report-interval 10 --ping-interval 5
.build/debug/ewsprobe --activity    # idle time, screen lock and CPU load, as the reports see them
```

**The first start, tried safely.** `Scripts/first-launch-test.sh` runs a COPY of the app that has its own bundle
identifier and an empty folder of files. So it has empty settings, a new ID of the computer, no buffer and nothing
registered, as on a Mac that never ran the app. Your own settings, files and Keychain item are not touched.
Quit the copy and the script removes what it made.

```bash
EWS_CLIENT_KEY=... Scripts/first-launch-test.sh                       # server on this Mac, interval from the server
EWS_SERVER=https://ews.example.com EWS_REPORT_INTERVAL=5 EWS_CLIENT_KEY=... Scripts/first-launch-test.sh
```

`-filesFolder DIR` (what the script uses) keeps the files of the client in DIR. Together with a server that has
`report_interval_seconds` 5 (`PUT /_dev/settings` of the API example), reports come every 5 seconds.

`-reportInterval` and `-pingInterval` are for testing only. They win over the server and over commands, and
they are never saved. The demo mode (`-demo YES`) never sends: its numbers are made up.

## Notes

- The password dialog source (`FifoPowerSource.administratorPrompt`) is temporary.
  Root `powermetrics` writes into a named pipe in a folder only this user can reach.
  The final design (launch daemon or sudoers rule) replaces it.
- We wrap `powermetrics` on purpose. On macOS 27 the IOReport energy counters need
  an Apple-only entitlement that our own binary cannot get.
- Light colors come from `docs/design/ui-tokens.json`. Dark colors are new and live
  in `Sources/EcoWattSenseApp/Palette.swift`.
