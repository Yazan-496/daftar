import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';

// CurrencyIds now lives in models.dart with the other plain types, so the UI
// can group currencies without importing drift. Re-exported here because
// callers already import it from this file.
//
// Must sit with the other directives: Dart requires every directive, `export`
// included, to precede the first declaration.
export 'models.dart' show CurrencyIds, LedgerTab;

part 'database.g.dart';

const _uuid = Uuid();

@DataClassName('CurrencyRow')
class Currencies extends Table {
  TextColumn get id => text().clientDefault(_uuid.v4)();

  /// Arabic display name. Old and new lira must be distinguishable at a glance
  /// (FR-021), so the words جديدة and قديمة appear in full.
  TextColumn get name => text()();
  TextColumn get code => text()();

  /// 0 for both Syrian lira, 2 for USD. Fixed per currency, never edited.
  IntColumn get decimalPlaces => integer()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PersonRow')
class People extends Table {
  TextColumn get id => text().clientDefault(_uuid.v4)();

  /// Deliberately NOT unique. Two customers may both be called أحمد and must
  /// stay separate records (FR-003).
  TextColumn get name => text()();

  /// Contact information only. Never used to match or deduplicate people.
  TextColumn get phone => text().nullable()();
  TextColumn get note => text().nullable()();

  /// The colour of this person's disc, as an ARGB value, or null to keep the
  /// one derived from their name.
  ///
  /// Stored rather than computed once chosen: the point of picking a colour is
  /// that it is *this* person's, and a hash that happened to produce it is not
  /// a decision anyone made.
  IntColumn get colorValue => integer().nullable()();

