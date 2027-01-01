import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/langue.dart';
import '../domain/empreinte_etiquette.dart';
import '../domain/rayon_scanne.dart';

/// Article retenu dans le panier de courses d'une session Rayon.
class ArticlePanierRayon {
  final String id;
  final BouteilleEnRayon bouteille;
  final int quantite;
  final String? nomMagasin;
  final DateTime ajouteLe;

  const ArticlePanierRayon({
    required this.id,
    required this.bouteille,
    this.quantite = 1,
    this.nomMagasin,
    required this.ajouteLe,
  });

  /// Aux pence douteux, le prix affiché est à la livre près : le total additionne ce qui est affiché.
  double get prix => switch (bouteille.vin.bottlePrice) {
        final p? => bouteille.prixApproche ? p.roundToDouble() : p,
        _ => 0,
      };
  double get sousTotal => prix * quantite;

  ArticlePanierRayon copyWith({
    BouteilleEnRayon? bouteille,
    int? quantite,
    String? nomMagasin,
  }) =>
      ArticlePanierRayon(
        id: id,
        bouteille: bouteille ?? this.bouteille,
        quantite: quantite ?? this.quantite,
        nomMagasin: nomMagasin ?? this.nomMagasin,
        ajouteLe: ajouteLe,
      );
}

/// Panier léger de session (partagé entre Photo, AR, Meuble Virtuel et Fiche Bouteille) :
/// cumule les bouteilles choisies « Je prends », calcule le total en direct, génère un texte
/// de partage express et permet l'ajout groupé en cave en 1 tap.
class PanierRayonNotifier extends StateNotifier<List<ArticlePanierRayon>> {
  PanierRayonNotifier() : super(const []);

  static String cleArticle(BouteilleEnRayon b) {
    if ((b.cleVin ?? '').trim().length >= 3) return b.cleVin!.trim();
    return EmpreinteEtiquette.cleVin(
      nom: b.vin.name,
      producteur: b.vin.producer,
      millesime: b.vin.vintage,
      typeVin: b.vin.wineType,
    );
  }

  void ajouter(BouteilleEnRayon b, {String? nomMagasin}) {
    final cle = cleArticle(b);
    final idx = state.indexWhere((a) => a.id == cle);
    if (idx >= 0) {
      final existant = state[idx];
      final misAJour = existant.copyWith(
        quantite: (existant.quantite + 1).clamp(1, 99),
        bouteille: b.vin.bottlePrice != null ? b : existant.bouteille,
        nomMagasin: (nomMagasin ?? '').trim().isNotEmpty ? nomMagasin!.trim() : existant.nomMagasin,
      );
      state = [
        for (var i = 0; i < state.length; i++)
          if (i == idx) misAJour else state[i],
      ];
      return;
    }
    state = [
      ...state,
      ArticlePanierRayon(
        id: cle,
        bouteille: b,
        quantite: 1,
        nomMagasin: (nomMagasin ?? '').trim().isNotEmpty ? nomMagasin!.trim() : null,
        ajouteLe: DateTime.now(),
      ),
    ];
  }

  void retirer(String id) {
    state = [for (final a in state) if (a.id != id) a];
  }

  void changerQuantite(String id, int delta) {
    final out = <ArticlePanierRayon>[];
    for (final a in state) {
      if (a.id != id) {
        out.add(a);
      } else {
        final q = a.quantite + delta;
        if (q > 0) out.add(a.copyWith(quantite: q.clamp(1, 99)));
      }
    }
    state = out;
  }

  void vider() => state = const [];

  bool contient(BouteilleEnRayon b) {
    final cle = cleArticle(b);
    return state.any((a) => a.id == cle);
  }

  int get totalBouteilles => state.fold<int>(0, (s, a) => s + a.quantite);

  double get totalPrix => state.fold<double>(0.0, (s, a) => s + a.sousTotal);

  bool get aDesPrix => state.any((a) => (a.bouteille.vin.bottlePrice ?? 0) > 0);

  /// Un des prix est approché : le total l'est aussi.
  bool get totalApproche => state.any((a) => a.bouteille.prixApproche && a.prix > 0);

  String get devisePrincipale {
    for (final a in state) {
      final d = a.bouteille.vin.devise;
      if (d != null && d.trim().isNotEmpty) return d.trim().toUpperCase();
    }
    return 'EUR';
  }

  String symboleDevise([String? code]) => switch ((code ?? devisePrincipale).toUpperCase()) {
        'GBP' => '£',
        'USD' => '\$',
        'CHF' => 'CHF',
        _ => '€',
      };

  String formaterMontant(double montant, [String? code, bool approche = false]) {
    final sym = symboleDevise(code), env = approche ? '~' : '';
    final str = montant == montant.roundToDouble() ? '${montant.round()}' : montant.toStringAsFixed(2);
    if (sym == '£' || sym == '\$') return '$env$sym$str';
    return '$env$str $sym';
  }

  String textePartage({required bool isFr}) {
    final entete = trSi(isFr, 'Ma sélection en rayon :', 'My shelf selection:');
    final lignes = <String>[entete];
    for (final a in state) {
      final v = a.bouteille.vin;
      final titre = '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}';
      final prod = v.producer.trim().isNotEmpty && !v.name.toLowerCase().contains(v.producer.trim().toLowerCase())
          ? ' — ${v.producer.trim()}'
          : '';
      final prixStr = (v.bottlePrice ?? 0) > 0 ? ' (${formaterMontant(a.sousTotal, v.devise, a.bouteille.prixApproche)})' : '';
      lignes.add('• ${a.quantite}× $titre$prod$prixStr');
    }
    if (aDesPrix) {
      lignes.add('');
      lignes.add('${trSi(isFr, 'Total estimé', 'Estimated total')} : ${formaterMontant(totalPrix, null, totalApproche)}');
    }
    return lignes.join('\n');
  }
}

final panierRayonProvider =
    StateNotifierProvider<PanierRayonNotifier, List<ArticlePanierRayon>>((_) => PanierRayonNotifier());
