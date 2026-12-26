import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../menu_scan/domain/food_pairing_engine.dart';
import '../../menu_scan/domain/menu_wine.dart';

/// Profil œnologique cible d'un plat (couleurs adaptées + 8 axes sensoriels idéaux).
class ProfilPlatCible {
  final String cle;
  final String libelleFr;
  final String libelleEn;

  /// Poids par couleur (`r`, `w`, `p`, `s`, `d`, `f`) dans `[0.0 .. 1.0]`.
  final Map<String, double> couleurs;

  /// Cible sensorielle `[tannins, acidity, body, fruit, oak, minerality, butteriness, sweetness]` sur `0..10`.
  final List<double> cible;

  final String raisonFr;
  final String raisonEn;
  final bool issuDeIa;

  const ProfilPlatCible({
    required this.cle,
    required this.libelleFr,
    required this.libelleEn,
    required this.couleurs,
    required this.cible,
    required this.raisonFr,
    required this.raisonEn,
    this.issuDeIa = false,
  });

  String libelle({required bool isFr}) => isFr ? libelleFr : (libelleEn.isNotEmpty ? libelleEn : libelleFr);
  String raison({required bool isFr}) => isFr ? raisonFr : (raisonEn.isNotEmpty ? raisonEn : raisonFr);

  factory ProfilPlatCible.fromJson(Map<String, dynamic> j, {bool issuDeIa = false}) {
    final cMap = <String, double>{};
    final rawC = j['couleurs'] ?? j['w'];
    if (rawC is Map) {
      for (final e in rawC.entries) {
        final v = (e.value as num?)?.toDouble();
        if (v != null) cMap[_codeCouleur(e.key.toString())] = v.clamp(0.0, 1.0);
      }
    }
    final cible = <double>[];
    final rawM = j['cible'] ?? j['m'];
    if (rawM is List && rawM.length >= 8) {
      for (var i = 0; i < 8; i++) {
        cible.add(((rawM[i] as num?)?.toDouble() ?? 5.0).clamp(0.0, 10.0));
      }
    } else if (rawM is Map) {
      const cles = ['tannins', 'acidity', 'body', 'fruit', 'oak', 'minerality', 'butteriness', 'sweetness'];
      for (final k in cles) {
        cible.add(((rawM[k] as num?)?.toDouble() ?? 5.0).clamp(0.0, 10.0));
      }
    } else {
      cible.addAll(const [3, 6, 6, 7, 3, 5, 3, 1]);
    }
    return ProfilPlatCible(
      cle: '${j['cle_plat'] ?? j['cle'] ?? ''}',
      libelleFr: '${j['libelle_fr'] ?? j['fr'] ?? ''}',
      libelleEn: '${j['libelle_en'] ?? j['en'] ?? ''}',
      couleurs: cMap,
      cible: cible,
      raisonFr: '${j['raison_fr'] ?? ''}',
      raisonEn: '${j['raison_en'] ?? ''}',
      issuDeIa: issuDeIa,
    );
  }

  static String _codeCouleur(String s) {
    final l = s.toLowerCase().trim();
    if (l == 'r' || l.startsWith('red') || l.startsWith('rouge')) return 'r';
    if (l == 'w' || l.startsWith('white') || l.startsWith('blanc')) return 'w';
    if (l == 'p' || l.startsWith('ros')) return 'p';
    if (l == 's' || l.startsWith('spark') || l.startsWith('bull') || l.startsWith('champ')) return 's';
    if (l == 'd' || l.startsWith('dess') || l.startsWith('sweet') || l.startsWith('doux')) return 'd';
    if (l == 'f' || l.startsWith('fort') || l.startsWith('mut')) return 'f';
    return 'w';
  }
}

class _EntreePlat {
  final String fr;
  final String en;
  final String normFr;
  final String normEn;
  final String arch;
  final int pop;

  const _EntreePlat({
    required this.fr,
    required this.en,
    required this.normFr,
    required this.normEn,
    required this.arch,
    required this.pop,
  });
}

class _ArchetypePlat {
  final Map<String, double> couleurs;
  final List<double> cible;
  final String raisonFr;
  final String raisonEn;

  const _ArchetypePlat({
    required this.couleurs,
    required this.cible,
    required this.raisonFr,
    required this.raisonEn,
  });
}

