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
swift run FujimmBar --snapshot /tmp/shots  # every layout and state as PNG
swift run FujimmBar --layout b             # open on a candidate layout (a…e)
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
| Glass card | `GlassPanel` | `.glassCard`, `.material`, `.system`, `.flat(Color)` |
| Hairlines, free content | `PanelDivider`, `PanelSection` | |
| (new) swipeable pages | `SwipePager`, `PagerControls`, `PageDots` | page count, index binding, page builder |
| (new) month grid | `MonthCalendar` | months, `[day key: CalendarMark]`, selection |
| (new) verdict ring | `RingGauge` | value, gradient, centre content |
| (new) buttons and chips | `PrimaryActionButton`, `PillButton`, `StatusChip` | title, icon, tint |
| (new) one-line header | `CompactHeader` | title, subtitle, value, chip |

Icons are values (`PanelIcon.symbol`, `.multicolor`, `.tinted`, `.palette`,
`.pulsing`, `.asset`), so models carry them and views stay dumb. Sizes and
fonts are in `GlassMenuTheme`; override per panel with `.glassMenuTheme(_:)`.

`PanelSnapshot` renders any panel to PNG without a window. Glass and
materials do not render there, so snapshots use `.flat(...)` on a
`SnapshotBackdrop`.

To use the kit in another project, see
[`docs/claude-code/glassmenukit-integration.md`](../docs/claude-code/glassmenukit-integration.md).

## FujimmBar

```
Sources/FujimmBar/
├── FujimmBarApp.swift       entry: MenuBarExtra, Settings, --snapshot, --probe
├── Model/Models.swift       CardInfo, RunSummary, BackupState, DayBucket…
├── Engine/
│   ├── FujimmEngine.swift   protocols: FujimmEngine, DiskControlling
│   ├── CLIEngine.swift      runs fujimm, decodes its JSON
│   ├── DiskutilService.swift mount, unmount, eject, list removable volumes
│   ├── ProcessRunner.swift  Process with concurrent pipes, SIGINT on cancel
│   └── MockWorld.swift      demo cards and disks
├── Store/BarStore.swift     state, refresh triggers, actions
└── Views/
    ├── FujimmPanel.swift    shows the selected layout
    ├── PanelLayout.swift    the five candidates
    ├── Layouts/             Weather, Calendar, Filmstrip, Essential, Volumes
    ├── SharedSections.swift rows, devices, footer, day detail, eject flow
    ├── Presentation.swift   wording and glyphs for every state
    └── SettingsView.swift
```
