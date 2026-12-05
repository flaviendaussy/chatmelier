import 'package:flutter/material.dart';

import 'admin_console.dart';
import 'admin_personnes.dart';
import 'contexte_de_retour.dart';

/// La console « vue fondateur » (05/12, migration 20261205090000) : les tendances, l'activation, la santé du
/// catalogue et de l'IA, le suivi des erreurs, la copie pour debug. Tout ce qui se calcule ici est pur, et se
/// vérifie sans serveur.

double? _nombre(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
int _entier(Object? v) => _nombre(v)?.round() ?? 0;
DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
Map<String, dynamic> _objet(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<Map<String, dynamic>> _liste(Object? v) =>
    v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : const [];

const vertConsole = Color(0xFF2E7D32);
const rougeConsole = Color(0xFFC62828);
const orangeConsole = Color(0xFFEF6C00);

// =============================================================================
// Les écarts avec la période précédente
// =============================================================================

/// « +22 % » ou « −15 % », en vert quand le sens est bon : une hausse d'actifs, une baisse d'erreurs.
class Ecart {
  final String texte;
  final bool favorable;
  const Ecart(this.texte, {required this.favorable});

  Color get couleur => favorable ? vertConsole : rougeConsole;

  /// Nul quand la période précédente est vide (rien à comparer) ou que rien n'a bougé.
  /// [baisseFavorable] : erreurs, coût — moins, c'est mieux.
  static Ecart? entre(num courant, num precedent, {bool baisseFavorable = false}) {
    if (precedent <= 0) return null;
    final pourcent = ((courant - precedent) / precedent * 100).round();
    if (pourcent == 0) return null;
    final hausse = pourcent > 0;
    return Ecart('${hausse ? '+' : '−'}${pourcent.abs()} %', favorable: hausse != baisseFavorable);
  }
}

/// Les dernières 24 h.
class AujourdHui {
  final int actifs;
  final int scans;
  final int erreurs;
  final double coutIaEur;
  const AujourdHui({this.actifs = 0, this.scans = 0, this.erreurs = 0, this.coutIaEur = 0});

  factory AujourdHui.fromJson(Map<String, dynamic> j) => AujourdHui(
        actifs: _entier(j['actifs_24h']),
        scans: _entier(j['scans_24h']),
        erreurs: _entier(j['erreurs_24h']),
        coutIaEur: _nombre(j['cout_ia_24h']) ?? 0,
      );

  bool get vide => actifs == 0 && scans == 0 && erreurs == 0 && coutIaEur == 0;
}

/// La période précédente (même longueur, juste avant) et les dernières 24 h (`admin_tendances`).
class Tendances {
  final int actifsPrecedent;
  final int nouveauxPrecedent;
  final int degustationsPrecedent;
  final int erreursPrecedent;
  final int erreursCourant;
  final double coutIaPrecedent;
  final double coutIaCourant;
  final AujourdHui aujourdHui;

  const Tendances({
    this.actifsPrecedent = 0,
    this.nouveauxPrecedent = 0,
    this.degustationsPrecedent = 0,
    this.erreursPrecedent = 0,
    this.erreursCourant = 0,
    this.coutIaPrecedent = 0,
    this.coutIaCourant = 0,
    this.aujourdHui = const AujourdHui(),
  });

  factory Tendances.fromJson(Map<String, dynamic> j) => Tendances(
        actifsPrecedent: _entier(j['actifs_precedent']),
        nouveauxPrecedent: _entier(j['nouveaux_precedent']),
        degustationsPrecedent: _entier(j['degustations_precedent']),
        erreursPrecedent: _entier(j['erreurs_precedent']),
        erreursCourant: _entier(j['erreurs_courant']),
        coutIaPrecedent: _nombre(j['cout_ia_precedent']) ?? 0,
        coutIaCourant: _nombre(j['cout_ia_courant']) ?? 0,
        aujourdHui: AujourdHui.fromJson(_objet(j['aujourd_hui'])),
      );

  Ecart? actifs(int courant) => Ecart.entre(courant, actifsPrecedent);
  Ecart? nouveaux(int courant) => Ecart.entre(courant, nouveauxPrecedent);
  Ecart? degustations(int courant) => Ecart.entre(courant, degustationsPrecedent);
  Ecart? get erreurs => Ecart.entre(erreursCourant, erreursPrecedent, baisseFavorable: true);
  Ecart? get coutIa => Ecart.entre(coutIaCourant, coutIaPrecedent, baisseFavorable: true);
}

// =============================================================================
// L'activation
// =============================================================================
class PersonneEnDifficulte {
  /// Nul quand la console est opacifiée.
  final String? userId;
  final String prenom;

  /// 'erreur' ou 'sans_bouteille'.
  final String raison;
  final int erreurs;
  final int ouvertures;
  final String? version;
  final DateTime? derniereActivite;

  const PersonneEnDifficulte({
    this.userId,
    required this.prenom,
    required this.raison,
    this.erreurs = 0,
    this.ouvertures = 0,
    this.version,
    this.derniereActivite,
  });

  factory PersonneEnDifficulte.fromJson(Map<String, dynamic> j) => PersonneEnDifficulte(
        userId: (j['user_id'] as String?)?.trim().isNotEmpty == true ? j['user_id'] as String : null,
        prenom: '${j['prenom'] ?? '?'}',
        raison: '${j['raison'] ?? ''}',
        erreurs: _entier(j['erreurs']),
        ouvertures: _entier(j['ouvertures']),
        version: j['version'] as String?,
        derniereActivite: _date(j['derniere_activite']),
      );

  String get pourquoi => raison == 'erreur'
      ? '$erreurs erreur${erreurs > 1 ? 's' : ''} récente${erreurs > 1 ? 's' : ''}'
      : '$ouvertures ouvertures, aucune bouteille';
}

/// Une marche de l'entonnoir : combien, et la part de la base qui la franchit.
class MarcheDActivation {
  final String libelle;
  final int effectif;
  final int base;
  final String? precision;
  const MarcheDActivation(this.libelle, this.effectif, this.base, {this.precision});

  double get part => base == 0 ? 0 : (effectif / base).clamp(0.0, 1.0);
  String get pourcent => base == 0 ? '—' : '${(effectif * 100 / base).round()} %';
}

class BilanActivation {
  final int arrives;
  final int comptesCrees;
  final int avecBouteille;
  final int avecDegustation;
  final int eligiblesJ7;
  final int revenusJ7;
  final List<PersonneEnDifficulte> enDifficulte;

  const BilanActivation({
    this.arrives = 0,
    this.comptesCrees = 0,
    this.avecBouteille = 0,
    this.avecDegustation = 0,
    this.eligiblesJ7 = 0,
    this.revenusJ7 = 0,
    this.enDifficulte = const [],
  });

  factory BilanActivation.fromJson(Map<String, dynamic> j) => BilanActivation(
        arrives: _entier(j['arrives']),
        comptesCrees: _entier(j['comptes_crees']),
        avecBouteille: _entier(j['avec_bouteille']),
        avecDegustation: _entier(j['avec_degustation']),
        eligiblesJ7: _entier(j['eligibles_j7']),
        revenusJ7: _entier(j['revenus_j7']),
        enDifficulte: [for (final p in _liste(j['en_difficulte'])) PersonneEnDifficulte.fromJson(p)],
      );

  /// Arrivés → compte créé → une bouteille → une dégustation : sur les arrivés. Le retour à J+7 se mesure sur
  /// ceux arrivés depuis sept jours au moins — les autres n'ont pas encore eu le temps de revenir.
  List<MarcheDActivation> get marches => [
        MarcheDActivation('Arrivés', arrives, arrives),
        MarcheDActivation('Compte créé', comptesCrees, arrives),
        MarcheDActivation('≥ 1 bouteille', avecBouteille, arrives),
        MarcheDActivation('≥ 1 dégustation', avecDegustation, arrives),
        MarcheDActivation('Revenu à J+7', revenusJ7, eligiblesJ7,
            precision: 'sur $eligiblesJ7 arrivé${eligiblesJ7 > 1 ? 's' : ''} depuis 7 j ou plus'),
      ];
}

// =============================================================================
// La santé du catalogue et de l'IA
// =============================================================================
class CacheDuCatalogue {
  final int scansVision;
  final int scansEnrichis;
  final int hits;
  const CacheDuCatalogue({this.scansVision = 0, this.scansEnrichis = 0, this.hits = 0});

  factory CacheDuCatalogue.fromJson(Map<String, dynamic> j) => CacheDuCatalogue(
        scansVision: _entier(j['scans_vision']),
        scansEnrichis: _entier(j['scans_enrichis']),
        hits: _entier(j['hits_catalogue']),
      );

  /// La part des étiquettes lues dont la fiche était déjà au catalogue (pas de description à payer).
  double? get taux => scansVision == 0 ? null : (hits / scansVision).clamp(0.0, 1.0);
}

class SanteDesApogees {
  final int sourcesWeb;
  final int iaSommelier;
  final int estimationStyle;
  final int utilisateur;
  final int sansSource;
  final int sansApogee;
  final int anomalies;
  final int total;

  const SanteDesApogees({
    this.sourcesWeb = 0,
    this.iaSommelier = 0,
    this.estimationStyle = 0,
    this.utilisateur = 0,
    this.sansSource = 0,
    this.sansApogee = 0,
    this.anomalies = 0,
    this.total = 0,
  });

  factory SanteDesApogees.fromJson(Map<String, dynamic> j) => SanteDesApogees(
        sourcesWeb: _entier(j['sources_web']),
        iaSommelier: _entier(j['ia_sommelier']),
        estimationStyle: _entier(j['estimation_style']),
        utilisateur: _entier(j['utilisateur']),
        sansSource: _entier(j['sans_source']),
        sansApogee: _entier(j['sans_apogee']),
        anomalies: _entier(j['anomalies']),
        total: _entier(j['total']),
      );

  /// Dans l'ordre de la hiérarchie de vérité (la personne d'abord), puis ce qui reste à reprendre.
  List<(String, int, Color)> get lignes => [
        ('Modifié par vous', utilisateur, const Color(0xFF1565C0)),
        ('Vérifié en ligne', sourcesWeb, vertConsole),
        ('Sommelier', iaSommelier, const Color(0xFF6A4C93)),
        ('Estimation locale', estimationStyle, const Color(0xFFD4AF37)),
        ('Sans source', sansSource, orangeConsole),
        ('Sans apogée / NM', sansApogee, Colors.grey),
      ];
}

class ModeleDeTache {
  final String tache;
  final String? modelePrincipal;
  final int appels;
  final int groundes;

  /// Nuls quand le réglage est une famille (« flash ») : un relais ne se distingue pas du principal.
  final int? relais;
  final double? tauxRelais;

  const ModeleDeTache({
    required this.tache,
    this.modelePrincipal,
    this.appels = 0,
    this.groundes = 0,
    this.relais,
    this.tauxRelais,
  });

  factory ModeleDeTache.fromJson(Map<String, dynamic> j) => ModeleDeTache(
        tache: '${j['tache'] ?? ''}',
        modelePrincipal: j['modele_principal'] as String?,
        appels: _entier(j['appels']),
        groundes: _entier(j['groundes']),
        relais: j['relais'] == null ? null : _entier(j['relais']),
        tauxRelais: _nombre(j['taux_relais']),
      );

  static const _libelles = {
    'verifier_apogee': 'Vérifier une apogée',
    'scan_enrichment': 'Décrire un vin scanné',
    'recit_source': 'Récit avec recherche',
    'cepages': 'Cépages d\'un vin inconnu',
  };

  String get libelle => _libelles[tache] ?? tache;
}

class FicheServeur {
  final String id;
  final String nom;
  final String? producteur;
  final int? millesime;
  final String? type;
  final int? debut;
  final int? fin;
  final String? source;
  final DateTime? majLe;

  const FicheServeur({
    required this.id,
    required this.nom,
    this.producteur,
    this.millesime,
    this.type,
    this.debut,
    this.fin,
    this.source,
    this.majLe,
  });

  factory FicheServeur.fromJson(Map<String, dynamic> j) => FicheServeur(
        id: '${j['id'] ?? ''}',
        nom: '${j['name'] ?? '?'}',
        producteur: j['producer'] as String?,
        millesime: j['vintage'] == null ? null : _entier(j['vintage']),
        type: j['wine_type'] as String?,
        debut: j['ideal_drinking_start'] == null ? null : _entier(j['ideal_drinking_start']),
        fin: j['ideal_drinking_end'] == null ? null : _entier(j['ideal_drinking_end']),
        source: j['apogee_source'] as String?,
        majLe: _date(j['updated_at']),
      );

  /// « 2024–2032 », « NM » ou « Sans apogée ».
  String get fenetre {
    if (debut != null && fin != null) return '$debut–$fin';
    return millesime == null ? 'NM' : 'Sans apogée';
  }

  static const _sources = {
    'utilisateur': ('Modifié', Color(0xFF1565C0)),
    'sources_web': ('Vérifié', vertConsole),
    'ia_sommelier': ('Sommelier', Color(0xFF6A4C93)),
    'estimation_style': ('Estimé', Color(0xFFD4AF37)),
  };

  (String, Color) get pastille => _sources[source] ?? ('Sans source', Colors.grey);
}

class SanteCatalogue {
  final CacheDuCatalogue cache;
  final SanteDesApogees apogees;
  final List<ModeleDeTache> modeles;
  final List<FicheServeur> dernieresFiches;

  const SanteCatalogue({
    this.cache = const CacheDuCatalogue(),
    this.apogees = const SanteDesApogees(),
    this.modeles = const [],
    this.dernieresFiches = const [],
  });

  factory SanteCatalogue.fromJson(Map<String, dynamic> j) => SanteCatalogue(
        cache: CacheDuCatalogue.fromJson(_objet(j['cache'])),
        apogees: SanteDesApogees.fromJson(_objet(j['apogees'])),
        modeles: [for (final m in _liste(j['modeles'])) ModeleDeTache.fromJson(m)],
        dernieresFiches: [for (final f in _liste(j['dernieres_fiches'])) FicheServeur.fromJson(f)],
      );
}

// =============================================================================
// Le suivi des erreurs et les filtres
// =============================================================================

/// « 1.20.0+95 » → [1, 20, 0, 95] : les versions se comparent nombre par nombre, comme au serveur.
List<int> cleDeVersion(String version) => [
      for (final m in RegExp(r'\d+').allMatches(version)) int.tryParse(m.group(0)!) ?? 0,
    ];

int comparerVersions(String a, String b) {
  final x = cleDeVersion(a), y = cleDeVersion(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return x.length.compareTo(y.length);
}

/// Les versions vues dans les erreurs, de la plus récente à la plus ancienne (« ? » écarté).
List<String> versionsDesErreurs(List<ErreurGroupee> erreurs) {
  final vues = <String>{
    for (final e in erreurs)
      for (final v in e.versions.split(','))
        if (v.trim().isNotEmpty && v.trim() != '?') v.trim(),
  };
  return vues.toList()..sort((a, b) => comparerVersions(b, a));
}

enum SuiviDesErreurs { ouvertes, acquittees, toutes }

class FiltreDesErreurs {
  final SuiviDesErreurs suivi;
  final bool erreursSeules;
  final String? version;
  const FiltreDesErreurs({this.suivi = SuiviDesErreurs.ouvertes, this.erreursSeules = false, this.version});

  bool garde(ErreurGroupee e) {
    final suiviOk = switch (suivi) {
      SuiviDesErreurs.ouvertes => e.ouverte,
      SuiviDesErreurs.acquittees => !e.ouverte,
      SuiviDesErreurs.toutes => true,
    };
    if (!suiviOk) return false;
    if (erreursSeules && !e.estErreur) return false;
    if (version != null && !e.versions.split(',').map((v) => v.trim()).contains(version)) return false;
    return true;
  }

  FiltreDesErreurs avec({SuiviDesErreurs? suivi, bool? erreursSeules, String? version, bool sansVersion = false}) =>
      FiltreDesErreurs(
        suivi: suivi ?? this.suivi,
        erreursSeules: erreursSeules ?? this.erreursSeules,
        version: sansVersion ? null : (version ?? this.version),
      );
}

/// Le fil d'une personne, par famille d'événements.
enum FiltreDuFil {
  tout('Tout', {}),
  erreurs('Erreurs & alertes', {'erreur', 'alerte'}),
  scans('Scans', {'scan_etiquette', 'scan_carte', 'recherche'}),
  questions('Questions & retours', {'question', 'chat_carte', 'retour'});

  final String libelle;
  final Set<String> genres;
  const FiltreDuFil(this.libelle, this.genres);

  bool garde(EvenementDuFil e) => this == tout || genres.contains(e.genre);
}

// =============================================================================
// Copier pour debug : un retour, une erreur, en Markdown propre
// =============================================================================
String _horodatage(DateTime? d) {
  if (d == null) return '?';
  String deux(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${deux(d.month)}-${deux(d.day)} ${deux(d.hour)}:${deux(d.minute)}';
}

/// Le texte d'un bloc de code Markdown, sans clôture qui le couperait.
String _bloc(String texte) => texte.replaceAll('```', "'''");

String formaterRetourPourDebug(RetourSuivi r, {ContexteDeRetour? contexte}) {
  final b = StringBuffer()
    ..writeln('## Retour de ${r.qui} — ${_horodatage(r.quand)}')
    ..writeln()
    ..writeln('- Plateforme : ${r.plateforme ?? '?'} · version ${r.version ?? '?'}')
    ..writeln('- Statut : ${r.statut.libelle}${(r.note ?? '').isNotEmpty ? ' — note : ${r.note}' : ''}')
    ..writeln('- Capture : ${r.capture == null ? 'aucune' : (r.annotations ? 'oui, annotée' : 'oui')}')
    ..writeln('- Identifiant : ${r.id}')
    ..writeln()
    ..writeln('### Commentaire')
    ..writeln()
    ..writeln('> ${r.commentaire.isEmpty ? '(vide)' : r.commentaire.replaceAll('\n', '\n> ')}');
  final c = contexte;
  if (c != null) {
    b
      ..writeln()
      ..writeln('### Contexte');
    if (c.sansContexte) b.writeln('- Retour d\'avant la 1.10 : pas de contexte joint.');
    if (c.ecran != null) b.writeln('- Écran : ${c.ecran}');
    if (c.reseau != null) b.writeln('- Réseau : ${c.reseau}');
    if (c.envoyeLe != null) b.writeln('- Envoyé plus tard : ${_horodatage(c.envoyeLe)}');
    if (c.causeCapture != null) b.writeln('- Capture : ${c.causeCapture}');
    final affichage = [
      if (c.langue != null) 'langue ${c.langue}',
      if (c.texte != null) 'texte à ${(c.texte! * 100).round()} %',
      if (c.theme != null) 'thème ${c.theme}',
    ];
    if (affichage.isNotEmpty) b.writeln('- Affichage : ${affichage.join(' · ')}');
    if (c.fil.isNotEmpty) {
      b
        ..writeln()
        ..writeln('#### Derniers pas');
      for (final p in c.fil) {
        b.writeln('1. $p');
      }
    }
    if (c.erreurs.isNotEmpty) {
      b
        ..writeln()
        ..writeln('#### Avertissements de l\'app');
      for (final e in c.erreurs) {
        b.writeln('- $e');
      }
    }
    b
      ..writeln()
      ..writeln('#### Journaux des trois minutes d\'avant')
      ..writeln();
    if (c.journaux.isEmpty) {
      b.writeln('Aucun.');
    } else {
      b.writeln('```');
      for (final l in c.journaux) {
        b.writeln(_bloc('${l.quand == null ? '' : '${_horodatage(l.quand)} '}${l.niveau} ${l.tag} : ${l.message}'));
      }
      b.writeln('```');
    }
  }
  return b.toString().trimRight();
}

/// Une erreur groupée et ses occurrences (les dix plus récentes, détail technique compris).
String formaterErreurPourDebug(ErreurGroupee e, List<Occurrence> occurrences, {int combien = 10}) {
  final b = StringBuffer()
    ..writeln('## ${e.estErreur ? 'Erreur' : 'Alerte'} ${e.tag} ×${e.n}')
    ..writeln()
    ..writeln('- Forme : `${e.forme.replaceAll('`', "'")}`')
    ..writeln('- Dernière : ${_horodatage(e.derniere)}')
    ..writeln('- Versions : ${e.versions.isEmpty ? '?' : e.versions}');
  if (e.qui.isNotEmpty) b.writeln('- Qui : ${e.qui}');
  if (e.statutSuivi != null) {
    b.writeln('- Suivi : ${e.libelleDuSuivi}${(e.noteSuivi ?? '').isNotEmpty ? ' — ${e.noteSuivi}' : ''}');
  }
  b
    ..writeln()
    ..writeln('### Occurrences (${occurrences.length < combien ? occurrences.length : combien} sur ${occurrences.length})');
  for (final o in occurrences.take(combien)) {
    b
      ..writeln()
      ..writeln('#### ${_horodatage(o.quand)} · ${o.qui ?? '?'} · ${o.plateforme ?? '?'} · ${o.version ?? '?'}')
      ..writeln()
      ..writeln('```')
      ..writeln(_bloc(o.message));
    if ((o.details ?? '').isNotEmpty) {
      b
        ..writeln('---')
        ..writeln(_bloc(o.details!));
    }
    b.writeln('```');
  }
  return b.toString().trimRight();
}
