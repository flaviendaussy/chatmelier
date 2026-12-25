import 'package:flutter/material.dart';

class WineTypeBadge extends StatelessWidget {
  final String type;
  const WineTypeBadge({super.key, required this.type});

  static Color getColor(String type) {
    switch (type.toLowerCase().trim()) {
      case 'red':
      case 'rouge':
        return const Color(0xFF8B1A2B); // Burgundy Red
      case 'white':
      case 'blanc':
        return const Color(0xFFC2A649); // White Wine Gold
      case 'rosé':
      case 'rose':
        return const Color(0xFFE8A0BF); // Rose Pink
      case 'sparkling':
      case 'bulles':
      case 'champagne':
      case 'effervescent':
        return const Color(0xFFD4AF37); // Champagne Gold
      case 'dessert':
      case 'moelleux':
      case 'liquoreux':
        return const Color(0xFFE5A65D); // Sweet Amber
      case 'orange':
        return const Color(0xFFE67E22); // Orange
      case 'fortified':
      case 'muté':
      case 'porto':
      case 'xérès':
        return const Color(0xFF78281F); // Fortified
      case 'whisky':
      case 'whiskey':
      case 'bourbon':
      case 'scotch':
        return const Color(0xFFC67D28); // Amber Oak
      case 'rum':
      case 'rhum':
        return const Color(0xFFB85D19); // Golden Rum
      case 'gin':
        return const Color(0xFF167D7F); // Botanical Teal
      case 'vodka':
        return const Color(0xFF4A90E2); // Crystal Ice Blue
      case 'tequila':
        return const Color(0xFF2E7D32); // Agave Green
      case 'mezcal':
        return const Color(0xFF388E3C); // Smoky Mezcal Green
      case 'cognac':
      case 'armagnac':
      case 'brandy':
        return const Color(0xFF8D4004); // Cognac Copper
      case 'liqueur':
      case 'amaretto':
      case 'triple_sec':
      case 'benedictine':
      case 'bénédictine':
      case 'chartreuse':
        return const Color(0xFF9C27B0); // Velvet Purple
      case 'campari':
      case 'bitter':
        return const Color(0xFFD32F2F); // Bitter Ruby Red
      case 'aperol':
      case 'aperitif':
        return const Color(0xFFFF5722); // Aperol Orange
      case 'vermouth':
        return const Color(0xFF880E4F); // Vermouth Rosso
      case 'spirit':
      case 'spiritueux':
        return const Color(0xFF5D4037); // Deep Spirit Brown
      case 'grappa':
      case 'eau_de_vie':
      case 'eau-de-vie':
      case 'marc':
        return const Color(0xFF6D4C41); // Distillate Bronze
      default:
        return Colors.grey.shade700;
    }
  }

  /// La même, pour une pastille posée sur la page : le rouge s'éteint sur fond sombre, et éclairci comme un texte
  /// il passerait pour du rosé.
  static Color pastille(BuildContext context, String type) {
    final c = getColor(type);
    return c == const Color(0xFF8B1A2B) && Theme.of(context).brightness == Brightness.dark ? const Color(0xFFD1345B) : c;
  }

  /// L'encre d'un texte posé sur [fond] : blanche sur un rouge, presque noire sur l'or des blancs et des bulles ou sur le
  /// rose, où le blanc ne se lisait pas (2 de contraste, il en faut 4,5).
  static Color encre(Color fond) => fond.computeLuminance() > 0.2 ? const Color(0xFF1E1A10) : Colors.white;

