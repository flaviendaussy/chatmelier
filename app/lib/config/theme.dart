import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  static const primaryColor = Color(0xFF8B1E3F);
  static const secondaryColor = Color(0xFFC9A84C);
  static const surfaceColor = Color(0xFFFAF7F2);
  static const backgroundColor = Color(0xFFF5F0E8);

  static ThemeData get lightTheme {
    final baseColorScheme = ColorScheme.fromSeed(
      seedColor: primaryColor,
      primary: primaryColor,
      onPrimary: Colors.white,
      secondary: secondaryColor,
      surface: surfaceColor,
    );

    return ThemeData(
      colorScheme: baseColorScheme,
      textTheme: TextTheme(
        displayLarge: GoogleFonts.playfairDisplay(),
        bodyLarge: GoogleFonts.inter(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          // Désactivé (occupé, ou pas encore prêt) : un bordeaux pâli, texte et anneau blancs lisibles — le gris
          // clair par défaut rendait l'anneau blanc invisible en thème clair (03/12).
          disabledBackgroundColor: primaryColor.withValues(alpha: 0.45),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.9),
          elevation: 2,
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      useMaterial3: true,
    );
  }

  static ThemeData get darkTheme {
    const darkPrimary = Color(0xFF9E2A2B);
    // Le bordeaux d'un bouton plein ne se lit pas en texte sur fond sombre (2,5 de contraste, il en faut 4,5) : les liens,
    // les boutons à contour et l'onglet choisi s'écrivent dans sa version claire, celle d'`accentLisible` (24/12).
    const accentEcrit = Color(0xFFE18E8F);
    final baseColorScheme = ColorScheme.fromSeed(
      brightness: Brightness.dark,
      seedColor: darkPrimary,
      primary: darkPrimary,
      onPrimary: Colors.white,
      secondary: secondaryColor,
    );

    return ThemeData(
      colorScheme: baseColorScheme,
      textTheme: TextTheme(
        displayLarge: GoogleFonts.playfairDisplay(),
        bodyLarge: GoogleFonts.inter(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: darkPrimary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: darkPrimary.withValues(alpha: 0.45),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.9),
          elevation: 2,
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: accentEcrit)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: accentEcrit)),
      tabBarTheme: const TabBarThemeData(labelColor: accentEcrit, indicatorColor: accentEcrit),
      useMaterial3: true,
    );
  }
}
