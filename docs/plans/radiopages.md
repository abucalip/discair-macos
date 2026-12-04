# macOS Radio Pages — Stations & Explore Redesign Plan

Plan for a slicker, cleaner Cupertino **Stations** and **Explore** tabs of the Radio section. Presentation only: no server, contract, or model-logic changes unless a slice says so. Split into small, independently reviewable PR slices.

## Mockups & fidelity rules

- **Mockup:** [`docs/design/macos-radio-redesign/mockups.html`](../design/macos-radio-redesign/mockups.html) (Night preview; Day uses the matching `CU.*` tokens).
- Match the mockup's layout, hierarchy, spacing, and radii. Map the colours to existing `CU.*` Day/Night tokens. Do not add hard-coded hex values.
- **Accent budget:** use the accent for one primary action per view (Add station), the LIVE state, and the playing item. Everything else uses neutral or secondary tones.
- Section labels: uppercase, 11 pt semibold, secondary colour, on an 8 pt spacing grid.
- No continuous or looping SwiftUI motion (see DEVELOPMENT_WORKFLOW, "macOS client motion and CPU rules"). The live indicator is static or driven by Core Animation.
- Keep every existing action reachable: play, stop, favourite, tags, details, add, audition, relay toggle, auto-tag, downloads, "All heard songs".

## Current problems (from screenshots)

| Page | Problem |
|---|---|
| Stations | 25+ tag chips wrap mid-word ("Groov e", "hipho p") and use mixed casing |
| Stations | The on-air card and the heard list are squeezed into a narrow right column, with three orange Download buttons competing for attention |
| Stations | Favourites and other stations sit in one undifferentiated list. Tag pills and stars don't line up across rows |
| Explore | 12 large genre tiles fill the first screen |
| Explore | Country pills use full official names ("United Kingdom Of Great Britain And Northern Ireland") |
| Explore | Trending cards each have their own Play and orange +Add buttons, so the screen is visually noisy |
| Explore | The details panel is dense: many hashtag pills and two heavy buttons |

## Target: Stations tab (`CupertinoStations.swift`)

1. **Header:** "Radio" title with the subtitle `N stations · M favourites`. On the right: `+ Add` (quiet chip) and the Stations / Explore / Heard segmented control (unchanged behaviour).
2. **Now Playing hero** (replaces the right-column `OnAirPanel` layout). It is full width and only shown when a station is playing:
   - 120 pt artwork; `● LIVE · m:ss`; station name (24 pt bold); `Track — Artist`.
   - Actions: Stop, Favourite (quiet buttons), and the listening status as secondary text.
   - Right side, behind a divider: **Recently heard**, the last 3 songs with time and a ↓ download glyph button (states: download, queued, done, failed), plus an `All heard songs ›` link.
   - Background: a subtle gradient from the artwork's dominant colour into the panel token. Static, no animation.
3. **Filter bar:** one non-wrapping row: `All`, `Favourites`, the top 5–6 tags by station count, then a `+N ▾` menu with the rest. Tags are shown in title case and never break mid-word. A `Recent ▾` sort menu (Recent / Name / Most played) and a grid/list toggle sit on the trailing side.
4. **Favourites grid:** adaptive 6-column grid of square artwork tiles (10 pt radius) with a star badge, name, and last played. The playing tile gets an accent outline and "Playing" caption. Play button on hover.
5. **All stations list:** non-favourites in fixed columns (logo 32 pt · name · tag · last played · star) with thin separators. The playing row is highlighted. The context menu keeps Details / Tags / Remove.
6. Empty states: no favourites → hide the grid; no stations → the existing empty copy plus a CTA to Explore.

## Target: Explore tab (`CupertinoRadioExplore.swift`)

1. **Header:** "Radio" title with the subtitle `66,944 working stations · Radio Browser`. `⚄ Surprise me` and the segmented control on the right.
2. **Unified search bar:** full width. Country, Quality, and Relay-ready filters show as inline tokens or menus inside the bar's trailing edge. The Genre and Trending dropdowns are replaced by the sections below and the sort option.
3. **Genres:** one horizontal scrolling row of 150×84 gradient cards (name + count) ending in `More ›`, which expands to the full grid.
4. **Countries:** flag + short name chips (map long Radio Browser names via a small display-name table), top 6 + `All countries ›`. Counts appear in a tooltip.
5. **Trending worldwide:** compact list rows (logo · name · flag + codec/bitrate · votes · ▶ on hover). Selecting a row opens the details drawer. Remove the per-row `+ Add` buttons.
6. **Details drawer (right, 340 pt):** large artwork, name, country · language · online dot, a 2×2 stats grid (Stream, Votes, Relay, Home), tags as one muted line with `+N`, relay and auto-tag toggles, then `▶ Audition` (secondary) and `＋ Add station` (accent). Keep the behaviour of the current panel.

## PR slices

| # | Slice | Files | Tests |
|---|---|---|---|
| R1 | Shared pieces: section label style, quiet chip, `RadioArtworkTile`, compact station row, accent-outline style | new `Themes/Cupertino/RadioComponents.swift` (+ ARCHITECTURE row) | snapshot/render test if available, else build + manual Day/Night check |
| R2 | Stations filter bar: top-N tags, overflow menu, title-casing, sort menu | `CupertinoStations.swift`, `StationsModel.swift` (top-tag + sort helpers) | `StationsModelTests` (top-N ordering, overflow, sort) |
| R3 | Now Playing hero replacing the right-column `OnAirPanel` layout, plus compact Recently heard with download glyph states | `CupertinoStations.swift` (`OnAirPanel`) | `D59RadioOnAirAddStationTests`, `StationsModelTests` |
| R4 | Favourites grid + All stations column list + grid/list toggle | `CupertinoStations.swift` (`StationRow`) | `StationsModelTests` (favourite partition) |
| R5 | Explore header + unified search bar with inline filters | `CupertinoRadioExplore.swift`, `RadioExploreModel.swift` | `RadioExploreModelTests`, `RadioExploreUITests` |
| R6 | Genre row + country chips with short names | `CupertinoRadioExplore.swift`, small display-name map in `RadioExploreModel.swift` | `RadioExploreModelTests` (name mapping) |
| R7 | Trending compact list + details drawer restyle; remove per-row Add | `CupertinoRadioExplore.swift` | `RadioExploreUITests`, `RadioExplorePlaybackTests` |

Each slice: branch from `main`, run only the affected suites (`scripts/select-tests.sh`), and attach Day/Night before/after renders following `docs/LOCAL_UI_TESTING.md` (the before renders come from a `main` debug build).

## Acceptance

- No tag text wraps. Each view uses the accent for at most one primary action, plus the live and playing state.
- All current actions are still reachable. Keyboard focus and VoiceOver labels are present on new controls.
- CPU stays idle while a station plays (no looping SwiftUI animation), measured as in DEVELOPMENT_WORKFLOW.
- Day and Night themes both match the mockup.

## Out of scope

The Heard tab, Gems, Mix, Radio settings, the bottom player bar, and server-side Radio Browser queries.
