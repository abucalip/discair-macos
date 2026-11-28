# macOS Home Page — Library Rediscovery Plan

Implementation plan for replacing **"Waiting longest"** on the macOS Cupertino Home page with five library-rediscovery modules, broken into small, independently reviewable PR slices.

## Target Home Page Order

1. Header, Notice, Marquee ("Today's pick"), Radio card, **New on the shelf** *(unchanged)*
2. ~~**Waiting longest** (`HomeWaitingSection`)~~ *(removed)*
3. **Rediscover your library** — 4 compact 2×2 collage prompt cards (`1–3 months ago`, `Faded favorites`, `Dusty shelf`, `Lucky dip`) with instant Play + a single adaptive 6-column album shelf below
4. **Artists you haven't visited** — 6-up circular artist portraits with last-played/added caption and Play owned mix / open artist
5. **Songs from the back catalog** — 2-column song list (6 tracks) tagged by reason (`Loved 4 wk ago`, `Added 2 mo ago`, `Random pull`), with Play, `+ Queue`, `Re-roll`, and `Play all`
6. **Crate digger** — 4 random album pulls from deeper in the library with metadata (`year · genre · last played`) and a 1-click `Re-roll` button
7. **Heavy rotation, gone quiet** — spotlight card for 1 faded favorite (`Play album`, `Queue`) + 3 compact runner-up rows
8. Summary line, Liner note *(unchanged)*

## Mockups & Fidelity Rules

