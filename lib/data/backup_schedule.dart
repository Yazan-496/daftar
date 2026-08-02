/// How often the app backs itself up without being asked.
///
/// The backup runs when the app is opened and finds one due — there is no
/// background scheduler. That is a real limitation and worth stating plainly:
/// an app that is never opened is never backed up. It is also a small one,
/// because an app that is never opened has nothing new to back up, and because
/// the alternative — a background job on Android — is silently killed by the
/// battery managers on exactly the low-end phones this app is written for.
///
/// Stored by [name], so adding a value later cannot renumber the existing ones.
enum BackupCadence {
  /// Nothing happens unless the user asks for it.
  manual('يدوي', 'لا تُحفظ نسخة إلا عند طلبها', null),

  daily('يومي', 'نسخة كل يوم', Duration(days: 1)),
  weekly('أسبوعي', 'نسخة كل أسبوع', Duration(days: 7)),

  /// Thirty days, not "the same date next month". A ledger does not care which
  /// day of the month it is, and a fixed interval has no February problem.
  monthly('شهري', 'نسخة كل ثلاثين يوماً', Duration(days: 30));

  const BackupCadence(this.label, this.description, this.every);

  /// What the user picks.
  final String label;

  /// What that means, in the settings list.
  final String description;

  /// Null for [manual], which is the whole of the difference.
  final Duration? every;

  bool get isAutomatic => every != null;

  /// Whether a backup is owed, given when one was last attempted.
  bool isDue(DateTime? since) {
    final every = this.every;
    if (every == null) return false;
    if (since == null) return true;

    final elapsed = DateTime.now().difference(since);
    // A negative interval means the clock has moved backwards since the last
    // attempt — a manually corrected date, or a phone that lost its battery.
    // Treated as due: the alternative is a backup that stops happening until
    // the clock catches up, which could be months.
    return elapsed.isNegative || elapsed >= every;
  }

  /// Reads back what was stored, defaulting to [daily] for a ledger that has
  /// never been asked.
  ///
  /// Daily rather than manual, because the default is what almost every user
  /// will keep, and the cost of a needless backup is a few kilobytes while the
  /// cost of a missing one is the whole ledger.
  static BackupCadence parse(String? stored) => values.firstWhere(
    (cadence) => cadence.name == stored,
    orElse: () => BackupCadence.daily,
  );
}
