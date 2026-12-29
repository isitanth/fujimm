# App: FujimmBar and GlassMenuKit

A menu bar front end for fujimm, and the panel kit it is built from. Plan,
decisions and status: [`docs/menubar-app.md`](../docs/menubar-app.md).

macOS 27 or later, Xcode 27. `GlassMenuDemo` is a replica of the macOS Weather
panel built only from GlassMenuKit, to keep the kit faithful to it. `FujimmBar`
is the app, which is called Fujimm once it is bundled.

```bash
swift run FujimmBar                        # demo data, no card needed
swift run FujimmBar --live                 # the real fujimm binary and diskutil
swift run FujimmBar --tune                 # the real panel moving on demo data, its spring and glass on sliders
swift run FujimmBar --probe --live         # headless: print what the engine sees
swift run FujimmBar --snapshot /tmp/shots  # every state, light and dark, on simulated glass, plus final.png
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
| The panel window itself | `MenuBarPanel` | menu bar glyph, `title`, `onOpen`, any view |
| One glass surface | `GlassPanel` | `.glassCard` (tinted by `GlassMenuTheme.glassTint`), `.system`, `.flat(Color)`, `.simulatedGlass` |
| Not in Weather: several surfaces, items that travel between them | `ZoneBoard` | the zones, the items, which zone each is in; header, tile and placeholder views |
| Grouping surface | `.panelPlatter()` | wraps any rows |
| Hairlines, free content | `PanelDivider`, `PanelSection` | |
| Swipeable pages | `SwipePager`, `PagerControls`, `PageDots` | page count, index binding, page builder |
| Month grid | `MonthCalendar` | months, `[day key: CalendarMark]`, selection |
| Verdict ring | `RingGauge` | value, gradient, centre content |
| Buttons | `PanelButtonStyle` on any `Button`; `PrimaryActionButton`, `PillButton`, `RowActionButton` | `.standard`, `.prominent`, `.icon`; title, icon, tint |
| Progress, waiting, status | `PanelProgressBar`, `PanelSpinner`, `StatusChip` | value and tint; title, icon, tint |
| One-line header | `CompactHeader` | title, subtitle, value, chip |

Glass is what a panel is made of, and nothing on top of it is glass:
`GlassSurface` is the only file that calls `glassEffect`, and it goes behind the
content, never around it. Controls and groups are fills.

Icons are values (`PanelIcon.symbol`, `.multicolor`, `.tinted`, `.palette`,
`.pulsing`, `.asset`), so models carry them and views stay dumb. Sizes and
fonts are in `GlassMenuTheme`, durations and springs in `PanelMotion`
(`theme.motion`); override per panel with `.glassMenuTheme(_:)`.

`PanelSnapshot` renders any panel to PNG without a window. Real glass and
materials do not render there: put the panel in a `GlassPreviewStage` with
`background: .simulatedGlass` to get the wallpaper blurred and tinted behind
it. That is enough to judge the layout, the words and the colours, not what the
real glass does to them: content drawn under the glass looks right in every
picture. After a change to what lies on what, look at the real panel too
(`GLASSMENU_OPEN_PANEL=1`).

To use the kit in another project, see
[`docs/claude-code/glassmenukit-integration.md`](../docs/claude-code/glassmenukit-integration.md).

## FujimmBar

```
Sources/FujimmBar/
├── FujimmBarApp.swift       entry: MenuBarPanel, Settings, --snapshot, --probe
├── Model/
│   ├── Models.swift         CardInfo, RunSummary, BackupState, CardFigures, DayBucket…
│   └── PanelDevice.swift    one volume in the panel, and the zone it is in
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
│   ├── Events.swift         what is worth a notification: insertions, how an import ended
│   └── KnownVolumes.swift   what a volume was the last time it was mounted
├── Glyph/                   the animated menu bar glyph
├── Tuning/                  --tune: the panel's motion and glass on sliders
└── Views/
    ├── FujimmPanel.swift    the panel: two zones, their headers, the commands
    ├── DeviceTile.swift     one volume: its row, its action, its menu
    ├── CardDetail.swift     a mounted card's backup: percentage, action, days
    ├── EjectFlow.swift      what is asked before a card is ejected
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

`Tests/GlassMenuKitTests` holds the kit's arithmetic: where zones, tiles and the
window go, and what a press on the screen lands on. It also holds the two things
that only views can show: that nothing is drawn under the glass, read from the
layers of a window kept off every screen, and that the panel hangs from its top
edge. `Tests/FujimmBarTests` holds
the app's logic: decoding the CLI's JSON, the panel's states and words, the
store's moves and failures against a world that answers at once or when it is
told to, the login switch for every SMAppService status, the DiskArbitration
description and the debouncer, the insertion rule, which event produces which
notification, and Stop down to the process, with a script in fujimm's place. No
window there, no card, no fujimm, and never the notification center.
