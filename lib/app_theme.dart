import 'package:flutter/material.dart';

/// Bảng màu "sổ giấy": nền giấy ấm, mực xanh đen, đỏ mực.
/// Font nhúng trong assets/fonts (workflow tự tải khi build).
const kFontBody = 'BeVietnamPro';
const kFontSerif = 'Newsreader';
const kFontMono = 'IBMPlexMono';
const kPaper = Color(0xFFF2ECDF);
const kPaperCard = Color(0xFFFFFCF5);
const kInk = Color(0xFF1F2933);
const kInkSoft = Color(0xFF4A5560);
const kInkFaint = Color(0xFF7A7468);
const kRule = Color(0xFFC9C0AE);
const kRuleSoft = Color(0xFFDDD4C2);
const kBrand = Color(0xFFE8590C); // cam logo: nền thanh tiêu đề, chữ lớn
/// Cam đậm hơn một chút: chữ nhỏ trên nền giấy và nút (tương phản ≥ 4,5:1).
const kRedInk = Color(0xFFB8470A);
const kRedDark = Color(0xFF8A3304);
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
    fontFamily: kFontBody,
    colorScheme: scheme,
    scaffoldBackgroundColor: kPaper,
    dividerColor: kRuleSoft,
    appBarTheme: const AppBarTheme(
      backgroundColor: kBrand,
      foregroundColor: kCream,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: kFontSerif, fontSize: 22, fontWeight: FontWeight.w500, color: kCream),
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
