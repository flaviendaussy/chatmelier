import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/shared/widgets/google_search_suggestions_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GoogleSearchSuggestionsBar', () {
    test('extraireRequetes filtre les valeurs vides et invalides', () {
      expect(GoogleSearchSuggestionsBar.extraireRequetes(null), isEmpty);
      expect(GoogleSearchSuggestionsBar.extraireRequetes({'requetes': []}), isEmpty);
      expect(
        GoogleSearchSuggestionsBar.extraireRequetes({
          'requetes': ['Château Margaux 2015 apogée', '  ', 42, 'Margaux 2015'],
        }),
        ['Château Margaux 2015 apogée', 'Margaux 2015'],
      );
    });

    testWidgets('affiche les puces de suggestion Google quand présentes et rien sinon', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                GoogleSearchSuggestionsBar(suggestionsGoogle: null),
                GoogleSearchSuggestionsBar(
                  suggestionsGoogle: {
                    'requetes': ['Château Margaux 2015 drinking window', 'Margaux 2015 garde'],
                  },
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Rechercher sur Google'), findsOneWidget);
      expect(find.text('Château Margaux 2015 drinking window'), findsOneWidget);
      expect(find.text('Margaux 2015 garde'), findsOneWidget);
    });
  });

  group('Wine.ficheDomaineUrl (Lot C)', () {
    test('accepte uniquement une URL HTTPS publique et extrait l\'hôte lisible', () {
      const ok = Wine(
        id: '1',
        name: 'Bandol Rouge',
        type: 'red',
        country: 'France',
        region: 'Provence',
        liensExternes: {
          'fiche_domaine': {'url': 'https://www.pibarnon.com/vins/rouge', 'verifiee_le': '2026-12-13'},
        },
      );
      expect(ok.ficheDomaineUrl, 'https://www.pibarnon.com/vins/rouge');
      expect(ok.ficheDomaineHote, 'pibarnon.com');

      const httpNonSur = Wine(
        id: '2',
        name: 'Test',
        type: 'red',
        country: 'France',
        region: 'Provence',
        liensExternes: {
          'fiche_domaine': {'url': 'http://exemple.fr/'},
        },
      );
      expect(httpNonSur.ficheDomaineUrl, isNull);
      expect(httpNonSur.ficheDomaineHote, isNull);
    });
  });
}
