#!/usr/bin/env bash
# Reads changed file paths (repo-relative, one per line) on stdin and prints what the macOS CI job should run:
#   tests=all | none | <regex of test targets for `swift test --filter`>
#   bundle=true | false      (whether to build and verify the app bundle)
# Anything it does not recognise selects the full suite, so a missing rule can only cost time, never skip a test.
# The dependency map mirrors Package.swift; update both together.
set -euo pipefail

all=false; bundle=false; config_changed=false; radio_shared_changed=false
picked=" "     # bash 3.2 (macOS) has no associative arrays
add() { for t in "$@"; do case "$picked" in *" $t "*) ;; *) picked="$picked$t " ;; esac; done; }

while IFS= read -r f; do
  [ -z "$f" ] && continue
  case "$f" in
    Sources/DiscairCore/*)       add Core Navidrome Librarian Audio UI ;;
    Sources/DiscairUI/Model/PlaylistsModel.swift|Sources/DiscairUI/Model/SmartPlaylist.swift|Tests/DiscairUITests/PlaylistsModelTests.swift|Tests/DiscairUITests/SmartPlaylistSyncTests.swift)
      add Playlists UI LibraryMigration ;;
    Sources/DiscairNavidrome/*)  add Navidrome Audio UI ;;
    Tests/DiscairLibrarianTests/LibraryMigrationClientTests.swift|Tests/DiscairLibrarianTests/Fixtures/m1_*.json)
      add LibraryMigration ;;
    Sources/DiscairLibrarian/Related.swift) add Librarian UI DetailPages ;;
    Sources/DiscairUI/Model/LibraryModel.swift|Sources/DiscairUI/Model/Fixtures.swift|Tests/DiscairUITests/LibraryDetailAndSearchTests.swift)
      add UI DetailPages ;;
    Sources/DiscairUI/Model/RelatedModel.swift|Tests/DiscairUITests/NonOwnedAlbumPageTests.swift) add DetailPages ;;
    Sources/DiscairUI/Themes/Cupertino/CupertinoArtist.swift|Sources/DiscairUI/Themes/Cupertino/CupertinoAlbum.swift|Sources/DiscairUI/Chrome/ArtistCollage.swift|Sources/DiscairUI/Chrome/ArtistPageParts.swift|Sources/DiscairUI/Chrome/RelatedGrids.swift|Sources/DiscairUI/Chrome/FlipCover.swift|Sources/DiscairUI/Chrome/CoverView.swift|Sources/DiscairUI/Model/AlbumCredits.swift|Tests/DiscairUITests/HeroAlignmentTests.swift)
      add DetailPages ;;
    Sources/DiscairUI/Themes/Cupertino/CupertinoLibraryHub.swift|Tests/DiscairUITests/LibraryHubTests.swift)
      add LibraryHub ArtistsTab ;;
    Sources/DiscairUI/Themes/Cupertino/CupertinoArtists*.swift|Tests/DiscairUITests/CupertinoArtistsTabTests.swift|docs/contracts/MACOS_CLIENT_CONTRACT.md)
      add ArtistsTab ;;
    Sources/DiscairLibrarian/ArtistInsights.swift|Sources/DiscairUI/Model/ArtistListRules.swift|Tests/DiscairLibrarianTests/LibrarianClientArtistInsightsTests.swift|Tests/DiscairUITests/ArtistListRulesTests.swift|Tests/Fixtures/contract-fixtures/artist_insights_recent.json)
      add ArtistsTab ;;
    Sources/DiscairLibrarian/Taste.swift|Sources/DiscairLibrarian/LibraryModels.swift)
      add Librarian UI ArtistsTab ;;
    Sources/DiscairLibrarian/GenrePage.swift|Tests/DiscairLibrarianTests/LibrarianClientGenreTests.swift|Tests/DiscairLibrarianTests/Fixtures/genre_page.json|Sources/DiscairUI/Model/GenreModel.swift|Sources/DiscairUI/Model/GenreListRules.swift|Tests/DiscairUITests/GenreModelTests.swift|Tests/DiscairUITests/GenreListRulesTests.swift)
      add Genre ;;
    Sources/DiscairLibrarian/Artwork.swift|Sources/DiscairUI/Model/ArtworkStore.swift|Sources/DiscairUI/Model/StationLogoStore.swift|Tests/DiscairUITests/StationLogoStoreTests.swift|Tests/DiscairUITests/LibraryModelTests.swift)
      add Artwork ;;
    Sources/DiscairLibrarian/*)  add Librarian UI ;;
    Sources/DiscairAudio/MediaCache.swift|Tests/DiscairAudioTests/MediaCacheTests.swift) add MediaCache ;;
    Sources/DiscairAudio/PlayQueue.swift|Sources/DiscairUI/Chrome/MiniPlayer.swift|Sources/DiscairUI/Themes/Cupertino/CupertinoQueue.swift)
      add Player QueueWorkspace Audio UI ;;
    Sources/DiscairAudio/*)      add Audio UI ;;
    Sources/DiscairUI/Themes/Cupertino/CupertinoGenresTab.swift|Sources/DiscairUI/Themes/Cupertino/CupertinoGenreTiles.swift|Tests/DiscairUITests/CupertinoGenresTabTests.swift)
      add GenresTab ;;
    Sources/DiscairUI/Themes/Cupertino/CupertinoGenre.swift|Tests/DiscairUITests/CupertinoGenrePageTests.swift)
      add GenrePage ;;
    Sources/DiscairUI/Themes/Cupertino/RadioComponents.swift|Tests/DiscairUITests/RadioComponentsRenderTests.swift)
      add RadioComponentsRenderTests ;;
    Sources/DiscairUI/Model/QueueWorkspace.swift|Tests/DiscairUITests/QueueWorkspaceTests.swift)
      add QueueWorkspace ;;
    Sources/DiscairUI/Model/PlayerModel.swift|Tests/DiscairUITests/PlayerModelTests.swift)
      add Player ;;
    Sources/DiscairUI/Model/PlayerModel+Live.swift|Tests/DiscairUITests/LiveSessionTests.swift|Tests/DiscairUITests/LiveSongTests.swift|Tests/DiscairUITests/ReconnectModelTests.swift)
      add RadioPlayback ;;
    Sources/DiscairUI/Model/Stations.swift|Sources/DiscairUI/Model/StationsModel.swift|Sources/DiscairUI/Themes/Cupertino/CupertinoStations.swift|Tests/DiscairUITests/D59RadioOnAirAddStationTests.swift|Tests/DiscairUITests/StationsModelTests.swift|Tests/DiscairUITests/D4SidebarHeaderTests.swift)
      add RadioStations ;;
    Sources/DiscairUI/Model/RadioExploreModel.swift|Sources/DiscairUI/Themes/Cupertino/CupertinoRadioExplore.swift|Tests/DiscairUITests/RadioExplore*Tests.swift)
      add RadioExplore ;;
    Sources/DiscairLibrarian/ArtistEditionIdentity.swift|Sources/DiscairLibrarian/WorkPage.swift|Sources/DiscairUI/Chrome/ArtistIdentityViews.swift|Sources/DiscairUI/Chrome/AlbumEditionViews.swift|Sources/DiscairUI/Chrome/WorkDetailSheet.swift|Tests/DiscairLibrarianTests/ArtistEditionIdentityTests.swift|Tests/DiscairLibrarianTests/WorkPageTests.swift|Tests/DiscairUITests/ArtistEditionIdentityUITests.swift)
      add ArtistEditionIdentity ;;
    Sources/DiscairLibrarian/RuntimeDiagnostics.swift|Sources/DiscairUI/Model/WorkerDiagnosticsModel.swift|Sources/DiscairUI/Themes/Cupertino/CupertinoWorkerDiagnostics.swift|Tests/DiscairLibrarianTests/RuntimeDiagnosticsTests.swift|Tests/DiscairUITests/WorkerDiagnosticsModelTests.swift)
      add WorkerDiagnostics ;;
    Sources/DiscairUI/Themes/Cupertino/CupertinoLibraryBrowse.swift)
      add GenresTab ;;
    Sources/DiscairUI/Model/LibraryBrowse.swift|Tests/DiscairUITests/LibraryBrowseTests.swift|Tests/DiscairUITests/LibraryDetailAndSearchTests.swift)
      add LibraryBrowse UI ArtistsTab ;;
    Sources/DiscairUI/Chrome/CommandPaletteView.swift|Sources/DiscairUI/Model/CommandPalette.swift|Tests/DiscairUITests/CommandPaletteTests.swift)
      add CommandPaletteTests ;;
    Sources/DiscairUI/Model/AppState.swift|Tests/DiscairUITests/CupertinoPagesRenderTests.swift)
      radio_shared_changed=true ;;
    Sources/DiscairUI/*)         add UI ;;
    Sources/DiscairApp/*|Sources/DiscairWidget/*)        bundle=true ;;                 # no tests; the build step compiles it
    Sources/DiscairChecks/*|Sources/AudioSpike/*) ;;     # tools; the build step compiles them
    Tests/DiscairCoreTests/*)       add Core ;;
    Tests/DiscairNavidromeTests/*)  add Navidrome ;;
    Tests/DiscairLibrarianTests/*)  add Librarian ;;
    Tests/DiscairAudioTests/*)      add Audio ;;
    Tests/DiscairUITests/*)         add UI ;;
    scripts/select-tests.sh|.github/workflows/ci.yml|.GitHub/workflows/ci.yml) config_changed=true ;;
    docs/contracts/MACOS_CLIENT_CONTRACT.md) add Genre GenrePage GenresTab ;;
    DESIGN.md|README.md|AGENTS.md|CLAUDE.md|docs/*) ;;                               # documentation
    Packaging/*|scripts/bundle.sh|scripts/appcast.sh|scripts/make-signing-identity.sh) bundle=true ;;
    *) all=true ;;   # Package.swift, Package.resolved, contract fixtures, anything new
  esac
done

if $radio_shared_changed; then
  case "$picked" in
    *" RadioStations "*) ;;
    *) add UI ;;
  esac
fi

# Keep the full-suite fallback for CI configuration edits outside recognized changes.
if $config_changed; then
  case "$picked" in
    *" DetailPages "*|*" MediaCache "*|*" Artwork "*|*" Player "*|*" RadioPlayback "*|*" CommandPaletteTests "*|*" ArtistsTab "*|*" LibraryHub "*|*" Playlists "*|*" Genre "*|*" GenrePage "*|*" GenresTab "*) ;;
    " RadioComponentsRenderTests "|" RadioStations "|" RadioExplore "|" RadioExplore RadioStations "|" RadioStations RadioExplore "|" Librarian UI LibraryMigration "|" LibraryMigration Librarian UI "|" LibraryMigration "|" UI LibraryBrowse "|" LibraryBrowse UI ") ;;
    *) all=true ;;
  esac
fi

if $all; then echo "tests=all"; echo "bundle=true"; exit 0; fi
if [ "$picked" = " " ]; then echo "tests=none"; else
  regex=""
  case "$picked" in *" QueueWorkspace "*) regex="$regex${regex:+|}RadioPlannerTests|RadioModelTests|SavedQueueStoreTests|SonicRadioModelTests" ;; esac
  case "$picked" in *" MediaCache "*) regex="$regex${regex:+|}MediaCacheTests|CachingFetcherTests|CacheModelTests|StationLogoStoreTests|ArtistPhotoRefreshTests|FlipCoverHitTests|ArtistAlbumHitTests" ;; esac
  for t in Core Navidrome Librarian Audio UI; do
    case "$picked" in *" $t "*) regex="$regex${regex:+|}Discair${t}Tests" ;; esac
  done
  case "$picked" in
    *" CommandPaletteTests "*) regex="$regex${regex:+|}CommandPaletteTests" ;;
  esac
  case "$picked" in
    *" RadioComponentsRenderTests "*|*" RadioExplore "*) regex="$regex${regex:+|}RadioComponentsRenderTests" ;;
  esac
  case "$picked" in
    *" RadioPlayback "*) regex="$regex${regex:+|}LiveSessionTests|LiveSongTests|ReconnectModelTests|RadioExplorePlaybackTests|RadioLiveUITests" ;;
  esac
  case "$picked" in
    *" RadioStations "*) regex="$regex${regex:+|}StationsModelTests|StationRulesTests|D59RadioOnAirAddStationTests|D4SidebarHeaderTests/compactSidebarShrinksTheRadioArtworkAndMovesThePlayerIntoTheFreedSpace|CupertinoPagesRenderTests/(rendersStationFilters|rendersStationsGridAndList|rendersStationPlaying|rendersHeard)|LiveSessionTests|LiveSongTests" ;;
  esac
  case "$picked" in
    *" RadioExplore "*) regex="$regex${regex:+|}RadioExploreModelTests|RadioExploreUITests|RadioExplorePlaybackTests|RadioExploreClientTests" ;;
  esac
  case "$picked" in
    *" ArtistEditionIdentity "*) regex="$regex${regex:+|}ArtistEditionIdentityTests|WorkPageTests|ArtistEditionIdentityUITests" ;;
  esac
  case "$picked" in
    *" WorkerDiagnostics "*) regex="$regex${regex:+|}RuntimeDiagnosticsTests|WorkerDiagnosticsModelTests" ;;
  esac
  case "$picked" in
    *" Librarian "*) ;;
    *" LibraryMigration "*) regex="$regex${regex:+|}LibraryMigrationClientTests" ;;
  esac
  case "$picked" in
    *" Playlists "*) regex="$regex${regex:+|}PlayQueueTests|StreamURLTests|ScrobbleClientTests|ScrobbleTrackerTests" ;;
  esac
  case "$picked" in
    *" Player "*) regex="$regex${regex:+|}PlayQueueTests|MiniPlayerTests|LiveSongTests|PlayerModelTests|GrowingFailureTests|WaveformPlaybackTests|PlaylistInboxPlaybackTests|LiveSessionTests|ReconnectModelTests" ;;
  esac
  case "$picked" in
    *" DetailPages "*) regex="$regex${regex:+|}HeroAlignmentTests|NonOwnedAlbumPageTests|UnownedArtistAndRetryTests|LibraryDetailAndSearchTests|CollageLayoutTests|ArtworkStoreTests|ArtworkBackdropTests|ArtistAlbumHitTests|LibraryModelTests|AlbumCreditsDossierTests|ArtistBioWrappingTests|FlipCoverHitTests" ;;
  esac
  case "$picked" in
    *" Artwork "*) regex="$regex${regex:+|}StationLogoStoreTests|D58RadioStationLogoTests|RadioLiveUITests|ArtworkStoreTests|LibraryModelTests|CupertinoGenresTabTests|LibraryMigrationClientTests|CacheModelTests|ArtworkBackdropTests|NowPlayingArtworkUITests|PlayerBarRefinementTests" ;;
  esac
  case "$picked" in
    *" GenresTab "*) regex="$regex${regex:+|}CupertinoGenresTabTests|LibraryBrowseTests" ;;
  esac
  case "$picked" in
    *" GenrePage "*) regex="$regex${regex:+|}CupertinoGenrePageTests" ;;
  esac
  case "$picked" in
    *" Genre "*) regex="$regex${regex:+|}LibrarianClientGenreTests|GenreModelTests|GenreListRulesTests" ;;
  esac
  case "$picked" in
    *" LibraryHub "*) regex="$regex${regex:+|}LibraryHubTests" ;;
  esac
  case "$picked" in
    *" ArtistsTab "*) regex="$regex${regex:+|}LibrarianClientArtistInsightsTests|ArtistListRulesTests|CupertinoArtistsTabTests" ;;
  esac
  echo "tests=$regex"
fi
echo "bundle=$bundle"