- **Interactive mockup file:** [`docs/design/macos-home-rediscovery/mockups.html`](../design/macos-home-rediscovery/mockups.html) (Day & Night Cupertino previews).
- **Stick closely to the mockups** for all five chosen modules: match the layout structure, card/tile proportions, typography hierarchy, `CU.*` Day/Night tokens, corner radii, spacing, button shapes/styles, tinted pills, and hover Play affordances shown in the HTML mockup. Do not redesign or improvise alternate layouts when implementing these slices.
- **Chosen modules map to the mockup concepts as follows** *(Option A's standalone shelves are not used)*:
  1. **Rediscover your library** → **Option D** (`renderOptionD()`): 4-column (2-col when `stacked`) `CU.bgPanel` rounded-xl prompt cards (`48×48` 2×2 cover collage, bold title + secondary subtitle, `2 pt` `CU.accent` border when active, `28×28` trailing circular Play button in `CU.accent` when active / `CU.fill` when inactive), followed by the sub-header (`active.title` + `Shuffle these 6`) and a single 6-column `HomeShelfTile` shelf (square rounded-lg cover with hover bottom-right `32×32` accent Play button, title, artist, accent status line).
  2. **Artists you haven't visited** → **Option C, Module 1** (`renderOptionC()`): section header (`Artists you haven't visited`, subtitle `Tap to start an owned mix`, trailing `All artists`), 6-column (3-col when `stacked`) centered circular portraits (`Circle()`, cover shadow, hover dark scrim with centered `36×36` accent Play button), bold artist name, secondary status caption.
  3. **Songs from the back catalog** → **Option C, Module 2** (`renderOptionC()`): section header with subtitle + trailing `Re-roll` (`CU.fill` capsule) and `Play all 6` (`CU.accent` capsule) buttons; 2-column (1-col when `stacked`) `CU.bgPanel` rounded-xl rows (`40×40` rounded-lg cover with hover play overlay, title, `Artist · Album`, trailing `CU.accentTint` reason pill, and `28×28` circular `CU.fill` `+` queue button).
  4. **Crate digger** → **Option B, Right Bento** (`renderOptionB()`): `CU.bgPanel` rounded-2xl card (`20 pt` padding) with uppercase `CRATE DIGGER` eyebrow, bold `Random pulls from the shelves` title, trailing `Re-roll` (`CU.fill` capsule); 4 compact rows (`44×44` rounded-lg cover, title, artist, tertiary metadata line `year · genre · last played`, and trailing `32×32` circular accent Play button on hover).
  5. **Heavy rotation, gone quiet** → **Option B, Left Bento** (`renderOptionB()`): `CU.bgPanel` rounded-2xl card (`20 pt` padding) with uppercase accent eyebrow `HEAVY ROTATION, GONE QUIET` + trailing quiet-duration caption; spotlight hero (`96×96` rounded-xl cover, bold title, `Artist · Year · play info` subtitle, primary `CU.accent` `Play album` capsule + secondary `CU.fill` `Queue` capsule); hairline `CU.sep` divider above `"Also quiet lately"` + 3 compact rows (`32×32` rounded-md cover, title, `Artist · status`, `28×28` circular `CU.fill` Play button).

## Shared Rules & Constraints

- **Architecture:** Keep selection/formatting logic pure in `HomeRediscovery.swift` (or `HomeDashboard.swift` + `HomeScreen.swift`) with no SwiftUI or network calls; views in `Sources/DiscairUI/Themes/Cupertino/` only render computed state.
- **Honest states:** Missing is not zero. If a bucket has no matching items (or play dates are absent), show an honest one-line empty state or hide the empty prompt gracefully—never invent fake counts.
- **No invented server endpoints:** Slices 1–6 work directly from existing Navidrome data (`allNavidromeAlbums`, `allNavidromeArtists`, `songs`, and `getAlbumList2` / `getRandomSongs` if added to `DiscairNavidrome`). Slice 7 notes the optional Librarian endpoint if true time-windowed play counts ("28 plays in Oct, quiet 4 wk") are desired beyond Navidrome's `playCount` + `played` timestamp.
- **Cupertino UI rules:** Use `CU.*` palette tokens (Day & Night), respect `stacked` (`HomeScreen.stackBelow = 860`), provide VoiceOver labels on every tile/button, and **never** use continuous/looping SwiftUI animations.
- **Testing:** Never run the full SwiftPM suite. Run only focused tests (`swift test --filter <Suite>`) for each slice.

---

## Implementation Slices

### Slice 1 — Remove "Waiting longest" & scaffold `HomeRediscovery` model
**Goal:** Cleanly remove `HomeWaitingSection` from Home and introduce the pure `HomeRediscovery` model shell.

- **Files to edit / add:**
  - `Sources/DiscairUI/Themes/Cupertino/CupertinoHome.swift`: remove `HomeWaitingSection(state: state, stacked: stacked)` from `page`.
  - `Sources/DiscairUI/Themes/Cupertino/CupertinoHomeMarquee.swift`: remove `HomeWaitingSection` (keep `HomeShelfHeader`, `HomeShelfTile`, `HomeSummaryLine`).
  - `Sources/DiscairUI/Model/HomeRediscovery.swift` *(new)*: pure value types and deterministic helper functions (taking `now: Date` and a seeded/injectable RNG so tests are deterministic).
  - `Tests/DiscairUITests/HomeRediscoveryTests.swift` *(new)*: initial unit tests for date-window helpers (`1–3 months ago`, `6+ months quiet`).
- **Verification:**
  - `swift test --filter HomeScreenTests`
  - `swift test --filter HomeRediscoveryTests`

---

### Slice 2 — "Rediscover your library" (Prompt Cards + Adaptive Shelf)
**Goal:** Add the 4 collage prompt cards and the single 6-column adaptive shelf directly below "New on the shelf".

- **Data rules (`HomeRediscovery.swift`):**
  - **1–3 months ago:** owned albums with `created` between 30 and 105 days before `now`, sorted by lowest `playCount` then oldest `played` (up to 6).
  - **Faded favorites:** owned albums with `playCount >= 5` and `played` between 21 and 120 days ago, sorted by `playCount` descending (up to 6).
  - **Dusty shelf:** owned albums untouched for 180+ days (either `played` > 180 days ago, or never played and `created` > 180 days ago), up to 6.
  - **Lucky dip:** 6 random owned albums excluding albums already shown in "New on the shelf" (re-rollable via a seed integer).
  - Each prompt card exposes: `id`, `title`, `subtitle` (real count, e.g. `"18 albums"`), up to 4 cover items for the 2×2 collage, and the 6 shelf items.
- **UI (`Sources/DiscairUI/Themes/Cupertino/CupertinoHomeRediscovery.swift`, new):**
  - `HomeRediscoverSection`: header (`Rediscover your library`), 4-column grid of prompt cards (2-column when `stacked`), each with a 2×2 cover collage, title/subtitle, active accent border, and a trailing circular Play button (shuffles/plays those albums).
  - Below the cards: a single 6-column shelf (3-column when `stacked`) reusing `HomeShelfTile`, plus a `Shuffle these 6` button.
- **Verification:**
  - `swift test --filter HomeRediscoveryTests` (bucket boundaries, empty-bucket handling, exclusion of recently added).

---

### Slice 3 — "Artists you haven't visited"
**Goal:** Add the 6-up circular artist portrait strip below "Rediscover your library".

- **Data rules (`HomeRediscovery.swift`):**
  - Aggregate owned albums by artist (`artistID` / `artistName`) to compute: owned album count, most recent `played` date across their albums, and most recent `created` date.
  - Select artists whose most recent play is at least 30 days ago (or unplayed and added 30+ days ago), preferring artists with 2+ owned albums; take 6.
  - Format status caption honestly: `"Quiet 6 wk · 8 albums"` or `"Added 3 mo ago · 3 albums"`.
- **UI (`CupertinoHomeRediscovery.swift`):**
  - `HomeUnvisitedArtistsSection`: header (`Artists you haven't visited`, trailing `All artists` -> `state.screen = .artists`), 6-column grid (3-column when `stacked`).
  - Circular cover artwork (using the artist's representative owned album cover via `CoverView`, clipped to `Circle()`), artist name, and status caption.
  - Primary tap opens the Artist page; hover/corner Play button starts playback of that artist's owned tracks (via existing artist-play action).
- **Verification:**
  - `swift test --filter HomeRediscoveryTests` (artist aggregation, recency cutoff, status text).

---

### Slice 4 — "Songs from the back catalog"
**Goal:** Add the 2-column song list (6 tracks) with reason tags, Play, `+ Queue`, `Re-roll`, and `Play all`.

- **Data source:**
  - Check `NavidromeClient`: if `getRandomSongs(size:)` is not yet exposed, add `randomSongs(count: Int) async throws -> [NavidromeSong]` to `Sources/DiscairNavidrome/NavidromeClient.swift` (standard Subsonic `getRandomSongs.view` endpoint) with a fixture test in `Tests/DiscairNavidromeTests/`.
  - Combine loaded library songs (`state.library.songs`) and/or `randomSongs` into 6 tracks tagged by why they surfaced:
    - `Loved N wk ago` (`playCount >= 3`, `played` 21–120 days ago)
    - `Added N mo ago` (`created` 30–105 days ago, low plays)
    - `Random pull` (fallback / variety)
- **UI (`CupertinoHomeRediscovery.swift`):**
  - `HomeBackCatalogSongsSection`: header (`Songs from the back catalog`) with `Re-roll` and `Play all 6` capsule buttons.
  - 2-column grid (1-column when `stacked`) of compact `CU.bgPanel` rows: 40×40 cover, song title, `Artist · Album`, tinted reason pill, and `+` button (`Add to queue`). Clicking the row plays the track.
- **Verification:**
  - `swift test --filter NavidromeClientTests` (if `randomSongs` added)
  - `swift test --filter HomeRediscoveryTests` (tagging rules, re-roll changes selection).

---

### Slice 5 — "Crate digger"
**Goal:** Add the random-pull card below "Songs from the back catalog" with a 1-click `Re-roll` button.

- **Data rules (`HomeRediscovery.swift`):**
  - Pick 4 random owned albums excluding "New on the shelf" and currently visible "Rediscover your library" albums, driven by a `crateSeed: Int` incremented by `Re-roll`.
  - Metadata line: `year · genre · last played N mo ago` (omitting missing fields cleanly).
- **UI (`CupertinoHomeRediscovery.swift`):**
  - `HomeCrateDiggerSection`: `CU.bgPanel` rounded card with `CRATE DIGGER` eyebrow, `Random pulls from the shelves` title, and `Re-roll` button.
  - 4 horizontal rows (cover, title, artist, metadata line, and Play button); row click opens the album, Play button plays immediately.
- **Verification:**
  - `swift test --filter HomeRediscoveryTests` (deduplication against other shelves, seed determinism).

---

### Slice 6 — "Heavy rotation, gone quiet"
**Goal:** Add the faded-favorite spotlight card + 3 compact runners-up at the bottom of the rediscovery stack.

- **Data rules (`HomeRediscovery.swift`):**
  - Pick the top 4 faded-favorite albums (owned, `playCount >= 5`, `played` 21–120 days ago, sorted by `playCount` descending).
  - Item 0 is the spotlight (`Play album` primary accent button, `Queue` secondary button, subtitle showing year + play count + quiet duration).
  - Items 1–3 render as compact rows under `"Also quiet lately"` with quick Play buttons.
  - **Empty state:** If no albums meet the threshold (e.g. a brand-new Navidrome library with no play history), hide the module or show a single-line note rather than empty slots.
- **UI (`CupertinoHomeRediscovery.swift`):**
  - `HomeFadedFavoritesSection`: `CU.bgPanel` rounded card matching the Crate Digger visual language.
  - Wire all 5 new sections in `CupertinoHome.swift` in the exact target order.
- **Verification:**
  - `swift test --filter HomeRediscoveryTests`
  - Visual check in Day and Night modes, both wide (`>= 860 pt`) and narrow/stacked (`< 860 pt`, e.g. with Up Next inspector open).

---

### Slice 7 (Optional / Server Follow-up) — True Time-Windowed "Heavy Rotation"
**Goal:** Upgrade "Heavy rotation, gone quiet" from Navidrome's lifetime `playCount` + `played` heuristic to true windowed play counts (e.g., *"28 plays in October, 0 in the last 3 weeks"*).

- **Why separate:** Navidrome's Subsonic album DTO only exposes total `playCount` and last `played` timestamp, not per-month histograms.
- **Server (`navi-librarian`):** Add a lightweight endpoint (e.g., `GET /api/insights/faded-favorites` or extend existing taste/history payload) backed by ListenBrainz/Navidrome scrobble history, documented in `docs/contracts/SERVER_V2_CONTRACT.md` with a recorded fixture.
- **macOS (`discair-macos`):** Decode the optional server list in `DiscairLibrarian` and prefer it in `HomeRediscovery` when Librarian is reachable, falling back seamlessly to the Slice 6 Navidrome heuristic when offline.
