import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/ledger_repository.dart';
import '../activation_screen.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';

/// Drops the same message down from the top of whatever screen is open.
///
/// Used where a write is refused — the add-record form, mainly. A snackbar was
/// wrong for this: it slides up from the bottom, over the keyboard, sits for
/// four seconds and leaves, which is how the app reports a typo, not how it
/// says the thing you were doing is no longer available. This stays until it is
/// dealt with.
void showLicenceNotice(BuildContext context) {
  final messenger = ScaffoldMessenger.of(context);
  final theme = Theme.of(context);

  void dismiss() => messenger.hideCurrentMaterialBanner();

  messenger
    ..clearMaterialBanners()
    ..showMaterialBanner(
      MaterialBanner(
        backgroundColor: theme.colorScheme.errorContainer,
        leading: Icon(
          Icons.lock_outline,
          color: theme.colorScheme.onErrorContainer,
        ),
        content: Text(
          'فعّل النسخة الكاملة للمتابعة',
          style: TextStyle(color: theme.colorScheme.onErrorContainer),
        ),
        actions: [
          TextButton(onPressed: dismiss, child: const Text('لاحقاً')),
          FilledButton(
            onPressed: () {
              dismiss();
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const ActivationScreen(),
                ),
              );
            },
            child: const Text('تفعيل'),
          ),
        ],
      ),
    );
}

/// Rolls down from the top of the ledger once the free version has run out.
///
/// Not a dialog: a dialog is dismissed and forgotten, and this is a state the
/// app stays in. Not an inline strip either — it arrives, which is what makes
/// it read as something that has changed rather than furniture that was always
/// there.
///
/// Nothing at all before the limit: no countdown, no warning. A free copy
/// should feel like a working app until the moment it is not.
///
/// The whole sheet opens the activation page, so there is no small target to
/// find — anywhere on it is the way forward.
class LicenceSheet extends ConsumerWidget {
  const LicenceSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(licenceProvider).valueOrNull;
    final locked = status?.readOnly ?? false;
    final theme = Theme.of(context);

    return ClipRect(
      // Grown from the top edge, so it unrolls downwards over the ledger
      // instead of fading in where it stands.
      child: AnimatedSize(
        duration: Motion.of(context, Motion.standard),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: !locked
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.md,
                  Insets.sm,
                  Insets.md,
                  Insets.xs,
                ),
                child: Material(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: Corners.lgAll,
                  child: InkWell(
                    borderRadius: Corners.lgAll,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const ActivationScreen(),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Insets.md,
                        vertical: Insets.md,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.lock_outline,
                            color: theme.colorScheme.onErrorContainer,
                            size: 22,
                          ),
                          const SizedBox(width: Insets.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'فعّل النسخة الكاملة',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: theme.colorScheme.onErrorContainer,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  // Says outright that nothing has been lost.
                                  // The first thought on seeing a lock over a
                                  // ledger is that the ledger has gone.
                                  status?.mismatchedKey ?? false
                                      ? 'المفتاح المحفوظ لا يخص هذا الاشتراك'
                                      : 'حساباتك وسجلاتك كما هي — التسجيل '
                                            'الجديد والنسخ الاحتياطي يحتاجان '
                                            'تفعيلاً',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onErrorContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: Insets.sm),
                          Icon(
                            Icons.chevron_left,
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
