import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'ui/people_screen.dart';
import 'ui/splash_screen.dart';
import 'ui/theme/app_theme.dart';
import 'ui/theme/theme_mode_controller.dart';
import 'ui/widgets/auto_backup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Arabic date and time names, loaded before anything can format one. Without
  // this, asking DateFormat for the 'ar' locale throws rather than falling
  // back — and every clock reading in the app is Arabic.
  await initializeDateFormatting('ar');

  // Android's own photo picker, rather than the document intent image_picker
  // otherwise falls back to.
  //
  // The fallback opens the Files app, where the user can pick a PDF or a zip
  // and the app is handed something that is not a picture at all. The photo
  // picker shows photos, returns photos, and asks for no storage permission to
  // do it.
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) picker.useAndroidPhotoPicker = true;

  runApp(const ProviderScope(child: DaftarApp()));
}

class DaftarApp extends ConsumerWidget {
  const DaftarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'دفتر الحسابات بالليرة الجديدة',
      debugShowCheckedModeBanner: false,

      // Arabic and RTL are the default, not a localisation pass applied later
      // (constitution Principle V). Every screen inherits this direction.
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],

      // Both themes are always built; which one is used is the user's choice,
      // defaulting to the device setting. See `ui/theme/`.
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),

      // The splash covers the database opening — migration and currency
      // seeding — rather than being a fixed decorative delay.
      //
      // AutoBackup sits inside it, so the scheduled backup runs against a
      // database that is already open, and above the ledger, so it survives
      // navigation into an account and back.
      home: const SplashGate(child: AutoBackup(child: PeopleScreen())),
    );
  }
}