/// Moteur culinaire exhaustif (3 000+ plats dans `assets/data/accords_plats.json`, `+0 ko` DEX)
/// + analyseur compositionnel instantané + repli IA mis en cache dans `profils_plats_communautaires`.
class MoteurAccordsPlats {
  MoteurAccordsPlats._();

  static const String cheminAsset = 'assets/data/accords_plats.json';

  static Map<String, _ArchetypePlat> _archetypes = _archetypesNoyau;
  static List<_EntreePlat> _plats = _construireNoyau();
  static Map<String, _EntreePlat> _indexExact = _indexer(_plats);
  static bool _chargeComplet = false;
  static Future<void>? _chargementEnCours;

  /// Cache mémoire des profils résolus via Supabase / IA pendant la session.
  static final Map<String, ProfilPlatCible> _cacheDynamique = {};

  /// Charge paresseusement le dictionnaire complet (3 000+ plats) depuis `assets/data/accords_plats.json`.
  static Future<void> charger() {
    if (_chargeComplet) return Future.value();
    return _chargementEnCours ??= _chargerInterne();
  }

  static Future<void> _chargerInterne() async {
    try {
      final raw = await rootBundle.loadString(cheminAsset);
      chargerDepuisJson(raw);
    } catch (_) {
      // En essai unitaire isolé sans assets chargés : le noyau intégré couvre déjà les classiques.
    } finally {
      _chargementEnCours = null;
    }
  }