  /// When the account was pinned to the top of the ledger, or null if it is
  /// not pinned.
  ///
  /// A timestamp rather than a boolean so pinned accounts have an order of
  /// their own -- most recently pinned first -- instead of falling back to
  /// whatever the general sort happens to do among them.
  DateTimeColumn get pinnedAt => dateTime().nullable()();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// Groups the rows removed by one delete action, so undo restores exactly
  /// that set. Not the timestamp: those are stored per second, and two
  /// deletions inside one second would be indistinguishable.
  TextColumn get deletionBatch => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('EntryRow')
class Entries extends Table {
  TextColumn get id => text().clientDefault(_uuid.v4)();
  TextColumn get personId => text().references(People, #id)();

  // Named because this table points at currencies twice -- here and from
  // [movedFromCurrencyId] -- and drift cannot tell the two apart on its own.
  @ReferenceName('entries')
  TextColumn get currencyId => text().references(Currencies, #id)();

  /// Always positive, in the currency's minor unit. A 64-bit column: the spec
  /// requires totals of at least 999,999,999,999 to survive intact, which is
  /// about nine million times below the limit.
  IntColumn get amountMinor => integer()();

  /// Explicit direction. The sign of [amountMinor] is never used to carry this
  /// (FR-008).
  IntColumn get direction => intEnum<EntryDirection>()();

  /// The business date, normalised to midnight UTC so a timezone change cannot
  /// move an entry onto a different day. Distinct from [createdAt] (FR-023).
  DateTimeColumn get occurredOn => dateTime()();
  TextColumn get note => text().nullable()();

  /// True for the settlement row written by "إغلاق الحساب".
  ///
  /// Such a row is not a movement of money — nobody paid anything. It is the
  /// ledger being ruled off: it carries whatever amount brings the balance to
  /// zero, and it is the only kind of row the user cannot edit or delete
  /// directly. Reopening the account removes it, which is what makes the
  /// closure reversible without the arithmetic ever being rewritten.
  BoolColumn get isClosing => boolean().withDefault(const Constant(false))();

  /// The currency this entry was recorded in before it was moved, or null if
  /// it has never been moved.
  ///
  /// A movement between currencies here is a *correction* — an amount filed
  /// under the wrong currency — never a conversion. The figure is untouched
  /// (Principle IV): only the answer to "which currency was this always in?"
  /// changes. Keeping the old id is what lets the row say it was moved, and
  /// lets it be put back exactly where it came from.
  @ReferenceName('movedEntries')
  TextColumn get movedFromCurrencyId =>
      text().nullable().references(Currencies, #id)();

  /// What the amount was before the move, in the old currency's minor units.
  ///
  /// Kept so putting a row back is a restoration rather than a second
  /// conversion. Converting out and back at a rate that moved in between would
  /// return a different number than was recorded, and the figure the customer
  /// agreed to would be gone.
  IntColumn get movedFromAmountMinor => integer().nullable()();

  /// A photo attached to this entry — a receipt, a delivery note — as a file
  /// name inside the app's own image folder.
  ///
  /// The name only, never the full path. An app's documents directory is not
  /// the same string between installs or platforms, and a stored absolute path
  /// is a picture that goes missing the first time the OS moves the sandbox.
  TextColumn get imageName => text().nullable()();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// See [People.deletionBatch].
  TextColumn get deletionBatch => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Small key-value store for user preferences.
///
/// Kept in the same database rather than in a separate preferences package: it
/// is one more table, it stays offline, and a future backup picks it up with
/// everything else.
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text().nullable()();

  DateTimeColumn get updatedAt => dateTime().clientDefault(DateTime.now)();

  @override
  Set<Column> get primaryKey => {key};
}

class SettingKeys {
  const SettingKeys._();

  /// Currency the ledger is summarised in. Defaults to the new lira.
  static const displayCurrency = 'display_currency';

  /// Hundredths of a new lira per one US dollar (132.25 lira → 13225).
  /// Absent until the user sets it or a fetch succeeds.
  static const usdRate = 'usd_rate';

  /// When [usdRate] was last updated, ISO-8601.
  static const usdRateUpdatedAt = 'usd_rate_updated_at';

  /// Where it came from: the rate source's name, or 'manual'.
  static const usdRateSource = 'usd_rate_source';

  /// Which theme the app renders in: `light`, `dark`, or absent to follow the
  /// device. Stored as text rather than a boolean so "follow the system" is a
  /// real third state and not the absence of a choice.
  static const themeMode = 'theme_mode';

  /// How many entries this ledger has ever recorded.
  ///
  /// Lifetime, and never decremented. A count of rows *currently* present would
  /// be reset by deleting old ones, which is both trivial to do and something a
  /// user might do for entirely innocent reasons — the number has to mean "how
  /// much has this ledger been used", not "how full is it now".
  ///
  /// Carried in every backup, and taken as max(local, backup) on restore.
  static const entriesCreated = 'entries_created_total';

  /// When a backup last completed, ISO-8601. Shown in settings, because a
  /// backup that quietly stopped running three weeks ago is worse than none.
  static const lastBackupAt = 'last_backup_at';

  /// How often to back up on its own: `daily`, `weekly`, `monthly` or
  /// `manual`. See [BackupCadence].
  static const backupCadence = 'backup_cadence';

  /// When an automatic backup was last *attempted*, ISO-8601 — which is not the
  /// same as when one last succeeded.
  ///
  /// Scheduling reads this rather than [lastBackupAt] so a backup that cannot
  /// be written — permission withdrawn, storage full — is retried on the next
  /// cadence rather than on every launch, and warned about once rather than
  /// every time the app is opened.
  static const backupAttemptedAt = 'backup_attempted_at';

  /// This ledger's permanent subscription number, generated once on first use.
  ///
  /// The thing an activation key is signed over. It lives in the database, so
  /// it is inside every backup — which is what lets a paying customer move to a
  /// new phone, restore, and find the app already activated without having to
  /// ask for anything.
  ///
  /// The alternative was binding to the handset, which cannot survive a new
  /// phone by construction. That protects harder against a shared key and
  /// charges the customer for the protection every time he replaces his phone.
  static const licenceAccountId = 'licence_account_id';

  /// The Google address the user connected for Drive backups, if any.
  ///
  /// Remembered so the panel can tell that two rows are the same person. Read
  /// from what the user themselves chose in the account picker; the app asks
  /// Google for nothing else about them.
  static const driveEmail = 'drive_email';

  /// A subscription number this ledger used to have, waiting to be reported.
  ///
  /// Set by a restore that brings an older number back: the fresh install had
  /// generated one of its own and already told the panel about it, and that row
  /// is now a ghost that will never update again. Reporting the old number once
  /// lets the panel drop it. Cleared as soon as that report gets through.
  static const replacedLicenceId = 'licence_replaced_id';

  /// When this copy last reported itself to the panel, ISO-8601.
  ///
  /// Stamped on every attempt, successful or not, so a phone that cannot reach
  /// the Worker tries once a day rather than on every launch.
  static const lastPingAt = 'install_pinged_at';

  /// The activation key, as pasted by the user.
  ///
  /// Stored rather than a "this copy is paid for" flag, so it can be verified
  /// against the device on every launch. A flag would travel with the database
  /// into a backup and activate whatever phone that backup was restored onto.
  static const licenceKey = 'licence_key';

  /// Whether a backup is waiting to go up to Drive.
  ///
  /// Set when a scheduled backup is taken and the upload does not go through —
  /// almost always no network. Cleared when one succeeds. Kept in the database
  /// rather than in memory so it survives the app being closed, which is
  /// exactly the case it exists for: the phone is offline now and online
  /// tomorrow, and the copy that matters must not be the one still sitting on
  /// the device that is about to be lost.
  static const driveUploadPending = 'drive_upload_pending';
}

@DriftDatabase(tables: [Currencies, People, Entries, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_open());

  /// In-memory database for tests: `AppDatabase.forTesting(NativeDatabase.memory())`.
  AppDatabase.forTesting(super.executor);

  /// The ledger, on disk, in the app's documents directory.
  ///
  /// Named here rather than at the two places that open and copy it. A backup
  /// that archived `daftar.sqlite` while the app had opened `ledger.sqlite`
  /// would produce an empty restore and no error anywhere.
  static const fileName = 'daftar.sqlite';

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createIndexes();
      await _seedCurrencies();
    },
    onUpgrade: (m, from, to) async {
      // v2 added the settings table for the display currency and USD rate.
      if (from < 2) {
        await m.createTable(settings);
      }
      // v3 added pinning. Existing rows get null, which is "not pinned",
      // so no ledger changes shape on upgrade.
      if (from < 3) {
        await m.addColumn(people, people.pinnedAt);
      }
      // v4 added account closure and cross-currency moves. Both columns
      // default to "never happened" on existing rows, so no balance
      // anywhere changes on upgrade.
      if (from < 4) {
        await m.addColumn(entries, entries.isClosing);
        await m.addColumn(entries, entries.movedFromCurrencyId);
      }
      // v5 keeps the pre-move amount, so a move between currencies of
      // different precision can be undone exactly.
      if (from < 5) {
        await m.addColumn(entries, entries.movedFromAmountMinor);
      }
      // v6 lets an account carry a chosen colour. Null means the disc keeps
      // the colour its name produces, which is every existing account.
      if (from < 6) {
        await m.addColumn(people, people.colorValue);
      }
      // v7 lets an entry carry a photo. Existing rows have none.
      if (from < 7) {
        await m.addColumn(entries, entries.imageName);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _createIndexes() async {
    // Every list read filters on deletedAt, and balances group by person and
    // currency. Without these, SC-004 at 2,000 entries is a table scan.
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_people_deleted ON people (deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_entries_person '
      'ON entries (person_id, deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_entries_currency ON entries (currency_id)',
    );
  }

  Future<void> _seedCurrencies() async {
    await batch((b) {
      b.insertAll(currencies, [
        CurrenciesCompanion.insert(
          id: const Value(CurrencyIds.newLira),
          name: 'ليرة سورية جديدة',
          code: 'ل.س ج',
          decimalPlaces: 0,
          sortOrder: const Value(0),
          isDefault: const Value(true),
        ),
        CurrenciesCompanion.insert(
          id: const Value(CurrencyIds.oldLira),
          name: 'ليرة سورية قديمة',
          code: 'ل.س ق',
          decimalPlaces: 0,
          sortOrder: const Value(1),
        ),
        CurrenciesCompanion.insert(
          id: const Value(CurrencyIds.usd),
          name: 'دولار أمريكي',
          code: '\$',
          decimalPlaces: 2,
          sortOrder: const Value(2),
        ),
      ]);
    });
  }
}

LazyDatabase _open() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    return NativeDatabase.createInBackground(
      File(p.join(dir.path, AppDatabase.fileName)),
    );
  });
}
