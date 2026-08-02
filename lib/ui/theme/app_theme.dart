import 'package:flutter/material.dart';

import 'ledger_colors.dart';
import 'motion.dart';
import 'tokens.dart';

/// Builds the light and dark themes from the tokens.
///
/// Everything visual that is not specific to one screen belongs here. A screen
/// that styles its own cards or buttons is a screen that will drift out of
/// step with the rest of the app the first time anything changes.
abstract final class AppTheme {
  /// The brand colour, unchanged: the teal the app already shipped with.
  static const seed = Color(0xFF00695C);

  /// The face every Latin character and every figure is set in.
  ///
  /// Quicksand has no Arabic glyphs whatsoever, which is why it can lead: the
  /// engine falls through to [arabicFont] for anything it cannot draw, so
  /// Arabic keeps the Naskh it needs and the numbers — the part of this app
  /// that is read most — get the rounded face.
  static const fontFamily = 'Quicksand';

  /// Bundled so Arabic renders identically on low-end devices whose own
  /// fallback fonts are poor. See `pubspec.yaml`.
  static const arabicFont = 'NotoNaskhArabic';

  static const fontFamilyFallback = [arabicFont];

  /// iOS-flat greys, used in the light theme in place of Material's tinted
  /// surfaces. The page is paper and the lines on it are faint.
  static const _paper = Color(0xFFFAFAFA);
  static const _rule = Color(0xFFD5D5D5);

  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final light = brightness == Brightness.light;
    var scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);

    // Only the light theme is repainted this way. The same two greys on a dark
    // surface would be a near-white page and an invisible rule.
    if (light) {
      scheme = scheme.copyWith(
        surface: _paper,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Colors.white,
        surfaceContainer: _paper,
        surfaceContainerHigh: const Color(0xFFF2F2F2),
        surfaceContainerHighest: const Color(0xFFEDEDED),
        outlineVariant: _rule,
      );
    }
    final ledger = brightness == Brightness.light
        ? LedgerColors.light
        : LedgerColors.dark;

    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      scaffoldBackgroundColor: light ? _paper : null,
    );

    final text = _arabicTextTheme(base.textTheme);

    return base.copyWith(
      textTheme: text,
      extensions: [ledger],

      // Uniform density rather than the platform-adaptive default. This app is
      // used standing up, at arm's length, often one-handed; the compact
      // desktop density would be actively worse here.
      visualDensity: VisualDensity.standard,

      // Every `MaterialPageRoute` in the app inherits the shared-axis
      // transition from here, so no screen has to opt in.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: SharedAxisPageTransitionsBuilder(),
          TargetPlatform.iOS: SharedAxisPageTransitionsBuilder(),
        },
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: scheme.primary,
        // Flat until something scrolls underneath it. A bar that is always
        // shadowed claims a separation from the content that is not there
        // while the page sits at the top.
        elevation: Elevations.flat,
        scrolledUnderElevation: Elevations.raised,
        centerTitle: true,
        titleTextStyle: text.titleLarge?.copyWith(
          fontWeight: FontWeight.bold,
          color: scheme.onSurface,
        ),
        iconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: Sizes.iconLarge,
        ),
      ),

      cardTheme: CardThemeData(
        // Outlined rather than raised. A ledger screen can hold half a dozen
        // cards at once, and six shadows stacked on one page turns into visual
        // noise that reads as depth without meaning anything.
        elevation: Elevations.flat,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: Corners.lgAll,
          side: BorderSide(color: scheme.outlineVariant, width: Sizes.border),
        ),
      ),

      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: Sizes.hairline,
        thickness: Sizes.hairline,
      ),

      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Insets.lg,
          vertical: Insets.xs,
        ),
        minVerticalPadding: Insets.sm,
        titleTextStyle: text.titleMedium,
        subtitleTextStyle: text.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        shape: const RoundedRectangleBorder(borderRadius: Corners.mdAll),
      ),

      inputDecorationTheme: InputDecorationTheme(
        // Filled rather than outlined: a filled field reads as somewhere to
        // type even at a glance, which matters more than elegance when the
        // user is entering a number in a hurry.
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Insets.lg,
          vertical: Insets.md,
        ),
        border: OutlineInputBorder(
          borderRadius: Corners.mdAll,
          borderSide: BorderSide(
            color: scheme.outlineVariant,
            width: Sizes.border,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: Corners.mdAll,
          borderSide: BorderSide(
            color: scheme.outlineVariant,
            width: Sizes.border,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: Corners.mdAll,
          borderSide: BorderSide(color: scheme.primary, width: 1),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: Corners.mdAll,
          borderSide: BorderSide(color: scheme.error, width: Sizes.border),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: Corners.mdAll,
          borderSide: BorderSide(color: scheme.error, width: 1),
        ),
        labelStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        errorStyle: text.bodySmall?.copyWith(color: scheme.error),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, Sizes.touchTarget),
          padding: const EdgeInsets.symmetric(horizontal: Insets.xl),
          shape: const RoundedRectangleBorder(borderRadius: Corners.mdAll),
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, Sizes.touchTarget),
          padding: const EdgeInsets.symmetric(horizontal: Insets.lg),
          shape: const RoundedRectangleBorder(borderRadius: Corners.mdAll),
          side: BorderSide(color: scheme.outline, width: Sizes.border),
          textStyle: text.labelLarge,
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, Sizes.touchTarget),
          shape: const RoundedRectangleBorder(borderRadius: Corners.mdAll),
          textStyle: text.labelLarge,
        ),
      ),

      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(Sizes.touchTarget, Sizes.touchTarget),
        ),
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(0, Sizes.touchTarget),
          shape: const RoundedRectangleBorder(borderRadius: Corners.mdAll),
          textStyle: text.labelLarge,
        ),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: Elevations.raised,
        focusElevation: Elevations.raised,
        hoverElevation: Elevations.raised,
        highlightElevation: Elevations.overlay,
        extendedTextStyle: text.labelLarge?.copyWith(
          fontWeight: FontWeight.bold,
        ),
        shape: const RoundedRectangleBorder(borderRadius: Corners.lgAll),
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: Elevations.flat,
        height: 68,
        labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
        indicatorShape: const RoundedRectangleBorder(
          borderRadius: Corners.mdAll,
        ),
      ),

      drawerTheme: DrawerThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: Elevations.overlay,
        shape: const RoundedRectangleBorder(
          // Rounded on the leading edge only. Which physical side that is
          // follows the layout direction, so this is correct in Arabic without
          // being special-cased.
          borderRadius: BorderRadiusDirectional.horizontal(
            start: Radius.circular(Corners.xl),
          ),
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: Elevations.overlay,
        modalElevation: Elevations.overlay,
        showDragHandle: true,
        dragHandleColor: scheme.outlineVariant,
        shape: const RoundedRectangleBorder(borderRadius: Corners.xlTop),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: Elevations.overlay,
        shape: const RoundedRectangleBorder(borderRadius: Corners.xxlAll),
        titleTextStyle: text.headlineSmall?.copyWith(color: scheme.onSurface),
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: Elevations.overlay,
        shape: const RoundedRectangleBorder(borderRadius: Corners.mdAll),
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        insetPadding: const EdgeInsets.all(Insets.md),
      ),

      chipTheme: ChipThemeData(
        labelStyle: text.labelMedium,
        side: BorderSide(color: scheme.outlineVariant, width: Sizes.border),
        shape: const RoundedRectangleBorder(borderRadius: Corners.smAll),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
      ),

      tooltipTheme: TooltipThemeData(
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: Corners.smAll,
        ),
      ),
    );
  }

  /// Retunes the Material text scale for Arabic.
  ///
  /// Two changes, both of which matter more for this script than they would
  /// for Latin:
  ///
  /// **Line height.** Material's defaults are set for Roboto. Naskh sits on a
  /// deeper body with taller ascenders, and it carries diacritics *above and
  /// below* the line -- at Roboto's spacing those collide with the line above,
  /// or get clipped outright.
  ///
  /// **Letter spacing forced to zero.** Arabic is cursive: letters within a
  /// word are joined. Positive tracking pulls those joins apart and the word
  /// stops looking like one word. Material puts spacing on labels and body
  /// text by default, so this has to be undone rather than simply not added.
  static TextTheme _arabicTextTheme(TextTheme base) {
    TextStyle? tune(TextStyle? style, double height) => style == null
        ? null
        : withWeight(
            style.copyWith(height: height, letterSpacing: 0),
            style.fontWeight ?? FontWeight.w400,
          );

    return base.copyWith(
      // Large type needs proportionally less leading; at display sizes the
      // gap is already generous in absolute terms.
      displayLarge: tune(base.displayLarge, 1.3),
      displayMedium: tune(base.displayMedium, 1.3),
      displaySmall: tune(base.displaySmall, 1.35),

      headlineLarge: tune(base.headlineLarge, 1.4),
      headlineMedium: tune(base.headlineMedium, 1.4),
      headlineSmall: tune(base.headlineSmall, 1.45),

      titleLarge: tune(base.titleLarge, 1.45),
      titleMedium: tune(base.titleMedium, 1.5),
      titleSmall: tune(base.titleSmall, 1.5),

      // Running text, where the diacritic collision actually bites.
      bodyLarge: tune(base.bodyLarge, 1.7),
      bodyMedium: tune(base.bodyMedium, 1.7),
      bodySmall: tune(base.bodySmall, 1.6),

      labelLarge: tune(base.labelLarge, 1.45),
      labelMedium: tune(base.labelMedium, 1.4),
      labelSmall: tune(base.labelSmall, 1.4),
    );
  }

  /// Sets a weight on a style so that [fontFamily] actually renders it.
  ///
  /// Quicksand ships as a single variable file with a `wght` axis. Flutter's
  /// `fontWeight` alone does not drive that axis — it picks the nearest *file*,
  /// and there is only one, so every weight would come out at 400 (or be
  /// faked). [FontVariation] is what moves the axis, and both are set so the
  /// fallback Arabic face, which is not variable, still gets its own weight.
  static TextStyle withWeight(TextStyle style, FontWeight weight) =>
      style.copyWith(
        fontWeight: weight,
        fontVariations: [FontVariation('wght', weight.value.toDouble())],
      );

  /// Turns any style into one fit for a monetary figure.
  ///
  /// Tabular figures give every digit the same advance width, so a column of
  /// amounts lines up on the decimal instead of ragging by a pixel per `1`.
  /// In a list of balances that is the difference between a column that can be
  /// scanned and one that has to be read.
  ///
  /// [FontFeature.slashedZero] keeps ٠/0 from being mistaken for a letter in
  /// the Latin-digit rendering.
  static TextStyle money(TextStyle style) => withWeight(
    style.copyWith(
      fontFeatures: const [
        FontFeature.tabularFigures(),
        FontFeature.slashedZero(),
      ],
    ),
    // A figure is the thing being read; it outranks its own label.
    FontWeight.bold,
  );
}