  /// Injecte un dictionnaire JSON (utilisé au chargement asset et dans les tests unitaires).
  static void chargerDepuisJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) return;
    final rawArch = decoded['arch'];
    final rawPlats = decoded['p'];
    if (rawArch is! Map || rawPlats is! List) return;

    final archMap = <String, _ArchetypePlat>{};
    for (final e in rawArch.entries) {
      final v = e.value;
      if (v is! Map) continue;
      final wMap = <String, double>{};
      if (v['w'] is Map) {
        for (final we in (v['w'] as Map).entries) {
          final n = (we.value as num?)?.toDouble();
          if (n != null) wMap[we.key.toString()] = n;
        }
      }
      final mList = <double>[];
      if (v['m'] is List) {
        for (final x in (v['m'] as List)) {
          mList.add(((x as num?)?.toDouble() ?? 5.0).clamp(0.0, 10.0));
        }
      }
      while (mList.length < 8) {
        mList.add(5.0);
      }
      archMap[e.key.toString()] = _ArchetypePlat(
        couleurs: wMap,
        cible: mList,
        raisonFr: '${v['fr'] ?? ''}',
        raisonEn: '${v['en'] ?? ''}',
      );
    }

    final liste = <_EntreePlat>[];
    for (final row in rawPlats) {
      if (row is! List || row.length < 3) continue;
      final fr = '${row[0]}'.trim();
      final en = '${row[1]}'.trim();
      final arch = '${row[2]}'.trim();
      final pop = row.length >= 4 && row[3] is num ? (row[3] as num).toInt() : 0;
      if (fr.isEmpty || !archMap.containsKey(arch)) continue;
      liste.add(_EntreePlat(
        fr: fr,
        en: en,
        normFr: normaliser(fr),
        normEn: en.isNotEmpty ? normaliser(en) : '',
        arch: arch,
        pop: pop,
      ));
    }
    if (liste.isNotEmpty) {
      _archetypes = archMap;
      _plats = liste;
      _indexExact = _indexer(liste);
      _chargeComplet = true;
    }
  }

  static int get nombreDePlats => _plats.length;

  static String normaliser(String s) => sansAccents(s)
      .toLowerCase()
      .replaceAll(RegExp(r"['’`]"), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  /// Enregistre un profil résolu (ex. depuis Supabase / IA) pour un accès synchrone instantané.
  static void memoriserProfil(String saisie, ProfilPlatCible profil) {
    final k = normaliser(saisie);
    if (k.isNotEmpty) _cacheDynamique[k] = profil;
    final kp = normaliser(profil.cle);
    if (kp.isNotEmpty) _cacheDynamique[kp] = profil;
  }

  /// Autocomplétion instantanée (< 2 ms) sur les 3 000+ plats du dictionnaire.
  static List<String> rechercherSuggestions(
    String requete, {
    required bool isFr,
    int limite = 10,
  }) {
    final q = normaliser(requete);
    if (q.isEmpty) {
      // Suggestions populaires par défaut, équilibrées (incluant Fondue savoyarde, Raclette, etc.).
      return isFr
          ? const [
              'Fondue savoyarde',
              'Raclette',
              'Côte de bœuf',
              'Poulet rôti',
              'Saumon grillé',
              'Blanquette de veau',
              'Sushi',
              'Plateau de fromages',
              'Pizza',
              'Tarte Tatin',
            ]
          : const [
              'Savoyard cheese fondue',
              'Raclette',
              'Ribeye steak',
              'Roast chicken',
              'Grilled salmon',
              'Veal blanquette',
              'Sushi',
              'Cheese board',
              'Pizza',
              'Tarte Tatin',
            ];
    }

    final mots = q.split(' ').where((m) => m.length >= 2).toList();
    final scores = <({String label, int score})>[];
    final vus = <String>{};

    for (final p in _plats) {
      final cible = isFr ? p.normFr : (p.normEn.isNotEmpty ? p.normEn : p.normFr);
      final alt = isFr ? p.normEn : p.normFr;
      var sc = 0;
      if (cible == q || (alt.isNotEmpty && alt == q)) {
        sc = 120 + p.pop * 10;
      } else if (cible.startsWith(q)) {
        sc = 95 + p.pop * 8 - (cible.length ~/ 6);
      } else if (alt.isNotEmpty && alt.startsWith(q)) {
        sc = 88 + p.pop * 8 - (alt.length ~/ 6);
      } else if (cible.contains(q) || (alt.isNotEmpty && alt.contains(q))) {
        sc = 70 + p.pop * 6 - (cible.length ~/ 8);
      } else if (mots.length >= 2 && mots.every((m) => cible.contains(m) || alt.contains(m))) {
        sc = 58 + p.pop * 4;
      }
      if (sc <= 0) continue;
      final label = isFr ? p.fr : (p.en.isNotEmpty ? p.en : p.fr);
      if (vus.add(label.toLowerCase())) {
        scores.add((label: label, score: sc));
      }
    }

    scores.sort((a, b) => b.score.compareTo(a.score));
    return [for (final s in scores.take(limite)) s.label];
  }

  /// Résout un plat localement (0 ms, 0 €) :
  /// 1. Cache dynamique (IA/Supabase) → 2. Dictionnaire exact (3 000+ plats) →
  /// 3. Correspondance par tokens + modificateurs compositionnels (crème, tomate, grillé, truffe, épicé…).
  static ProfilPlatCible? resoudreLocalement(String saisie) {
    final q = normaliser(saisie);
    if (q.isEmpty) return null;

    if (_cacheDynamique[q] case final dyn?) return dyn;

    // 1. Correspondance exacte
    final exact = _indexExact[q];
    if (exact != null) return _profilPourEntree(exact);

    // 2. Meilleure correspondance multi-mots / sous-chaîne sur le dictionnaire complet
    final mots = q.split(' ').where((m) => m.length >= 3 && !_motsVides.contains(m)).toList();
    _EntreePlat? meilleur;
    var meilleurScore = 0;

    for (final p in _plats) {
      final n1 = p.normFr;
      final n2 = p.normEn;
      if (n1.length >= 4 && q.contains(n1)) {
        final sc = 60 + n1.length + p.pop * 5;
        if (sc > meilleurScore) {
          meilleurScore = sc;
          meilleur = p;
        }
        continue;
      }
      if (n2.length >= 4 && q.contains(n2)) {
        final sc = 58 + n2.length + p.pop * 5;
        if (sc > meilleurScore) {
          meilleurScore = sc;
          meilleur = p;
        }
        continue;
      }
      if (mots.isNotEmpty) {
        var hits = 0;
        for (final m in mots) {
          if (n1.contains(m) || (n2.isNotEmpty && n2.contains(m))) hits++;
        }
        if (hits > 0) {
          final ratio = (hits * 100) ~/ mots.length;
          final sc = ratio ~/ 2 + hits * 12 + p.pop * 4 - (n1.length ~/ 10);
          if (hits == mots.length && sc > meilleurScore) {
            meilleurScore = sc;
            meilleur = p;
          } else if (ratio >= 50 && sc > meilleurScore && meilleurScore < 50) {
            meilleurScore = sc;
            meilleur = p;
          }
        }
      }
    }

    if (meilleur != null && meilleurScore >= 42) {
      return _appliquerModificateurs(_profilPourEntree(meilleur, libelleOverride: saisie.trim()), q);
    }

    // 3. Repli `FoodPairingEngine` historique
    final cat = FoodPairingEngine.categorieDuPlat(saisie);
    if (cat != null) {
      final archKey = switch (cat) {
        'viande' => 'viande_rouge_grillee',
        'poisson' => 'poisson_grille_mediterranee',
        'volaille' => 'volaille_rotie',
        'fromage' => 'fromage_pate_dure',
        'pates' => 'pates_tomate_pizza',
        'dessert' => 'dessert_fruits',
        _ => null,
      };
      if (archKey != null && _archetypes[archKey] != null) {
        final a = _archetypes[archKey]!;
        return _appliquerModificateurs(
          ProfilPlatCible(
            cle: q,
            libelleFr: saisie.trim(),
            libelleEn: saisie.trim(),
            couleurs: a.couleurs,
            cible: a.cible,
            raisonFr: a.raisonFr,
            raisonEn: a.raisonEn,
          ),
          q,
        );
      }
    }

    return null;
  }

  /// Résout un plat inconnu localement :
  /// 1. Vérifie d'abord le cache partagé Supabase `profils_plats_communautaires` (25 ms, 0 € IA) ;
  /// 2. Sinon appelle `taches-ia` (`tache: 'profil_plat'`), qui calcule et met en cache pour tous.
  static Future<ProfilPlatCible?> resoudreAvecRepliIa(
    String saisie, {
    SupabaseClient? client,
    FonctionsIa? ia,
    bool isFr = true,
  }) async {
    await charger();
    final local = resoudreLocalement(saisie);
    if (local != null) return local;

    final cle = normaliser(saisie);
    if (cle.length < 2) return null;

    // 1. Cache communautaire Supabase (lecture directe RLS authenticated, 0 € IA)
    if (client != null) {
      try {
        final row = await client
            .from('profils_plats_communautaires')
            .select('cle_plat, libelle_fr, libelle_en, couleurs, cible, raison_fr, raison_en')
            .eq('cle_plat', cle)
            .maybeSingle();
        if (row != null) {
          final p = ProfilPlatCible.fromJson(Map<String, dynamic>.from(row), issuDeIa: true);
          memoriserProfil(saisie, p);
          return p;
        }
      } catch (_) {}
    }

    // 2. Repli IA léger (`taches-ia`, tâche `profil_plat`)
    if (ia != null) {
      try {
        final rep = await ia.appeler('taches-ia', {
          'tache': 'profil_plat',
          'plat': saisie.trim(),
          if (isFr) 'langue': 'fr' else 'langue': 'en',
        });
        final r = rep.donnees?['resultat'];
        if (r is Map) {
          final p = ProfilPlatCible.fromJson(Map<String, dynamic>.from(r), issuDeIa: true);
          memoriserProfil(saisie, p);
          return p;
        }
      } catch (_) {}
    }

    return null;
  }

  /// Évalue l'accord d'un [MenuWine] avec un [ProfilPlatCible] (score `30..99` + explication claire).
  static ({double score, String raison}) evaluerVin(
    MenuWine vin,
    ProfilPlatCible profil, {
    required bool isFr,
  }) {
    final codeCouleur = _codeCouleurDe(vin);
    final poidsCouleur = profil.couleurs[codeCouleur] ?? 0.35;

    final m = vin.metrics;
    final v = [m.tannins, m.acidity, m.body, m.fruit, m.oak, m.minerality, m.butteriness, m.sweetness];
    // Pondération œnologique : tanins, acidité, corps et douceur pèsent le plus dans un accord.
    const poidsAxes = [1.5, 1.5, 1.3, 0.9, 0.9, 1.0, 0.7, 1.4];
    var errPonderee = 0.0;
    var sommePoids = 0.0;
    for (var i = 0; i < 8; i++) {
      final cible = i < profil.cible.length ? profil.cible[i] : 5.0;
      errPonderee += (v[i] - cible).abs() * poidsAxes[i];
      sommePoids += poidsAxes[i];
    }
    final distMoy = errPonderee / sommePoids; // 0..10
    final scoreSensoriel = (100.0 - distMoy * 11.5).clamp(35.0, 99.0);
    final scoreCouleur = 30.0 + poidsCouleur * 70.0;
    var finalScore = scoreCouleur * 0.58 + scoreSensoriel * 0.42;

    // Pénalité dure sur les conflits classiques (rouge tannique sur poisson cru / dessert sucré).
    if (poidsCouleur < 0.25 && finalScore > 58.0) {
      finalScore = 58.0;
    }

    final raisonBase = profil.raison(isFr: isFr);
    final raison = poidsCouleur >= 0.65
        ? raisonBase
        : (vin.isRed && (profil.couleurs['w'] ?? 0) >= 0.9
            ? trSi(isFr, 'Les tanins d\'un rouge risquent de durcir ce plat : un blanc frais sera plus juste.',
                'Red tannins may clash with this dish: a crisp white will fit better.')
            : trSi(isFr, 'Accord décalé : le style du vin répond moins bien à l\'intensité du plat.',
                'Off-balance match: this wine style fits less closely with the dish intensity.'));

    return (score: finalScore.clamp(30.0, 99.0), raison: raison);
  }

  static String _codeCouleurDe(MenuWine vin) {
    if (vin.isRed) return 'r';
    if (vin.isWhite) return 'w';
    if (vin.isRose) return 'p';
    if (vin.isSparkling) return 's';
    final l = vin.wineType.toLowerCase();
    if (l.contains('fort') || l.contains('porto') || l.contains('mut')) return 'f';
    if (l.contains('dess') || l.contains('sweet') || l.contains('doux') || vin.metrics.sweetness >= 5.5) return 'd';
    return 'w';
  }

  static ProfilPlatCible _profilPourEntree(_EntreePlat p, {String? libelleOverride}) {
    final a = _archetypes[p.arch] ?? _archetypesNoyau['volaille_rotie']!;
    return ProfilPlatCible(
      cle: p.normFr,
      libelleFr: libelleOverride ?? p.fr,
      libelleEn: libelleOverride ?? (p.en.isNotEmpty ? p.en : p.fr),
      couleurs: Map<String, double>.from(a.couleurs),
      cible: List<double>.from(a.cible),
      raisonFr: a.raisonFr,
      raisonEn: a.raisonEn,
    );
  }

  /// Ajuste subtilement la cible sensorielle selon la sauce / cuisson détectée dans la saisie libre.
  static ProfilPlatCible _appliquerModificateurs(ProfilPlatCible base, String q) {
    final c = List<double>.from(base.cible);
    if (q.contains('creme') || q.contains('beurre') || q.contains('gratin') || q.contains('morilles')) {
      c[2] = math.min(10, c[2] + 1.0); // corps
      c[6] = math.min(10, c[6] + 1.8); // beurré
    }
    if (q.contains('epice') || q.contains('piment') || q.contains('curry') || q.contains('thai') || q.contains('gingembre')) {
      c[0] = math.max(0, c[0] - 2.0); // moins de tanins
      c[3] = math.min(10, c[3] + 1.2); // plus de fruit
      c[7] = math.min(10, c[7] + 1.8); // pointe de rondeur
    }
    if (q.contains('citron') || q.contains('agrume') || q.contains('vinaigrette') || q.contains('oseille')) {
      c[1] = math.min(10, c[1] + 1.5); // acidité
      c[5] = math.min(10, c[5] + 1.0); // minéralité
    }
    if (q.contains('truffe') || q.contains('cepes') || q.contains('champignon')) {
      c[2] = math.min(10, c[2] + 0.8);
      c[4] = math.min(10, c[4] + 1.0); // complexité / élevage
    }
    if (q.contains('barbecue') || q.contains('fume') || q.contains('bbq') || q.contains('grille')) {
      c[2] = math.min(10, c[2] + 0.8);
      c[4] = math.min(10, c[4] + 0.8);
    }
    return ProfilPlatCible(
      cle: base.cle,
      libelleFr: base.libelleFr,
      libelleEn: base.libelleEn,
      couleurs: base.couleurs,
      cible: c,
      raisonFr: base.raisonFr,
      raisonEn: base.raisonEn,
      issuDeIa: base.issuDeIa,
    );
  }

  static Map<String, _EntreePlat> _indexer(List<_EntreePlat> liste) {
    final map = <String, _EntreePlat>{};
    for (final p in liste) {
      map.putIfAbsent(p.normFr, () => p);
      if (p.normEn.isNotEmpty) map.putIfAbsent(p.normEn, () => p);
    }
    return map;
  }

  static const _motsVides = {
    'avec', 'aux', 'des', 'les', 'une', 'pour', 'sur', 'dans', 'chez', 'and', 'with', 'the', 'for', 'sauce', 'plat',
  };

  /// Noyau synchrone intégré (couvre instantanément les grands classiques même avant le chargement JSON).
  static const Map<String, _ArchetypePlat> _archetypesNoyau = {
    'fondue_fromage': _ArchetypePlat(
      couleurs: {'w': 1.0, 's': 0.88, 'p': 0.55, 'r': 0.35, 'd': 0.25, 'f': 0.2},
      cible: [1, 8, 5, 6, 2, 8, 3, 1],
      raisonFr: 'Un blanc sec, vif et minéral tranche le fondant du fromage sans conflit tannique.',
      raisonEn: 'A crisp, mineral dry white cuts cleanly through rich melted cheese.',
    ),
    'fromage_pate_dure': _ArchetypePlat(
      couleurs: {'w': 1.0, 's': 0.85, 'r': 0.72, 'p': 0.45, 'd': 0.5, 'f': 0.65},
      cible: [3, 6, 7, 6, 5, 7, 6, 2],
      raisonFr: 'Ampleur, fraîcheur et touche minérale subliment les pâtes pressées affinées.',
      raisonEn: 'Depth, freshness and nutty complexity shine with aged hard cheeses.',
    ),
    'viande_rouge_grillee': _ArchetypePlat(
      couleurs: {'r': 1.0, 'p': 0.42, 'w': 0.18, 's': 0.25, 'd': 0.05, 'f': 0.2},
      cible: [8, 5, 8, 7, 6, 4, 2, 1],
      raisonFr: 'Tanins structurés et corps généreux tiennent tête aux sucs de la viande grillée.',
      raisonEn: 'Structured tannins and full body stand up to seared red meat.',
    ),
    'volaille_rotie': _ArchetypePlat(
      couleurs: {'w': 0.96, 'r': 0.94, 's': 0.72, 'p': 0.68, 'd': 0.15, 'f': 0.1},
      cible: [4, 6, 6, 7, 5, 5, 5, 1],
      raisonFr: 'Blanc rond ou rouge souple aux tanins discrets laisse la chair tendre au premier plan.',
      raisonEn: 'A supple red or rounded white lets tender roasted poultry shine.',
    ),
    'poisson_grille_mediterranee': _ArchetypePlat(
      couleurs: {'w': 1.0, 'p': 0.92, 's': 0.78, 'r': 0.22, 'd': 0.1, 'f': 0.1},
      cible: [0, 8, 5, 6, 2, 8, 3, 1],
      raisonFr: 'Blanc sec aromatique ou rosé de caractère suit le poisson grillé et l\'huile d\'olive.',
      raisonEn: 'Crisp dry white or gastronomic rosé matches grilled fish and olive oil.',
    ),
    'sushi_ceviche_cru': _ArchetypePlat(
      couleurs: {'w': 1.0, 's': 0.94, 'p': 0.76, 'r': 0.14, 'd': 0.2, 'f': 0.1},
      cible: [0, 9, 4, 6, 1, 9, 1, 2],
      raisonFr: 'Pureté, tension citronnée et minéralité respectent le poisson cru et les agrumes.',
      raisonEn: 'Pure citrus tension and crisp minerality elevate raw fish and sushi.',
    ),
    'pates_tomate_pizza': _ArchetypePlat(
      couleurs: {'r': 0.98, 'p': 0.84, 'w': 0.58, 's': 0.62, 'd': 0.05, 'f': 0.1},
      cible: [5, 8, 6, 7, 3, 5, 2, 1],
      raisonFr: 'Belle acidité et fruit juteux équilibrent la vivacité de la sauce tomate et du basilic.',
      raisonEn: 'Lively acidity and juicy fruit balance tangy tomato sauce and herbs.',
    ),
    'epice_asiatique_curry': _ArchetypePlat(
      couleurs: {'w': 1.0, 'p': 0.86, 's': 0.8, 'd': 0.62, 'r': 0.45, 'f': 0.2},
      cible: [1, 7, 5, 8, 1, 6, 2, 4],
      raisonFr: 'Fruit aromatique, faible tanin et pointe de rondeur apaisent les épices.',
      raisonEn: 'Aromatic fruit, soft tannins and a hint of off-dry richness soothe spices.',
    ),
    'dessert_fruits': _ArchetypePlat(
      couleurs: {'d': 1.0, 's': 0.92, 'f': 0.55, 'w': 0.35, 'p': 0.3, 'r': 0.15},
      cible: [0, 7, 5, 9, 2, 4, 3, 8],
      raisonFr: 'Douceur fruitée ou bulles demi-sec prolongent la gourmandise sans âpreté.',
      raisonEn: 'Fruity sweetness or off-dry bubbles mirror fruit desserts smoothly.',
    ),
    'dessert_chocolat': _ArchetypePlat(
      couleurs: {'f': 1.0, 'd': 0.78, 'r': 0.55, 's': 0.35, 'w': 0.1, 'p': 0.15},
      cible: [5, 5, 9, 8, 5, 3, 3, 8],
      raisonFr: 'Un vin doux naturel rouge (Banyuls, Maury, Porto) répond à l\'amertume du cacao.',
      raisonEn: 'A rich red fortified wine (Banyuls, Maury, Port) matches dark cocoa intensity.',
    ),
  };

  static List<_EntreePlat> _construireNoyau() {
    const items = [
      ('Fondue savoyarde', 'Savoyard cheese fondue', 'fondue_fromage'),
      ('Fondue', 'Cheese fondue', 'fondue_fromage'),
      ('Fondue moitié-moitié', 'Swiss fondue', 'fondue_fromage'),
      ('Raclette', 'Raclette', 'fondue_fromage'),
      ('Tartiflette', 'Tartiflette', 'fondue_fromage'),
      ('Mont d\'Or chaud', 'Baked Mont d\'Or', 'fondue_fromage'),
      ('Fondue bourguignonne', 'Beef fondue', 'viande_rouge_grillee'),
      ('Côte de bœuf', 'Ribeye steak', 'viande_rouge_grillee'),
      ('Entrecôte', 'Steak', 'viande_rouge_grillee'),
      ('Magret de canard', 'Duck breast', 'viande_rouge_grillee'),
      ('Agneau', 'Lamb', 'viande_rouge_grillee'),
      ('Poulet rôti', 'Roast chicken', 'volaille_rotie'),
      ('Blanquette de veau', 'Veal blanquette', 'volaille_rotie'),
      ('Saumon grillé', 'Grilled salmon', 'poisson_grille_mediterranee'),
      ('Poisson grillé', 'Grilled fish', 'poisson_grille_mediterranee'),
      ('Huîtres', 'Oysters', 'sushi_ceviche_cru'),
      ('Sushi', 'Sushi', 'sushi_ceviche_cru'),
      ('Ceviche', 'Ceviche', 'sushi_ceviche_cru'),
      ('Pizza', 'Pizza', 'pates_tomate_pizza'),
      ('Pâtes bolognaise', 'Spaghetti Bolognese', 'pates_tomate_pizza'),
      ('Pad Thaï', 'Pad Thai', 'epice_asiatique_curry'),
      ('Curry', 'Curry', 'epice_asiatique_curry'),
      ('Plateau de fromages', 'Cheese board', 'fromage_pate_dure'),
      ('Comté', 'Comté cheese', 'fromage_pate_dure'),
      ('Tarte Tatin', 'Tarte Tatin', 'dessert_fruits'),
      ('Fondant au chocolat', 'Chocolate fondant', 'dessert_chocolat'),
    ];
    return [
      for (final (fr, en, arch) in items)
        _EntreePlat(
          fr: fr,
          en: en,
          normFr: normaliser(fr),
          normEn: normaliser(en),
          arch: arch,
          pop: 2,
        ),
    ];
  }
}
