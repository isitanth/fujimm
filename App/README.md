# App: FujimmBar and GlassMenuKit

A menu bar front end for fujimm, and the panel kit it is built from. Plan,
decisions and status: [`docs/menubar-app.md`](../docs/menubar-app.md).

`GlassMenuDemo` is a replica of the macOS Tahoe Weather panel built only from
GlassMenuKit, to keep the kit faithful to it. `FujimmBar` is the same
skeleton with fujimm content.

```bash
swift run FujimmBar                        # demo data, no card needed
swift run FujimmBar --live                 # the real fujimm binary and diskutil
swift run FujimmBar --probe --live         # headless: print what the engine sees
swift run FujimmBar --snapshot /tmp/shots  # every state on simulated glass, plus final.png
swift run FujimmBar --window-snapshot /tmp/shots   # the same, through a real AppKit window
GLASSMENU_OPEN_PANEL=1 swift run FujimmBar # opens the real panel at launch, for screencapture -l
../scripts/bundle-app.sh --install         # the real app, in /Applications (login item, notifications)
swift run GlassMenuDemo                    # the Weather replica
open Package.swift                         # Xcode, with #Preview canvases
```

This package is separate from the CLI's on purpose: `swift build` at the
repository root still builds fujimm alone, with no SwiftUI.

## GlassMenuKit

| Weather panel | Component | Swap the content with |
|---|---|---|
| City, temperature, condition, high / low | `HeaderSummary` | `title`, `value`, `statusIcon`, `statusTitle`, `statusDetail` |
| Air quality bar | `GaugeRow` | `value` 0…1, any `Gradient`, `.marker` or `.fill` |
| Hourly forecast | `ColumnStrip` | `[StripItem]` (label, icon, optional caption, value) |
| City rows | `ListRow` | title, `PanelIcon`, value, `action`, `accessory`, `.contextMenu` |
| "Other Places ˅" | `DisclosureSection` | title, rows inside |
| "Open Weather" | `FooterRow` | title, optional icon, `KeyboardShortcut` |
| The panel window itself | `MenuBarPanel` | menu bar glyph, `cornerRadius`, appearance, `onOpen`, any view |
| Glass card | `GlassPanel` | `.glassCard` (tinted by `GlassMenuTheme.glassTint`), `.material`, `.system`, `.flat(Color)`, `.simulatedGlass` |
| Grouping surface | `.panelPlatter()` | wraps any rows |
| Hairlines, free content | `PanelDivider`, `PanelSection` | |
| Swipeable pages | `SwipePager`, `PagerControls`, `PageDots` | page count, index binding, page builder |
| Month grid | `MonthCalendar` | months, `[day key: CalendarMark]`, selection |
| Verdict ring | `RingGauge` | value, gradient, centre content |
| Buttons and chips | `PrimaryActionButton`, `PillButton`, `RowActionButton`, `StatusChip` | title, icon, tint (glass on macOS 26+) |
| One-line header | `CompactHeader` | title, subtitle, value, chip |

Icons are values (`PanelIcon.symbol`, `.multicolor`, `.tinted`, `.palette`,
`.pulsing`, `.asset`), so models carry them and views stay dumb. Sizes and
fonts are in `GlassMenuTheme`; override per panel with `.glassMenuTheme(_:)`.

`PanelSnapshot` renders any panel to PNG without a window. Real glass and
materials do not render there: put the panel in a `GlassPreviewStage` with
`background: .simulatedGlass` to get the wallpaper blurred and tinted behind
it, an approximation good enough to judge the look.

To use the kit in another project, see
[`docs/claude-code/glassmenukit-integration.md`](../docs/claude-code/glassmenukit-integration.md).

## FujimmBar

```
Sources/FujimmBar/
├── FujimmBarApp.swift       entry: MenuBarPanel, Settings, --snapshot, --probe
├── Model/Models.swift       CardInfo, RunSummary, BackupState, DayBucket…
├── Engine/
│   ├── FujimmEngine.swift   protocols: FujimmEngine, DiskControlling
│   ├── CLIEngine.swift      runs fujimm, decodes its JSON
│   ├── DiskutilService.swift mount, unmount, eject, list removable volumes
│   ├── DiskWatcher.swift    DiskArbitration callbacks: when to refresh, volume UUIDs
│   ├── Notifier.swift       UserNotifications behind a bundle check, the delegate
│   ├── LoginItem.swift      open at login (SMAppService.mainApp), where the app runs from
│   ├── Log.swift            os.Logger categories, one subsystem
│   ├── ProcessRunner.swift  Process with concurrent pipes, SIGINT on cancel
│   └── MockWorld.swift      demo cards and disks
├── Store/
│   ├── BarStore.swift       state, refresh triggers, actions
│   └── Events.swift         what is worth a notification: insertions, how an import ended
└── Views/
    ├── FujimmPanel.swift    the panel: header, card platters, other volumes, commands
    ├── CardPlatter.swift    one card: capacity, state, progress, swipeable days
    ├── PanelChrome.swift    header, volume rows, footer, menus, eject confirmation
    ├── Presentation.swift   wording and glyphs for every state, notifications, the login switch
    └── SettingsView.swift   backup options, open at login
```

What only the installed bundle does: the login item (from `/Applications`
only) and notifications. Under `swift run` there is no bundle, so the login
switch is disabled and the notifier sends nothing; `UNUserNotificationCenter`
would kill a process with no bundle. Live mode, bundled or `--live`, follows
disks through DiskArbitration; demo data has no watcher.

Every DiskArbitration callback, every refresh with what triggered it, the
login item and the notifications are logged at `.notice`:

```bash
/usr/bin/log show --last 5m --style compact --predicate 'subsystem == "com.isitanth.FujimmBar"'
```

`Tests/FujimmBarTests` holds the pure logic only: decoding the CLI's JSON,
the panel's states, the login switch for every SMAppService status, the
DiskArbitration description and the debouncer, the insertion rule, and which
event produces which notification. No window, no card, no subprocess, and
never the notification center.
