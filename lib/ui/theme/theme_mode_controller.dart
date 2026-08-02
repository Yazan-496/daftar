import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/ledger_repository.dart';

/// The user's light/dark choice, persisted in settings.
///
/// Kept in a [Notifier] rather than a [FutureProvider] so the app can paint on
/// the first frame instead of waiting on a database read. The cost is that a
/// user who chose light on a dark device may see one frame of dark before the
/// saved preference lands. Reading one row from a local SQLite file takes a
/// millisecond or two, so that is a better trade than holding up launch.
final themeModeProvider =
    NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

class ThemeModeController extends Notifier<ThemeMode> {
  /// Riverpod throws if state is assigned after the provider is torn down,
  /// which the async load below can otherwise race with in tests.
  var _disposed = false;

  /// Set once the user picks a mode themselves.
  ///
  /// Without this the startup read can land *after* an early tap and quietly
  /// undo it: the load would find the not-yet-written old value and write it
  /// back over the new one. Only a narrow window at launch, but the symptom --
  /// a setting that flips itself back a moment after being changed -- is the
  /// kind of bug users never manage to report reproducibly.
  var _chosen = false;

  @override
  ThemeMode build() {
    ref.onDispose(() => _disposed = true);
    _load();
    // Following the device is the honest default: the app has no opinion until
    // the user expresses one.
    return ThemeMode.system;
  }

  Future<void> _load() async {
    final saved = await ref.read(ledgerRepositoryProvider).themeMode();
    if (_disposed || _chosen) return;
    final mode = decode(saved);
    if (mode != state) state = mode;
  }

  /// Applies the choice immediately, then writes it.
  ///
  /// This order is deliberate: the switch should feel instant, and a failed
  /// write is not worth blocking the user's own setting on.
  Future<void> choose(ThemeMode mode) async {
    _chosen = true;
    state = mode;
    await ref.read(ledgerRepositoryProvider).setThemeMode(encode(mode));
  }

  /// Anything unrecognised -- including a value written by a future version --
  /// falls back to the system setting rather than throwing.
  @visibleForTesting
  static ThemeMode decode(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  /// Null means "no preference stored", which reads back as
  /// [ThemeMode.system].
  @visibleForTesting
  static String? encode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => null,
      };
}

/// The Arabic name for each mode, used by the settings screen.
extension ThemeModeLabel on ThemeMode {
  String get label => switch (this) {
        ThemeMode.light => 'فاتح',
        ThemeMode.dark => 'داكن',
        ThemeMode.system => 'حسب النظام',
      };

  String get description => switch (this) {
        ThemeMode.light => 'خلفية بيضاء دائماً',
        ThemeMode.dark => 'خلفية داكنة دائماً، أوضح في الإضاءة المنخفضة',
        ThemeMode.system => 'يتبع إعداد الجهاز تلقائياً',
      };

  IconData get icon => switch (this) {
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      };
}
