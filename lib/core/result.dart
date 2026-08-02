/// Why a write was refused.
///
/// The repository returns failures as values rather than throwing, so callers
/// have to acknowledge them. A ledger that silently swallows a rejected entry
/// is worse than one that refuses loudly.
enum ValidationError {
  /// A person's name was empty, or whitespace only.
  emptyName,

  /// An amount was zero or negative. Direction is carried by the entry's
  /// direction field, never by a minus sign (FR-008).
  nonPositiveAmount,

  /// The amount text could not be read as a number at all.
  unparseableAmount,

  /// The amount had a fractional part in a currency that has none. Rejected
  /// rather than rounded, because rounding a ledger entry loses money the user
  /// typed (FR-021b).
  fractionNotAllowed,

  /// The row a write named is gone — deleted from another screen, most likely,
  /// while this one still had it on display.
  notFound,

  /// The row is the one that closed an account. Closing is final, so nothing
  /// about that row is editable by any route.
  closingRowLocked,

  /// The row sits behind a closure. Everything settled by a closing row is
  /// frozen; anything recorded after it is not.
  accountClosed,

  /// A move between the lira and the dollar was asked for with no dollar rate
  /// on file. Refused rather than guessed at.
  missingRate,

  /// The free allowance is used up and this copy is not activated.
  ///
  /// Only writes are refused. Everything already recorded stays readable and
  /// backups keep working — see `Limits`.
  limitReached,

  /// The converted amount rounds to nothing in the target currency — a few old
  /// lira are worth less than one cent. Refused rather than saved as zero.
  amountVanishesInMove,
}

extension ValidationErrorMessage on ValidationError {
  /// Arabic message shown to the user. Every string in this feature is Arabic
  /// (FR-029).
  String get message => switch (this) {
    ValidationError.emptyName => 'أدخل الاسم',
    ValidationError.nonPositiveAmount => 'أدخل مبلغاً أكبر من صفر',
    ValidationError.unparseableAmount => 'أدخل مبلغاً صحيحاً',
    ValidationError.fractionNotAllowed => 'هذه العملة لا تقبل الكسور',
    ValidationError.notFound => 'لم يعد هذا السجل موجوداً',
    ValidationError.closingRowLocked => 'سجل الإغلاق لا يُعدّل',
    ValidationError.accountClosed => 'سجلات ما قبل الإغلاق لا تُعدّل',
    ValidationError.missingRate => 'حدّد سعر الدولار أولاً',
    ValidationError.amountVanishesInMove =>
      'المبلغ أصغر من أن يظهر في هذه العملة',
    ValidationError.limitReached =>
      'انتهت السجلات المجانية — فعّل النسخة للمتابعة',
  };
}

/// Either a value or the reason it could not be produced.
sealed class Result<T> {
  const Result();

  const factory Result.ok(T value) = Ok<T>;
  const factory Result.failed(ValidationError error) = Failed<T>;

  bool get isOk => this is Ok<T>;

  /// The value, or null when this is a failure.
  T? get valueOrNull => switch (this) {
    Ok<T>(:final value) => value,
    Failed<T>() => null,
  };

  /// The error, or null when this succeeded.
  ValidationError? get errorOrNull => switch (this) {
    Ok<T>() => null,
    Failed<T>(:final error) => error,
  };
}

final class Ok<T> extends Result<T> {
  const Ok(this.value);
  final T value;
}

final class Failed<T> extends Result<T> {
  const Failed(this.error);
  final ValidationError error;
}
