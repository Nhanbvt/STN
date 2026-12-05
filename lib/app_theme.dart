import 'package:flutter/material.dart';

/// Bảng màu "sổ giấy": nền giấy ấm, mực xanh đen, đỏ mực.
const kPaper = Color(0xFFF2ECDF);
const kPaperCard = Color(0xFFFFFCF5);
const kInk = Color(0xFF1F2933);
const kInkSoft = Color(0xFF4A5560);
const kInkFaint = Color(0xFF7A7468);
const kRule = Color(0xFFC9C0AE);
const kRuleSoft = Color(0xFFDDD4C2);
const kRedInk = Color(0xFFE8590C);
const kRedDark = Color(0xFFA63D05);
const kCream = Color(0xFFFFF8F0);

ThemeData buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: kRedInk,
    onPrimary: kCream,
    secondary: kInk,
    onSecondary: kCream,
    surface: kPaperCard,
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: kPaperCard,
    surfaceContainerLow: kPaperCard,
    surfaceContainer: kPaperCard,
    surfaceContainerHigh: kPaperCard,
    surfaceContainerHighest: Color(0xFFEBE3D2),
    outline: kRule,
    outlineVariant: kRuleSoft,
    onSurface: kInk,
    error: kRedInk,
  );
  final shape4 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(4));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kPaper,
    dividerColor: kRuleSoft,
    appBarTheme: const AppBarTheme(
      backgroundColor: kRedInk,
      foregroundColor: kCream,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: kRedInk, foregroundColor: kCream, minimumSize: const Size(64, 48), shape: shape4)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(
      backgroundColor: kRedInk, foregroundColor: kCream, minimumSize: const Size(64, 48), shape: shape4, elevation: 0)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: kRedInk, side: const BorderSide(color: kRedInk), minimumSize: const Size(64, 48), shape: shape4)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: kRedInk, shape: shape4)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: kPaperCard,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: kRule)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: kRule)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: kRedInk, width: 1.6)),
    ),
    snackBarTheme: SnackBarThemeData(backgroundColor: kInk, contentTextStyle: const TextStyle(color: kCream), shape: shape4, behavior: SnackBarBehavior.floating),
    popupMenuTheme: PopupMenuThemeData(color: kPaperCard, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: const BorderSide(color: kRule))),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: kRedInk),
  );
}

/// Viền thẻ kiểu sổ giấy (dùng chung cho mọi Card).
const kCardShape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(6)), side: BorderSide(color: Color(0xFFD9CFBB)));