  static String getLabel(String type, [String? languageCode]) {
    final lang = (languageCode ?? 'en').toLowerCase();
    final t = type.toLowerCase().trim();

    if (lang == 'la') {
      switch (t) {
        case 'red':
        case 'rouge':
          return 'RUBRUM';
        case 'white':
        case 'blanc':
          return 'ALBUM';
        case 'rosé':
        case 'rose':
          return 'ROSEUM';
        case 'sparkling':
        case 'bulles':
        case 'champagne':
        case 'effervescent':
          return 'SPUMANS';
        case 'dessert':
        case 'moelleux':
        case 'liquoreux':
          return 'DULCE';
        case 'orange':
          return 'AURANTIUM';
        case 'fortified':
        case 'muté':
        case 'porto':
        case 'xérès':
          return 'FORTIFICATUM';
        case 'whisky':
        case 'whiskey':
        case 'bourbon':
        case 'scotch':
          return 'WHISKY';
        case 'rum':
        case 'rhum':
          return 'RHUM';
        case 'spirit':
        case 'spiritueux':
          return 'SPIRITUS';
        case 'aperol':
        case 'aperitif':
          return 'ANTECIBUM';
        default:
          return type.toUpperCase();
      }
    }

    if (lang == 'es') {
      switch (t) {
        case 'red':
        case 'rouge':
          return 'TINTO';
        case 'white':
        case 'blanc':
          return 'BLANCO';
        case 'rosé':
        case 'rose':
          return 'ROSADO';
        case 'sparkling':
        case 'bulles':
        case 'champagne':
        case 'effervescent':
          return 'ESPUMOSO';
        case 'dessert':
        case 'moelleux':
        case 'liquoreux':
          return 'DULCE';
        case 'orange':
          return 'NARANJA';
        case 'fortified':
        case 'muté':
        case 'porto':
        case 'xérès':
          return 'FORTIFICADO';
        case 'whisky':
        case 'whiskey':
          return 'WHISKY';
        case 'rum':
        case 'rhum':
          return 'RON';
        case 'spirit':
        case 'spiritueux':
          return 'ESPIRITUOSOS';
        case 'aperol':
        case 'aperitif':
          return 'APERITIVO';
        default:
          return type.toUpperCase();
      }
    }

    if (lang == 'it') {
      switch (t) {
        case 'red':
        case 'rouge':
          return 'ROSSO';
        case 'white':
        case 'blanc':
          return 'BIANCO';
        case 'rosé':
        case 'rose':
          return 'ROSATO';
        case 'sparkling':
        case 'bulles':
        case 'champagne':
        case 'effervescent':
          return 'SPUMANTE';
        case 'dessert':
        case 'moelleux':
        case 'liquoreux':
          return 'DOLCE';
        case 'orange':
          return 'ORANGE';
        case 'fortified':
        case 'muté':
        case 'porto':
        case 'xérès':
          return 'LIQUOROSO';
        case 'whisky':
        case 'whiskey':
          return 'WHISKY';
        case 'rum':
        case 'rhum':
          return 'RUM';
        case 'spirit':
        case 'spiritueux':
          return 'DISTILLATO';
        case 'aperol':
        case 'aperitif':
          return 'APERITIVO';
        default:
          return type.toUpperCase();
      }
    }

    if (lang == 'ca') {
      switch (t) {
        case 'red':
        case 'rouge':
          return 'NEGRE';
        case 'white':
        case 'blanc':
          return 'BLANC';
        case 'rosé':
        case 'rose':
          return 'ROSAT';
        case 'sparkling':
        case 'bulles':
        case 'champagne':
        case 'effervescent':
          return 'ESCUMÓS';
        case 'dessert':
        case 'moelleux':
        case 'liquoreux':
          return 'DOLÇ';
        case 'orange':
          return 'TARONJA';
        case 'fortified':
        case 'muté':
        case 'porto':
        case 'xérès':
          return 'FORTIFICAT';
        case 'whisky':
        case 'whiskey':
          return 'WHISKY';
        case 'rum':
        case 'rhum':
          return 'ROM';
        case 'spirit':
        case 'spiritueux':
          return 'DESTIL·LATS';
        case 'aperol':
        case 'aperitif':
          return 'APERITIU';
        default:
          return type.toUpperCase();
      }
    }

    final isEn = lang != 'fr';
    switch (t) {
      case 'red':
      case 'rouge':
        return isEn ? 'RED' : 'ROUGE';
      case 'white':
      case 'blanc':
        return isEn ? 'WHITE' : 'BLANC';
      case 'rosé':
      case 'rose':
        return isEn ? 'ROSÉ' : 'ROSÉ';
      case 'sparkling':
      case 'bulles':
      case 'champagne':
      case 'effervescent':
        return isEn ? 'SPARKLING' : 'BULLES';
      case 'dessert':
      case 'moelleux':
      case 'liquoreux':
        return isEn ? 'DESSERT' : 'MOELLEUX';
      case 'orange':
        return 'ORANGE';
      case 'fortified':
      case 'muté':
      case 'porto':
      case 'xérès':
        return isEn ? 'FORTIFIED' : 'FORTIFIÉ';
      case 'whisky':
      case 'whiskey':
      case 'bourbon':
      case 'scotch':
        return isEn ? 'WHISKEY' : 'WHISKY';
      case 'rum':
      case 'rhum':
        return isEn ? 'RUM' : 'RHUM';
      case 'gin':
        return 'GIN';
      case 'vodka':
        return 'VODKA';
      case 'tequila':
        return 'TEQUILA';
      case 'mezcal':
        return 'MEZCAL';
      case 'cognac':
      case 'armagnac':
      case 'brandy':
        return isEn ? 'COGNAC' : 'COGNAC';
      case 'liqueur':
      case 'amaretto':
      case 'triple_sec':
      case 'benedictine':
      case 'bénédictine':
      case 'chartreuse':
        return 'LIQUEUR';
      case 'campari':
      case 'bitter':
        return 'BITTER';
      case 'aperol':
      case 'aperitif':
        return isEn ? 'APERITIF' : 'APÉRITIF';
      case 'vermouth':
        return 'VERMOUTH';
      case 'spirit':
      case 'spiritueux':
        return isEn ? 'SPIRITS' : 'SPIRITUEUX';
      case 'grappa':
        return 'GRAPPA';
      case 'eau_de_vie':
      case 'eau-de-vie':
      case 'marc':
        return isEn ? 'EAU-DE-VIE' : 'EAU-DE-VIE';
      default:
        return type.toUpperCase();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final color = getColor(type);
    final label = getLabel(type, lang);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
      child: Text(
        label,
        style: TextStyle(color: encre(color), fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }
}
