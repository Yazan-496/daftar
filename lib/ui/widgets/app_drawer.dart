import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/conversion.dart';
import '../../core/money.dart';
import '../../data/ledger_repository.dart';
import '../../data/models.dart';
import '../activation_screen.dart';
import '../app_settings_screen.dart';
import '../backup_screen.dart';
import '../settings_screen.dart';
import '../theme/ledger_colors.dart';
import '../theme/theme_mode_controller.dart';
import 'dollar_refresh_button.dart';
import 'ledger_mark.dart';

/// The sidebar.
///
/// Carries navigation plus the two facts a shopkeeper wants at a glance without
/// opening anything: how many accounts he keeps, and when the dollar rate was
/// last refreshed.
class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final people = ref.watch(peopleProvider).valueOrNull;
    final totals = ref.watch(convertedTotalsProvider(null)).valueOrNull;
    final rate = ref.watch(usdRateProvider).valueOrNull;
    final rateAt = ref.watch(usdRateUpdatedAtProvider).valueOrNull;
    final lastBackup = ref.watch(lastBackupProvider).valueOrNull;

    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(peopleCount: people?.length ?? 0, totals: totals),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('الدفتر'),
              selected: true,
              onTap: () => Navigator.pop(context),
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('العملات'),
              subtitle: Text(
                rate == null
                    ? 'لم يتم تحديد سعر الدولار'
                    : '١ \$ = ${(rate / 100).toStringAsFixed(2)} ل.س ج',
                style: theme.textTheme.labelSmall,
              ),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('تحديث سعر الدولار'),
              subtitle: Text(
                rateAt == null
                    ? 'لم يُحدَّث بعد'
                    : 'آخر تحديث '
                          '${DateFormat('yyyy/MM/dd h:mm a', 'ar').format(rateAt)}',
                style: theme.textTheme.labelSmall,
              ),
              onTap: () async {
                Navigator.pop(context);
                final result = await ref.read(rateRefresherProvider).refresh();
                ref
                  ..invalidate(usdRateProvider)
                  ..invalidate(usdRateUpdatedAtProvider)
                  ..invalidate(convertedTotalsProvider);
                if (context.mounted) showRateResult(context, result);
              },
            ),
            // Its own line in the drawer, not buried in الإعدادات. This is the
            // only thing standing between a shopkeeper and losing every
            // receivable he has, and it should be found without hunting.
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('النسخ الاحتياطي'),
              subtitle: Text(
                lastBackup == null
                    ? 'لم يتم إنشاء نسخة بعد'
                    : 'آخر نسخة '
                          '${DateFormat('yyyy/MM/dd', 'ar').format(lastBackup)}',
                style: theme.textTheme.labelSmall,
              ),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const BackupScreen()),
                );
              },
            ),
            // Reachable before the limit bites, so activating is something a
            // user can choose to do rather than only something they are forced
            // into halfway through recording a sale.
            Builder(
              builder: (context) {
                final licence = ref.watch(licenceProvider).valueOrNull;
                return ListTile(
                  leading: Icon(
                    licence?.activated ?? false
                        ? Icons.verified_outlined
                        : Icons.workspace_premium_outlined,
                  ),
                  title: const Text('النسخة الكاملة'),
                  subtitle: Text(
                    licence == null
                        ? ''
                        : licence.activated
                        ? 'مفعّلة'
                        : 'النسخة المجانية',
                    style: theme.textTheme.labelSmall,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const ActivationScreen(),
                      ),
                    );
                  },
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('الإعدادات'),
              subtitle: Text(
                ref.watch(themeModeProvider).label,
                style: theme.textTheme.labelSmall,
              ),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AppSettingsScreen()),
                );
              },
            ),
            const Spacer(),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              // child: Text(
              //   'يعمل بدون إنترنت. تُحفظ كل الحركات على هذا الجهاز.',
              //   style: theme.textTheme.labelSmall,
              //   textAlign: TextAlign.center,
              // ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.peopleCount, required this.totals});

  final int peopleCount;
  final ConvertedTotals? totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 22),
      // Echoes the splash, so opening the drawer feels like the same app.
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF0B3A2E), Color(0xFF06231E)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const LedgerMark(size: 34, rim: false),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'دفتر الحسابات',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'بالليرة الجديدة',
            style: theme.textTheme.labelMedium?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 12),
          Text(
            '$peopleCount حساب',
            style: theme.textTheme.labelLarge?.copyWith(color: Colors.white),
          ),
          if (totals != null) ...[
            const SizedBox(height: 8),
            // Two figures, never one. Same rule as everywhere else.
            Row(
              children: [
                Expanded(
                  child: _MiniTotal(
                    direction: EntryDirection.credit,
                    amountMinor: totals!.owedToUserMinor,
                    currency: totals!.displayCurrency,
                  ),
                ),
                Expanded(
                  child: _MiniTotal(
                    direction: EntryDirection.debit,
                    amountMinor: totals!.owedByUserMinor,
                    currency: totals!.displayCurrency,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniTotal extends StatelessWidget {
  const _MiniTotal({
    required this.direction,
    required this.amountMinor,
    required this.currency,
  });

  final EntryDirection direction;
  final int amountMinor;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // The header keeps its dark gradient in both themes, so it always wants
    // the dark-theme pairings regardless of what the rest of the app is
    // showing. Taken from the same source as everywhere else rather than
    // redefined here -- a fourth pair of hand-picked greens and reds is how
    // the palette stops being a palette.
    final colour = LedgerColors.dark.forDirection(direction);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          direction.label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: Colors.white.withValues(alpha: 0.75),
          ),
        ),
        Text(
          Money.format(
            amountMinor,
            decimalPlaces: currency.decimalPlaces,
            code: currency.code,
          ),
          style: theme.textTheme.titleMedium?.copyWith(
            color: colour,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
