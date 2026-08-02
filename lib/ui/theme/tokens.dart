/// The dimensional half of the design system: how far apart things sit, how
/// round they are, and how big they have to be to hit with a thumb.
///
/// Screens should reach for these rather than writing bare numbers. A literal
/// `16` in one file and `14` in another is how a layout stops looking designed
/// and starts looking assembled -- and there is no way to retune the whole app
/// later if the values are scattered across twenty widgets.
library;

import 'package:flutter/widgets.dart';

/// Spacing scale, in logical pixels.
///
/// A 4pt grid: every value is a multiple of 4, so anything laid out with these
/// aligns to the same rhythm no matter which screen built it. Use the smallest
/// step that reads correctly; reaching for [xxl] inside a list row usually
/// means the row wants restructuring, not more air.
abstract final class Insets {
  /// Hairline separation -- a label from the number directly beneath it.
  static const xs = 4.0;

  /// Related items inside one group, such as an icon and its text.
  static const sm = 8.0;

  /// Between fields in a form.
  static const md = 12.0;

  /// The default screen margin, and the gap between distinct blocks.
  static const lg = 16.0;

  /// Between sections that are not related to each other.
  static const xl = 24.0;

  /// Around an empty state, where the content should feel deliberately alone.
  static const xxl = 32.0;

  /// The gap between two rows in a list.
  ///
  /// The gap, not the padding: a row applies half of it above and half below,
  /// so adjacent rows sit exactly this far apart.
  static const row = 5.0;
  static const rowHalf = row / 2;

  /// Screen edge padding, as an [EdgeInsets] for convenience.
  static const screen = EdgeInsets.all(lg);

  /// Padding inside a card or panel.
  static const card = EdgeInsets.all(md);
}

/// Corner radii, in logical pixels.
///
/// Bigger surfaces take bigger radii. A 20pt corner on a chip looks like a
/// mistake; the same corner on a bottom sheet reads as intentional. The scale
/// is deliberately short so that a screen cannot drift into using six subtly
/// different roundings.
abstract final class Corners {
  /// Chips and small tinted blocks — the only radius under the 15–20 band,
  /// because a 15pt corner on a 22pt chip is a circle.
  static const sm = 10.0;

  /// Inputs and buttons.
  static const md = 15.0;

  /// Cards and rows.
  static const lg = 18.0;

  /// Bottom sheets and the totals panel.
  static const xl = 20.0;

  /// Dialogs, which sit above everything and want the softest edge.
  static const xxl = 24.0;

  static const smAll = BorderRadius.all(Radius.circular(sm));
  static const mdAll = BorderRadius.all(Radius.circular(md));
  static const lgAll = BorderRadius.all(Radius.circular(lg));
  static const xlAll = BorderRadius.all(Radius.circular(xl));
  static const xxlAll = BorderRadius.all(Radius.circular(xxl));

  /// Top-only rounding, for a panel that rises from the bottom edge.
  static const xlTop = BorderRadius.vertical(top: Radius.circular(xl));
}

/// Fixed sizes that are not spacing and not type.
abstract final class Sizes {
  /// Minimum hit target.
  ///
  /// Above the 48dp Android floor rather than at it. The people using this app
  /// are often working one-handed behind a counter, and a mis-tap on a ledger
  /// costs more than a mis-tap in most apps -- it either loses a number or
  /// files it against the wrong person.
  static const touchTarget = 48.0;

  /// Icon inside a list row or a button.
  static const icon = 20.0;

  /// Icon in an app bar or an action.
  static const iconLarge = 24.0;

  /// Icon carrying an empty state, where it is the only thing on screen.
  static const iconEmptyState = 64.0;

  /// The grab handle on the totals panel.
  static const handleWidth = 40.0;
  static const handleHeight = 4.0;

  /// A hairline. Not zero, and not 1.0 -- on a 3x screen this lands on a
  /// physical pixel instead of being anti-aliased into a smudge.
  static const hairline = 1.0;

  /// The line around a card, a field or a row.
  ///
  /// Half a logical pixel, the iOS separator weight: at 1.0 a screen of
  /// outlined rows reads as a grid drawn on the page, which is a heavier
  /// statement than "these are separate things".
  static const border = 0.5;
}

/// Elevation steps.
///
/// Material 3 leans on tinted surfaces rather than shadows, so these stay low.
/// Elevation here means "how far above the page is this", not "how important
/// is this" -- importance is colour and type's job.
abstract final class Elevations {
  /// Flush with the page. Cards default to this, outlined instead of raised.
  static const flat = 0.0;

  /// Lifted just enough to read as a separate surface.
  static const low = 1.0;

  /// An app bar once content has scrolled beneath it.
  static const raised = 3.0;

  /// A panel or sheet overlapping the page.
  static const overlay = 8.0;
}
