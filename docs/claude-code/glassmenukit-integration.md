# Claude Code brief: reuse GlassMenuKit in another project

GlassMenuKit is the panel template from FujimmBar: a SwiftUI menu bar panel
in the style of the macOS Tahoe Weather panel (glass card, header with a
large value, gradient gauge, column strip, hoverable list, folding section,
command rows). It has no dependency on fujimm.

Paste this into Claude Code at the root of the *other* project, after
editing the two lines in angle brackets.

```text
I want a macOS menu bar panel for this project built with GlassMenuKit, the
SwiftUI kit in github.com/isitanth/fujimm under App/Sources/GlassMenuKit.

What the panel should show: <describe the content: the big value, what the
gauge measures, what the columns are, what the list rows are, the actions>.
Where it lives in this project: <new target / existing app / new package>.

How to proceed:
1. Read App/Sources/GlassMenuKit in that repository (every file is short) and
   App/Sources/GlassMenuDemo/WeatherReplica.swift, which uses every component.
2. Bring the kit in. Prefer copying the GlassMenuKit folder into this project
   as its own SwiftPM target (no dependency on the fujimm repo). Keep the
   files unchanged so they can be refreshed later; if you must change one,
   say which and why.
3. Map the content onto the components before writing views:
     HeaderSummary   title + small glyph, one big value, status icon/title/detail
     GaugeRow        a position on a scale (.marker) or progress (.fill)
     ColumnStrip     4 to 6 columns of label / icon (+ caption) / value
     ListRow         title, icon column, right-aligned value, hover, selection,
                     accessory slot (RowActionButton), .contextMenu from outside
     DisclosureSection  tinted header that folds the rows below it
     FooterRow       command rows with a bound, displayed keyboard shortcut
     PanelDivider, PanelSection   separators and free-form content
   Show me the mapping as a table and wait for my OK.
4. Keep content as data: a store or view model produces strings, PanelIcon
   values and StripItem arrays; views only arrange components. Put all
   wording and per-state glyphs in one Presentation file.
5. Host it in a MenuBarPanel(cornerRadius:appearance:onOpen:content:), kept
   alive for the app's lifetime, with setSymbol(_:accessibilityDescription:)
   for the menu bar glyph. Use GlassPanel(background: .glassCard) with
   cardInset 0: the card's glass is then the whole panel. Keep at least one
   scene besides Settings (an uninserted MenuBarExtra does), or SwiftUI
   opens Settings at launch. Not MenuBarExtra(...).menuBarExtraStyle(.window):
   that window draws a glass of its own with ~7 pt corners no public API
   changes, so a glass card inside it is two surfaces.
6. Add a --snapshot <dir> launch flag that renders each state with
   PanelSnapshot on a SnapshotBackdrop using background .flat(...) (glass
   does not render in ImageRenderer), and #Preview blocks for each state.
   Render, look at the PNGs, fix, repeat.
7. Theme tweaks go through GlassMenuTheme (.glassMenuTheme(_:)), not by
   editing component files.

Targets macOS 14+; glass appears on macOS 26+ and degrades to a material
before. Swift 6 language mode. No third-party dependencies.
```
