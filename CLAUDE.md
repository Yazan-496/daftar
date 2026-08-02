# Ayham Development Guidelines

Auto-generated from all feature plans. Last updated: 2026-07-29

## Active Technologies

- Dart 3.x / Flutter 3.44.8 (stable) + `drift` (SQLite ORM + codegen), `sqlite3_flutter_libs` (core-ledger)

## Project Structure

```text
src/
tests/
```

## Commands

# Add commands for Dart 3.x / Flutter 3.44.8 (stable)

## Code Style

Dart 3.x / Flutter 3.44.8 (stable): Follow standard conventions

## Recent Changes

- core-ledger: Added Dart 3.x / Flutter 3.44.8 (stable) + `drift` (SQLite ORM + codegen), `sqlite3_flutter_libs`

<!-- MANUAL ADDITIONS START -->

## Corrections to the auto-generated sections above

The "Project Structure" block above is the generator's default and is wrong for
this project. There is no `src/` or `tests/`. The real layout is:

```text
lib/            # app code: core/, data/, ui/
test/           # flutter_test suites
android/        # build config -- load-bearing, see below
assets/fonts/   # NotoNaskhArabic.ttf, bundled for consistent Arabic rendering
tools/          # make_icon.py, fetch-artifact.ps1
specs/          # Spec Kit feature specs
reference/      # earlier scaffold, gitignored, excluded from analysis
```

## Commands

```powershell
.\run.ps1                    # build + run on BlueStacks (debug, hot reload)
.\run.ps1 -Clean             # after a failed or interrupted build
flutter analyze              # must be clean
flutter test                 # must pass
dart run build_runner build  # after changing lib/data/database.dart
python tools\make_icon.py    # regenerate launcher icons
```

## Environment constraints (do not "fix" these)

`android/gradle.properties`, `android/settings.gradle.kts` and
`android/build.gradle.kts` carry non-default settings that this machine and
connection require. The constitution forbids reverting them to Flutter template
defaults.

- **Gradle heap is capped at 2 GB.** The machine has 7.7 GB total; the template's
  `-Xmx8G` exceeds physical RAM and kills the daemon mid-build with "Gradle build
  daemon disappeared unexpectedly".
- **Aliyun mirrors sit ahead of `google()`**, plus a local file repo at
  `C:\localmaven`. Gradle's HTTP client stalls against `dl.google.com` here and
  fails after 30-45 minutes with "Read timed out". `tools\fetch-artifact.ps1`
  fetches anything that still fails.
- **Never build through a junction path** such as `C:\ayham_test`. Gradle maps
  the real and linked paths to different lock files and deadlocks against itself.
- **No path reaching a build hook may contain a space.** `path_provider` pulls
  in `objective_c`, the one dependency with a native-assets build hook. Dart's
  `Process.run(runInShell: true)` escapes arguments but not the executable, so
  a space anywhere in the spawned binary's path reaches `cmd.exe` bare and the
  build dies with `'C:\Users\Yazan' is not recognized`. The profile path is
  `C:\Users\Yazan Ad\`, so two paths need pinning:
  - `PUB_CACHE` -- fix once with `setx PUB_CACHE C:\pubcache`.
  - `FLUTTER_ROOT` -- always build through `C:\flutter`, a symlink to
    `C:\Users\Yazan Ad\develop\flutter`. `.\run.ps1` does this; a bare
    `flutter run` picks the SDK off `PATH` and fails. `android/local.properties`
    already carries `flutter.sdk=C:\flutter`.

  The hook itself is a red herring in the error text -- it bails out
  immediately on Android. It is *compiling* the hook that fails.

- **`NO_PROXY` must exempt localhost.** This machine sets `HTTP_PROXY` and
  `HTTPS_PROXY` to a remote proxy. Dart's `HttpClient` honours those for
  *every* host including `127.0.0.1`, so `flutter test` -- which talks to its
  own test harness over a local websocket -- gets a 503 from the proxy and
  every suite dies with `Connection closed before test suite loaded`. It looks
  like broken tests and is not. Fix once with:

  ```powershell
  setx NO_PROXY "127.0.0.1,localhost,::1"
  ```

  This is also the first thing to suspect when Gradle stalls on `dl.google.com`.

## Language gotchas hit before

- `package:intl` exports a `TextDirection` that shadows Flutter's. Import it as
  `show DateFormat` wherever `TextDirection.rtl` is used.
- `drift` exports `isNull`, colliding with `matcher`'s in tests. Import it as
  `show Value`.

## Non-negotiables

See `.specify/memory/constitution.md`. The ones most easily violated by accident:

- Money is **integer minor units**, never a float, anywhere.
- **لك and عليك are never netted** into one figure, at any aggregation level.
- **No automatic currency conversion**, ever. Old lira and new lira are separate
  currencies, not a formatting difference.
- Balances are **derived**, never stored.
- UUID primary keys and soft deletes on every table, so sync can be added later
  without migrating user data.

<!-- MANUAL ADDITIONS END -->
