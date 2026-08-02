# Quickstart: Core Ledger

**Feature**: `core-ledger` | **Date**: 2026-07-29

How to build, run and verify this feature on this machine.

---

## One-time setup before implementation starts

**Set `PUB_CACHE` to a space-free path.** This feature adds `path_provider`,
which pulls in `objective_c`, whose native-assets build hook does not quote
paths. The profile path contains a space, so the build fails with
`'C:\Users\Yazan' is not recognized`. Run once, then open a new terminal:

```powershell
setx PUB_CACHE C:\pubcache
```

The current empty app does not depend on `path_provider`, so this bug is
dormant right now. It wakes the moment the storage layer lands.

---

## Build and run

```powershell
cd "C:\Users\Yazan Ad\Desktop\External\Ayham"
.\run.ps1
```

After an interrupted or failed build:

```powershell
.\run.ps1 -Clean
```

Once running: `r` hot reload · `R` hot restart · `q` quit.

**Never build through a junction path** such as `C:\ayham_test`. Gradle resolves
the real and linked paths to different lock files and deadlocks against itself
with "Timeout waiting to lock build logic queue".

---

## Code generation

Drift generates `database.g.dart` from the table definitions. After any change
to `lib/data/database.dart`:

```powershell
dart run build_runner build
```

If generated output goes stale and conflicts:

```powershell
dart run build_runner build --delete-conflicting-outputs
```

---

## Tests

```powershell
flutter analyze
flutter test
```

Both must be clean before the feature is Implemented (constitution Principle IX).

Database tests use an in-memory SQLite instance, so they need no device and run
in milliseconds:

```dart
final db = AppDatabase.forTesting(NativeDatabase.memory());
```

**Note**: `drift` exports an `isNull` symbol that collides with `matcher`'s.
Import it narrowly in tests: `import 'package:drift/drift.dart' show Value;`

Likewise `package:intl` exports a `TextDirection` that shadows Flutter's. Import
`intl` as `show DateFormat` anywhere `TextDirection.rtl` is used.

---

## Verifying on device (Principle IX)

A passing test suite is not sufficient. Before marking the feature Verified,
confirm on the running app:

1. **Offline** — put BlueStacks/device in airplane mode, or note that the app
   never requests network. Add a person and an entry; nothing prompts to sign in
   (FR-026, SC-003).
2. **RTL** — every screen reads right-to-left, with amounts and labels on the
   correct sides (FR-027).
3. **Eastern-Arabic digits** — type `٥٠٠٠` into the amount field and confirm the
   balance matches `5000` (FR-028, SC-006).
4. **Two totals** — with one person owing and another owed, confirm both totals
   appear and no combined figure exists anywhere (FR-013, SC-007).
5. **Multi-currency row** — give one person a balance in new lira and in USD;
   confirm one row containing both (FR-014a).
6. **Undo** — delete an entry, take the undo, confirm the balance returns
   exactly (FR-011a).
7. **Persistence** — force-stop the app, reopen; all data intact (FR-024,
   SC-008).

Useful commands:

```powershell
# force-stop, to test persistence
C:\Android\platform-tools\adb.exe -s 127.0.0.1:5555 shell am force-stop sy.daftar.hisabat

# wipe app data, to test first-run seeding
C:\Android\platform-tools\adb.exe -s 127.0.0.1:5555 shell pm clear sy.daftar.hisabat
```

---

## Manual smoke path

Fastest end-to-end check that the feature works:

1. Fresh install → ledger is empty, with an empty-state message, no login prompt
2. Add person `أحمد محمد`
3. Add entry: `5000`, direction لك, today, note `بضاعة` → balance shows 5000 لك
4. Add entry: `2000`, direction عليك → balance shows 3000 لك
5. Add person `سعيد`, entry `1000` direction عليك → totals show 3000 لك and
   1000 عليك separately
6. Open `أحمد محمد` → two entries listed, newest first, no running balance column
7. Edit the 5000 entry to 4000 → balance becomes 2000 لك immediately
8. Delete an entry → confirmation names it; accept; take the undo → balance
   returns
9. Add entry in USD to `أحمد محمد` → his row shows two balances
10. Force-stop and reopen → everything above is still there
