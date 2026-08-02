import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backup_screen.dart';
import 'theme/theme_mode_controller.dart';
import 'theme/tokens.dart';

/// General app settings.
///
/// Distinct from the العملات screen, which is currency configuration and is
/// reached separately. This screen is for preferences about the app itself;
/// nothing here can change a recorded amount.
class AppSettingsScreen extends ConsumerWidget {
  const AppSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: Insets.screen,
        children: [
          Text('المظهر', style: theme.textTheme.titleMedium),
          const SizedBox(height: Insets.xs),
          Text(
            'اختر مظهر التطبيق. لا يؤثر هذا على أي مبلغ مسجَّل.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: Insets.md),
          Card(
            child: RadioGroup<ThemeMode>(
              groupValue: mode,
              onChanged: (selected) {
                if (selected == null) return;
                ref.read(themeModeProvider.notifier).choose(selected);
              },
              child: Column(
                children: [
                  // ThemeMode.values orders system first, which is also the
                  // default, so the list reads top-down from "no choice".
                  for (final option in ThemeMode.values)
                    RadioListTile<ThemeMode>(
                      value: option,
                      title: Text(option.label),
                      subtitle: Text(
                        option.description,
                        style: theme.textTheme.bodySmall,
                      ),
                      secondary: Icon(option.icon),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Insets.xl),
          Text('البيانات', style: theme.textTheme.titleMedium),
          const SizedBox(height: Insets.xs),
          Text(
            'الدفتر محفوظ على هذا الجهاز وحده. النسخة الاحتياطية هي الطريقة '
            'الوحيدة لنقله إلى هاتف آخر أو استعادته بعد فقدانه.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: Insets.md),
          Card(
            child: ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('النسخ الاحتياطي'),
              subtitle: const Text('إنشاء نسخة أو استعادة واحدة'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const BackupScreen()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
