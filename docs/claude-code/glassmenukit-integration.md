# Claude Code brief: reuse GlassMenuKit in another project

GlassMenuKit is the panel template from FujimmBar: a SwiftUI menu bar panel in
Liquid Glass, for macOS 27 and later. Two anatomies: one surface in the style of
the macOS Weather panel (header with a large value, gradient gauge, column
strip, hoverable list, folding section, command rows), or several surfaces with
items that travel between them. It has no dependency on fujimm.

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
     ZoneBoard       instead of GlassPanel when the content is items that
                     change group (mounted / not mounted, running / stopped):
                     one glass surface per zone, and an item whose zone
                     changes glides to the other. Drive it from the real
                     state, never from the button press.
     PanelButtonStyle   .standard, .prominent (one per item at most), .icon,
                     on any Button. Fills, not glass.
     PanelProgressBar, PanelSpinner   how far, and "asked, not done yet"
   Show me the mapping as a table and wait for my OK.
4. Keep content as data: a store or view model produces strings, PanelIcon
   values and StripItem arrays; views only arrange components. Put all
   wording and per-state glyphs in one Presentation file.
5. Host it in a MenuBarPanel(title:onOpen:content:), kept alive for the app's
   lifetime. The window has no look of its own: the content draws its
   surfaces (GlassPanel or ZoneBoard, background .glassCard) at the size it
   wants, and the window follows. Add no glass anywhere else: GlassSurface is
   the only file that calls glassEffect, behind the content and never around
   it. Nothing but glass goes in a GlassEffectContainer: it draws its glass
   over whatever else it holds (glassLayer keeps the two apart). Force no
   appearance, and give explicit colours to bars and symbols only. Keep at
   least one scene besides Settings (an uninserted MenuBarExtra does), or
   SwiftUI opens Settings at launch. Not
   MenuBarExtra(...).menuBarExtraStyle(.window): that window draws a glass
   of its own with ~7 pt corners no public API changes, so glass inside it
   is glass on glass.
   The menu bar opens and closes the panel through the item's expanded
   interface session (NSStatusItem.expandedInterfaceDelegate, macOS 27);
   MenuBarPanel is its delegate, so set no other. open() shows the panel
   without a press, from a notification for instance, and then the item is
   not lit: only the menu bar can begin a session.
   The menu bar glyph is one of two things:
     setSymbol(_:accessibilityDescription:)   an SF Symbol, drawn as a
                    template; the symbol carries its own description
     setImage(_:accessibilityDescription:)    an image of 18 x 18 pt or less;
                    pass a template (black on transparent, isTemplate) so the
                    system inks it for light and dark bars and the
                    highlighted item. The description goes on the button as
                    its accessibility label and tooltip, and only when it
                    changes, so it can be passed with every frame.
   The panel also tells the app:
     isOpen                   the panel is open now (from open() to close());
                              views read it as the isPanelOpen environment
                              value. Changes while it is closed are not
                              animated when it opens
     isItemVisible            false while the displays sleep, the session is
                              switched out, or the item's window is occluded;
                              true until the window server says otherwise
     onItemVisibilityChange   called on the main actor when that changes
   An animated glyph goes through StatusItemPlayer(framesPerSecond:display:),
   with display calling setImage: show(_:) a still, play(_:restingOn:
   completion:) a one-shot, loop(_:), crossfade(to:duration:completion:),
   finish() to jump to the end. It owns no status item, runs one Timer only
   while something moves (common run loop modes, so it keeps going while a
   menu tracks), picks frames from elapsed time, and a new command cuts the
   running one and drops its completion. While isItemVisible is false, show
   stills only: call finish() or show(_:), and start no loop. Render the
   frames at build time as bitmaps (a 1x and a 2x representation per
   NSImage); never parse SVG at run time. Follow Reduce Motion
   (NSWorkspace.accessibilityDisplayShouldReduceMotion) yourself: the player
   plays what it is given.
6. Add a --snapshot <dir> launch flag that renders each state with
   PanelSnapshot on a SnapshotBackdrop using background .flat(...) (glass
   does not render in ImageRenderer), and #Preview blocks for each state.
   Render, look at the PNGs, fix, repeat. Then open the real panel
   (GLASSMENU_OPEN_PANEL=1) and look at it: the PNGs say nothing of what the
   real glass covers.
7. Theme tweaks go through GlassMenuTheme (.glassMenuTheme(_:)), its motion
   included (theme.motion), not by editing component files.

Targets macOS 27 and later (Xcode 27). Swift 6 language mode. No third-party
dependencies.
```
