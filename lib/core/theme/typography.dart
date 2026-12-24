import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Tests turn this off so no font loading happens asynchronously.
bool useBundledFigtree = true;

TextTheme buildTextTheme(TextTheme base) {
  final t = useBundledFigtree ? GoogleFonts.figtreeTextTheme(base) : base;
  TextStyle? w(TextStyle? s, FontWeight weight, [double? ls]) =>
      s?.copyWith(fontWeight: weight, letterSpacing: ls ?? s.letterSpacing);
  return t.copyWith(
    displaySmall: w(t.displaySmall, FontWeight.w800, -0.5),
    headlineLarge: w(t.headlineLarge, FontWeight.w800, -0.5),
    headlineMedium: w(t.headlineMedium, FontWeight.w800, -0.25),
    headlineSmall: w(t.headlineSmall, FontWeight.w700, 0),
    titleLarge: w(t.titleLarge, FontWeight.w700, 0),
    titleMedium: w(t.titleMedium, FontWeight.w600),
    titleSmall: w(t.titleSmall, FontWeight.w600),
    labelLarge: w(t.labelLarge, FontWeight.w600),
    labelMedium: w(t.labelMedium, FontWeight.w600),
    labelSmall: w(t.labelSmall, FontWeight.w600),
  );
}

/// Use for elapsed/remaining times and durations.
const tabular = [FontFeature.tabularFigures()];
