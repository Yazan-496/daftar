import 'package:flutter/material.dart';

/// A person's initial in a colour derived from their name.
///
/// Deterministic: the same name always produces the same colour, so an account
/// looks identical in the ledger and on its own page, and the list becomes
/// scannable by shape before it is read.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.name,
    this.size = 50,
    this.colorValue,
  });

  final String name;
  final double size;

  /// A colour the user chose for this account, as ARGB. Null keeps the one the
  /// name produces.
  final int? colorValue;

  /// Hues, in degrees, right round the wheel.
  ///
  /// This used to stay inside the app's own green-to-blue quadrant, on the
  /// argument that a full palette would look like confetti. In a ledger of any
  /// length it looked like one colour instead: ten shades of teal is not ten
  /// colours, and the whole point of a coloured disc is to tell أحمد from
  /// أحمد at a glance.
  ///
  /// What keeps them a family is not the hue but everything else — saturation
  /// and lightness are held constant across the set (below), so these read as
  /// one palette rather than as whatever colours happened to be available.
  ///
  /// Scattered rather than ascending, so two accounts that hash next to each
  /// other do not land on neighbouring shades.
  static const _hues = <double>[
    4, // red
    142, // moss
    262, // violet
    38, // amber
    196, // cyan
    330, // rose
    100, // olive
    286, // purple
    24, // orange
    168, // teal
    308, // magenta
    62, // citron
    214, // blue
    350, // crimson
    122, // green
    240, // indigo
    80, // lime
    182, // sea
  ];

  /// White text needs the disc dark on a light surface; on a dark surface the
  /// same colours would sit too close to the background to read as discs at
  /// all, so they lift and desaturate slightly.
  static const _lightSaturation = 0.52;
  static const _lightLightness = 0.31;
  static const _darkSaturation = 0.42;
  static const _darkLightness = 0.40;

  String get _initial {
    final trimmed = name.trim();
    return trimmed.isEmpty ? '؟' : trimmed.characters.first;
  }

  double get _hue {
    var hash = 0;
    for (final unit in name.trim().codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return _hues[hash % _hues.length];
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final chosen = colorValue == null
        ? null
        : HSLColor.fromColor(Color(colorValue!));
    final hue = chosen?.hue ?? _hue;
    // The strength the user picked is kept; only the lightness is the app's to
    // decide. Otherwise a pale pick would carry white lettering it cannot hold,
    // and a dark one would vanish into the dark theme — the picker offers the
    // colour, the palette guarantees it can be read.
    final saturation =
        chosen?.saturation ?? (dark ? _darkSaturation : _lightSaturation);

    final base = HSLColor.fromAHSL(
      1,
      hue,
      saturation,
      dark ? _darkLightness : _lightLightness,
    ).toColor();
    // A shade lighter, rotated a few degrees warmer. Gives the disc a little
    // depth without becoming a decorated button.
    final top = HSLColor.fromAHSL(
      1,
      (hue - 10) % 360,
      saturation,
      (dark ? _darkLightness : _lightLightness) + 0.09,
    ).toColor();

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [top, base],
        ),
      ),
      child: Text(
        _initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.44,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
