# Architecture

Paths are relative to the repository root.

## App and Core

| Area | Start here |
| --- | --- |
| App entry point and Sparkle updater | `Sources/DiscairApp/DiscairApp.swift`, `Sources/DiscairApp/Updater.swift` |
| Core networking, profiles, secrets, and errors | `Sources/DiscairCore/` |
| Navidrome / Subsonic client and models | `Sources/DiscairNavidrome/` |
| Librarian API client, discovery, paths, radio, and Playlist Inbox | `Sources/DiscairLibrarian/` |
| Librarian library browsing, search, detail, and playlists | `Sources/DiscairLibrarian/LibraryClient.swift`, `Sources/DiscairLibrarian/LibraryModels.swift`; focused tests: `LibraryMigrationClientTests` |
| Audio playback, queue, cache, EQ, and scrobbling | `Sources/DiscairAudio/` |
| Desktop widget | `Sources/DiscairWidget/` |

## UI

| Area | Start here |
| --- | --- |
| Root shell and render modes | `Sources/DiscairUI/RootView.swift`, `Sources/DiscairUI/RenderMode.swift` |
| Window chrome, navigation, and player bar | `Sources/DiscairUI/Chrome/` |
| Shared Cupertino radio components | `Sources/DiscairUI/Themes/Cupertino/RadioComponents.swift`; focused tests: `RadioComponentsRenderTests` |
| Radio Explore directory and station adds | `Sources/DiscairUI/Model/RadioExploreModel.swift`, `Sources/DiscairLibrarian/RadioExplore.swift`; focused tests: `RadioExploreModelTests`, `RadioExploreClientTests` |
| Radio Gems and playlist actions | `Sources/DiscairUI/Model/PlaylistsModel.swift`, `Sources/DiscairUI/Themes/Cupertino/CupertinoRadioGems.swift`; focused tests: `PlaylistsModelTests` |
| Artist Radio and Discovery Mix | `Sources/DiscairLibrarian/RadioMix.swift`, `Sources/DiscairUI/Model/RadioMixModel.swift`, `Sources/DiscairUI/Themes/Cupertino/CupertinoRadioMix.swift`; focused tests: `RadioMixTests` |
| Fresh Releases | `Sources/DiscairLibrarian/FreshReleases.swift`, `Sources/DiscairUI/Model/DiscoveryModel.swift`, `Sources/DiscairUI/Themes/Cupertino/CupertinoDiscover.swift`; focused tests: `DiscoveryClientTests`, `FreshReleasesTests` |
| Cover Color | `Sources/DiscairLibrarian/CoverColor.swift`, `Sources/DiscairUI/Model/DiscoveryModel.swift`, `Sources/DiscairUI/Themes/Cupertino/CupertinoCoverColor.swift`; focused tests: `DiscoveryClientTests`, `CoverColorTests` |
| Multilingual artist, work & edition identity | `Sources/DiscairLibrarian/ArtistEditionIdentity.swift`, `Sources/DiscairLibrarian/WorkPage.swift`, `Sources/DiscairUI/Chrome/ArtistIdentityViews.swift`, `Sources/DiscairUI/Chrome/AlbumEditionViews.swift`, `Sources/DiscairUI/Chrome/WorkDetailSheet.swift`; focused tests: `ArtistEditionIdentityTests`, `WorkPageTests`, `ArtistEditionIdentityUITests` |
| Worker diagnostics (Settings › Worker) | `Sources/DiscairLibrarian/RuntimeDiagnostics.swift`, `Sources/DiscairUI/Model/WorkerDiagnosticsModel.swift`, `Sources/DiscairUI/Themes/Cupertino/CupertinoWorkerDiagnostics.swift`; focused tests: `RuntimeDiagnosticsTests`, `WorkerDiagnosticsModelTests` |
| Library tab cursor browsing | `Sources/DiscairUI/Model/LibraryBrowse.swift`, `Sources/DiscairUI/Themes/Cupertino/CupertinoLibraryHub.swift`; focused tests: `LibraryBrowseTests` |
| Cupertino Artists tab | `Sources/DiscairUI/Themes/Cupertino/CupertinoArtistsTab.swift`, `Sources/DiscairUI/Model/ArtistListRules.swift`; focused tests: `CupertinoArtistsTabTests`, `ArtistListRulesTests` |
| View models and state | `Sources/DiscairUI/Model/` |
| Themes and Cupertino presentation | `Sources/DiscairUI/Themes/` |

## Tooling and Contracts

| Area | Start here |
| --- | --- |
| Tests and vendored server fixtures | `Tests/`, `Tests/Fixtures/` |
| Test selection and performance probes | `scripts/select-tests.sh`, `scripts/perf/macos_cheap.sh` |
| Packaging, signing, and release scripts | `Packaging/`, `scripts/bundle.sh`, `scripts/appcast.sh`, `scripts/make-signing-identity.sh` |
| Audio spike and checks executables | `Sources/AudioSpike/`, `Sources/DiscairChecks/` |
| Client contract and design notes | `docs/contracts/MACOS_CLIENT_CONTRACT.md`, `DESIGN.md` (shared server contracts live in [`abucalip/navi-librarian`](https://github.com/abucalip/navi-librarian/tree/main/docs/contracts)) |
