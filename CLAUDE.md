# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

iptv-in-jail: an Objective-C (ARC) UIKit IPTV client for jailbroken iPads on iOS 12 (arm64). Built with [Theos](https://theos.dev) as a `.deb` (`com.local.iptv-in-jail`), not an Xcode project. UI strings and comments are in French; keep that convention.

## Commands

- Parser tests (macOS only, needs Foundation; this is what CI runs first):
  `clang -fobjc-arc -framework Foundation tests/m3u_test.m src/M3U.m -o /tmp/m3u_test && /tmp/m3u_test`
  Tests are a single `main()` with `assert`s, so there is no per-test runner. Add cases to `tests/m3u_test.m`.
- Build the package: `make package` (needs `$THEOS`, `ldid`, `dpkg`; output in `packages/`). The `internal-stage` rule in the Makefile calls `xcrun ibtool` to compile `LaunchScreen.storyboard`, so the build only works on macOS.
- CI (`.github/workflows/build.yml`, on push to `main`) runs the tests, builds the `.deb`, generates a Sileo/Zebra apt repo (`Packages`, `Release`) and deploys it to GitHub Pages.
- Bump the version in `control` for releases. All Objective-C sources live in `src/`; new ones must be added to `iptv-in-jail_FILES` in the `Makefile`. Only `src/M3U.m` is covered by tests.

## Architecture

Netflix-style UI: a `UITabBarController` (built in `main.m`) with Accueil, Direct, Films, Séries and Réglages (`SourcesVC`). The app is dark-themed (`AppBG()` / `AppAccent()` in `UI.m`) and tab icons are drawn in code by `TabIcon()` in `UI.m` (no assets in the repo, no SF Symbols before iOS 13).

- `M3U.{h,m}`: the only layer that is pure Foundation, with no UIKit. It holds the `Channel` model (name, group, url, poster `image`, `plot`, `rating`, `vodID`, `seriesID`, `added`), the M3U parser (`ParseM3U`), Xtream Codes URL building and parsing (`XtreamNormalize`, `XtreamAPIURL`, `XtreamActions`, `ParseXtream`, `ParseXtreamEpisodes`, `ParseXtreamInfo`), and `GroupByQuality`. Keep new parsing logic here so `tests/m3u_test.m` can cover it on the host. `ParseXtream` accepts the raw `NSData` of the streams action and reads it object by object (`EachJSONObject`) to keep memory low on a 1 GB device.
- `Library.{h,m}`: the shared data layer. `Library.shared` loads and caches the active source's list per kind (`live`/`movie`/`series`), merges concurrent requests for the same kind, and drops responses from before the last `reset` (generation counter). Source changes call `-reset`, which posts `LibraryResetNotification`; the screens mark themselves dirty and reload on their next appearance. It also owns the shared `Session()` (VLC User-Agent, because many providers reject the iOS one) and `HTTPError()`. M3U sources only provide `live`; movies and series come back empty. It keeps the streams response as raw `NSData` and fills `Channel.key` (folded name, `FoldedKey()`) on a background queue, so search is a plain `containsString:`.
- `SourcesVC.{h,m}`: source management and the Réglages tab. Sources (`m3u` or `xtream`) are stored in `NSUserDefaults`, exposed through `Sources()`, `CurrentSource()` and `CurrentSourceID()`. Xtream passwords are stored in plain text (a known shortcut, noted in the file). Its `onChange` block (set in `main.m`) calls `Library reset`. The footer holds the player picker.
- `ChannelsVC.{h,m}`: one `UICollectionViewController` per kind. Films and Séries are poster grids, Direct is a list of logos. Items are grouped into sections by category and filtered by the search bar. Long-press on a grouped live channel picks the quality. Item size is a fixed `layout.itemSize` recomputed in `viewDidLayoutSubviews` only when the width changes (no `sizeForItemAtIndexPath:`); the search is debounced (0.25 s). Tapping a section header collapses it (state in `collapsed`, by title; ignored while searching), and a nav-bar button collapses or expands all.
- `DetailVC.{h,m}`: movie or series page. A header (poster, plot, rating, player picker, Lecture/Reprendre) and, for a series, the episodes grouped by season, fetched with `get_series_info`. A movie fetches `get_vod_info` for its plot. `OpenChannel()` is the single entry point from any tap: movies and series (`vodID` / `seriesID`) push a `DetailVC`, anything else plays directly.
- `HomeVC.{h,m}`: banner plus horizontal rows (resume, recent movies and series, then categories). It reads only the `Library` cache and needs an Xtream source. The catalog rows (sort and grouping of the whole lists) are computed once per load on a background queue (`-recompute`); `-rebuild`, called on every appearance, only prepends the resume row. Row arrays are immutable so `RowCell` keeps its scroll position when unchanged.
- `Player.{h,m}`: `PlayChannel()` plays with `AVPlayerViewController` or, when the `useVLC` setting is on and VLC is installed, through `vlc-x-callback://` (needs `LSApplicationQueriesSchemes` in `Info.plist`). The integrated player saves the position every 10 s into a 20-entry history in `NSUserDefaults`, which drives "Reprendre". VLC playback is not tracked. AVPlayer cannot play mkv or avi, so `ParseXtream` rewrites those movie URLs to the panel's `.m3u8` HLS output.
- `UI.{h,m}`: shared UI helpers. `LoadImage()` downsamples posters with ImageIO (the iPad mini 3 has 1 GB of RAM) and caches them in memory (`NSCache`, 40 MB) and on disk (`NSURLCache`). `PosterCell` is the grid and list cell. Posters (`LoadImage(..., poster=YES)`) are cropped to 2:3 with rounded corners baked into the bitmap at `kPosterPx` (540 px high), so cells need no `cornerRadius` + `clipsToBounds` (offscreen rendering).
- Quality grouping (live, movies and series alike; for movies/series a tap on a merged row opens a version picker, then the `DetailVC` of the chosen one): items that differ only by a quality tag (SD/HD/FHD/UHD/4K, 720p, 1080p...) are merged into one row. `variants` is sorted from lowest to highest quality (`rank`) and `url` points to the lowest.
- App icon: `assets/logo.png` (1024 px source, a red retro TV with an open padlock). The sized PNGs in `Resources/Icon-*.png` are resized from it and declared under `CFBundleIcons~ipad` in `Info.plist`; Theos copies `Resources/` into the bundle.
- `main.m` contains the `AppDelegate`. It sets the audio session to Playback, which keeps sound on with the silent switch on. The app opens on the Réglages tab when no source exists.
