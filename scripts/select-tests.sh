#!/usr/bin/env bash
# Reads changed file paths (repo-relative, one per line) on stdin and prints what the macOS CI job should run:
#   tests=all | none | <regex of test targets for `swift test --filter`>
#   bundle=true | false      (whether to build and verify the app bundle)
# Anything it does not recognise selects the full suite, so a missing rule can only cost time, never skip a test.
# The dependency map mirrors Package.swift; update both together.
set -euo pipefail

all=false; bundle=false; config_changed=false
picked=" "     # bash 3.2 (macOS) has no associative arrays
add() { for t in "$@"; do case "$picked" in *" $t "*) ;; *) picked="$picked$t " ;; esac; done; }

while IFS= read -r f; do
  [ -z "$f" ] && continue
  case "$f" in
    Sources/DiscairCore/*)       add Core Navidrome Librarian Audio UI ;;
    Sources/DiscairNavidrome/*)  add Navidrome Audio UI ;;
    Sources/DiscairLibrarian/*)  add Librarian UI ;;
    Sources/DiscairAudio/*)      add Audio UI ;;
    Sources/DiscairUI/Themes/Cupertino/RadioComponents.swift|Tests/DiscairUITests/RadioComponentsRenderTests.swift)
      add RadioComponentsRenderTests ;;
    Sources/DiscairUI/*)         add UI ;;
    Sources/DiscairApp/*|Sources/DiscairWidget/*)        bundle=true ;;                 # no tests; the build step compiles it
    Sources/DiscairChecks/*|Sources/AudioSpike/*) ;;     # tools; the build step compiles them
    Tests/DiscairCoreTests/*)       add Core ;;
    Tests/DiscairNavidromeTests/*)  add Navidrome ;;
    Tests/DiscairLibrarianTests/*)  add Librarian ;;
    Tests/DiscairAudioTests/*)      add Audio ;;
    Tests/DiscairUITests/*)         add UI ;;
    scripts/select-tests.sh|.github/workflows/ci.yml|.GitHub/workflows/ci.yml) config_changed=true ;;
    DESIGN.md|README.md|AGENTS.md|CLAUDE.md|docs/*) ;;                               # documentation
    Packaging/*|scripts/bundle.sh|scripts/appcast.sh|scripts/make-signing-identity.sh) bundle=true ;;
    *) all=true ;;   # Package.swift, Package.resolved, contract fixtures, anything new
  esac
done

# Keep the full-suite fallback for CI configuration edits outside the Radio component slice.
if $config_changed && [ "$picked" != " RadioComponentsRenderTests " ]; then all=true; fi

if $all; then echo "tests=all"; echo "bundle=true"; exit 0; fi
if [ "$picked" = " " ]; then echo "tests=none"; else
  regex=""
  for t in Core Navidrome Librarian Audio UI; do
    case "$picked" in *" $t "*) regex="$regex${regex:+|}Discair${t}Tests" ;; esac
  done
  case "$picked" in
    *" RadioComponentsRenderTests "*) regex="$regex${regex:+|}RadioComponentsRenderTests" ;;
  esac
  echo "tests=$regex"
fi
echo "bundle=$bundle"
