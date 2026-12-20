import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../shared/utils/sans_accents.dart';

/// Une bouteille à importer en cave depuis un export Vivino.
class VivinoBouteilleImport {
  final String cleCanonique;
  final String nom;
  final String? producteur;
  final int? millesime;
  final String type;
  final String? pays;
  final String? region;
  final String? appellation;
  final int quantite;
  final double? prixAchat;
  final String devise;
  final String? emplacement;
  final String? casier;
  final String formatBouteille;
  final String? noteCave;
  final int? debutGarde;
  final int? finGarde;
  final bool dejaPresent;
  bool selectionne;

  VivinoBouteilleImport({
    required this.cleCanonique,
    required this.nom,
    this.producteur,
    this.millesime,
    required this.type,
    this.pays,
    this.region,
    this.appellation,
    this.quantite = 1,
    this.prixAchat,
    this.devise = 'EUR',
    this.emplacement,
    this.casier,
    this.formatBouteille = '75cl',
    this.noteCave,
    this.debutGarde,
    this.finGarde,
    this.dejaPresent = false,
    bool? selectionne,
  }) : selectionne = selectionne ?? !dejaPresent;
}

/// Une dégustation historique à importer dans le journal depuis un export Vivino.
class VivinoDegustationImport {
  final String cleCanonique;
  final String nom;
  final String? producteur;
  final int? millesime;
  final String type;
  final String? pays;
  final String? region;
  final String? appellation;

  /// Note convertie sur 10 (Vivino 0–5 étoiles → ×2, bornée 0–10).
  final double? noteSur10;
  final double? noteOriginaleSur5;
  final String? commentaire;
  final DateTime? dateDegustation;
  final String? lieu;
  final bool estScanNonNote;
  final bool dejaPresent;
  bool selectionne;

  VivinoDegustationImport({
    required this.cleCanonique,
    required this.nom,
    this.producteur,
    this.millesime,
    required this.type,
    this.pays,
    this.region,
    this.appellation,
    this.noteSur10,
    this.noteOriginaleSur5,
    this.commentaire,
    this.dateDegustation,
    this.lieu,
    this.estScanNonNote = false,
    this.dejaPresent = false,
    bool? selectionne,
  }) : selectionne = selectionne ?? (!dejaPresent && !estScanNonNote);
}

/// Un vin de la liste d'envies (Wishlist) à importer depuis un export Vivino.
class VivinoEnvieImport {
  final String cleCanonique;
  final String nom;
  final String? producteur;
  final int? millesime;
  final String type;
  final String? region;
  final String? note;
  final double? prixCible;
  final String devise;
  final bool dejaPresent;
  bool selectionne;

  VivinoEnvieImport({
    required this.cleCanonique,
    required this.nom,
    this.producteur,
    this.millesime,
    required this.type,
    this.region,
    this.note,
    this.prixCible,
    this.devise = 'EUR',
    this.dejaPresent = false,
    bool? selectionne,
  }) : selectionne = selectionne ?? !dejaPresent;
}

/// Résultat complet d'une analyse locale d'un export Vivino (archive `.zip` RGPD ou `.csv`).
class VivinoImportResult {
  final List<String> fichiersLus;
  final List<VivinoBouteilleImport> bouteilles;
  final List<VivinoDegustationImport> degustations;

  /// Vins scannés dans `full_wine_list.csv` sans note ni avis (et absents de la cave et des envies).
  /// Proposés à part et décochés par défaut pour ne jamais polluer le journal avec des scans en rayon.
  final List<VivinoDegustationImport> scansNonNotes;
  final List<VivinoEnvieImport> envies;
  final int lignesIgnorees;

  const VivinoImportResult({
    required this.fichiersLus,
    required this.bouteilles,
    required this.degustations,
    this.scansNonNotes = const [],
    required this.envies,
    this.lignesIgnorees = 0,
  });

  bool get estVide => bouteilles.isEmpty && degustations.isEmpty && scansNonNotes.isEmpty && envies.isEmpty;

  int get totalBouteillesSelectionnees =>
      bouteilles.where((b) => b.selectionne).fold<int>(0, (s, b) => s + b.quantite);

  int get totalElementsSelectionnes =>
      bouteilles.where((b) => b.selectionne).length +
      degustations.where((d) => d.selectionne).length +
      scansNonNotes.where((s) => s.selectionne).length +
      envies.where((e) => e.selectionne).length;
}

enum _RoleFichier { cave, degustations, envies, complet }

/// Analyseur 100 % hors-ligne des exports Vivino (`.zip` RGPD ou `.csv` / `.tsv`).
///
/// Reconnaît automatiquement les fichiers standards Vivino (`full_wine_list.csv`,
/// `user_reviews.csv`, `wish_list.csv`, `cellar.csv`, `scans.csv`…), convertit les notes
/// Vivino sur 5 étoiles en notes sur 10, déduit la couleur du vin depuis le style régional
/// ou le cépage, et dédoublonne contre la cave, le journal et les envies existants.
class VivinoImportParser {
  VivinoImportParser._();

  static const int _maxOctetsEntreeZip = 25 * 1024 * 1024; // 25 Mo par fichier CSV (anti zip-bomb)
  static const int _maxFichiersZip = 40;

  /// Clé canonique stable pour détecter les doublons entre Vivino et Chatmelier.
  static String cleVin({String? producteur, required String nom, int? millesime}) {
    final p = sansAccents((producteur ?? '').trim()).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final n = sansAccents(nom.trim()).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return '$p|$n|${millesime ?? 0}';
  }

  /// Clé canonique d'une dégustation (inclut la date au jour près si présente).
  static String cleDegustation({String? producteur, required String nom, int? millesime, DateTime? date}) {
    final base = cleVin(producteur: producteur, nom: nom, millesime: millesime);
    if (date == null) return base;
    final jour = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return '$base|$jour';
  }

  /// Analyse un fichier `.zip` Vivino ou un `.csv`/`.tsv` isolé.
  static VivinoImportResult analyser({
    required Uint8List bytes,
    required String fileName,
    Set<String> clesCaveExistantes = const {},
    Set<String> clesDegustationsExistantes = const {},
    Set<String> clesEnviesExistantes = const {},
  }) {
    final fichiersCsv = <({String nom, String contenu})>[];

    final estZip = fileName.toLowerCase().endsWith('.zip') ||
        (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04);

    if (estZip) {
      final archive = ZipDecoder().decodeBytes(bytes);
      var traites = 0;
      for (final entree in archive) {
        if (!entree.isFile) continue;
        final nomEntree = entree.name;
        final base = nomEntree.split('/').last;
        if (nomEntree.contains('__MACOSX/') || base.startsWith('.')) continue;
        final lower = base.toLowerCase();
        if (!lower.endsWith('.csv') && !lower.endsWith('.tsv')) continue;
        if (traites >= _maxFichiersZip) break;
        if (entree.size > _maxOctetsEntreeZip) continue;
        final raw = entree.content;
        if (raw.isEmpty || raw.length > _maxOctetsEntreeZip) continue;
        fichiersCsv.add((nom: base, contenu: _decoderTexte(Uint8List.fromList(raw))));
        traites++;
      }
    } else {
      fichiersCsv.add((nom: fileName, contenu: _decoderTexte(bytes)));
    }

    final bouteillesMap = <String, VivinoBouteilleImport>{};
    final degustationsMap = <String, VivinoDegustationImport>{};
    final scansNonNotesMap = <String, VivinoDegustationImport>{};
    final enviesMap = <String, VivinoEnvieImport>{};
    final fichiersLus = <String>[];
    var lignesIgnorees = 0;

    // Traiter `cellar` et `wishlisted` AVANT `full_wine_list` pour éviter qu'un vin déjà en cave
    // ou en liste d'envies ne réapparaisse en scan non noté.
    fichiersCsv.sort((a, b) => _prioriteRole(_detecterRoleFichier(a.nom)).compareTo(_prioriteRole(_detecterRoleFichier(b.nom))));

    for (final f in fichiersCsv) {
      if (_estFichierAnnexeAIgnorer(f.nom)) continue;
      final role = _detecterRoleFichier(f.nom);
      final table = _parserCsv(f.contenu);
      if (table.length < 2) continue;

      final headers = [for (final h in table.first) _normaliserEntete(h)];
      final idx = _mapperColonnes(headers);
      if (idx.nom == null && idx.producteur == null) continue;

      fichiersLus.add(f.nom);
      final quantiteDansCeFichier = <String, int>{};

      for (var i = 1; i < table.length; i++) {
        final row = table[i];
        String? lire(int? col) {
          if (col == null || col < 0 || col >= row.length) return null;
          final s = row[col].trim();
          return s.isEmpty ? null : s;
        }

        final producteurBrut = lire(idx.producteur);
        final nomBrut = lire(idx.nom);
        final nom = nomBrut ?? producteurBrut;
        if (nom == null || nom.isEmpty) {
          lignesIgnorees++;
          continue;
        }
        final producteur = producteurBrut;
        final millesime = _parserMillesime(lire(idx.millesime));
        final region = lire(idx.region);
        final pays = lire(idx.pays);
        final style = lire(idx.style);
        final typeBrut = lire(idx.type);
        final cepages = lire(idx.cepages);
        final type = infererCouleur(
          typeBrut: typeBrut,
          styleRegional: style,
          nomVin: nom,
          region: region,
          cepages: cepages,
        );
        final quantiteBrute = _parserEntier(lire(idx.quantite));
        final noteBrute = _parserNote(lire(idx.noteUtilisateur));
        final noteSur5 = noteBrute?.sur5;
        final noteSur10 = noteBrute?.sur10;
        final avisBrut = lire(idx.commentaire);
        final notePersoBrute = lire(idx.notePersonnelle);
        final commentaireParts = <String>[
          if (avisBrut != null) avisBrut,
          if (notePersoBrute != null && notePersoBrute != avisBrut) notePersoBrute,
        ];
        final commentaire = commentaireParts.isEmpty ? null : commentaireParts.join(' · ');
        final noteCave = lire(idx.noteCave);
        final date = _parserDate(lire(idx.date));
        final prix = _parserPrix(lire(idx.prix));
        final devise = _parserDevise(lire(idx.devise), lire(idx.prix));
        final lieu = lire(idx.lieu);
        final casier = lire(idx.casier);
        final formatBouteille = _parserFormatBouteille(lire(idx.formatBouteille));
        final garde = _parserFenetreGarde(lire(idx.fenetreGarde));

        final cleBase = cleVin(producteur: producteur, nom: nom, millesime: millesime);

        // Routage intelligent selon le fichier Vivino et les colonnes renseignées
        var versCave = false;
        var versDegustation = false;
        var versScanNonNote = false;
        var versEnvies = false;

        switch (role) {
          case _RoleFichier.envies:
            versEnvies = true;
          case _RoleFichier.cave:
            versCave = (quantiteBrute == null || quantiteBrute > 0);
            if (noteSur10 != null || (commentaire != null && commentaire.length >= 3)) {
              versDegustation = true;
            }
          case _RoleFichier.degustations:
            if (noteSur10 != null || (commentaire != null && commentaire.length >= 3)) {
              versDegustation = true;
            } else {
              versScanNonNote = true;
            }
            if (quantiteBrute != null && quantiteBrute > 0) versCave = true;
          case _RoleFichier.complet:
            if (quantiteBrute != null && quantiteBrute > 0) versCave = true;
            if (noteSur10 != null || (commentaire != null && commentaire.length >= 3)) {
              versDegustation = true;
            } else if (!versCave) {
              // Dans `full_wine_list.csv` (avec colonne `Your rating`), une ligne sans note ni avis
              // correspond souvent à un scan en rayon, ou au doublon d'une bouteille déjà en cave/envies.
              if (idx.noteUtilisateur != null && idx.quantite == null) {
                if (!bouteillesMap.containsKey(cleBase) && !enviesMap.containsKey(cleBase)) {
                  versScanNonNote = true;
                }
              } else {
                versCave = true;
              }
            }
        }

        if (versCave) {
          final qtyLigne = (quantiteBrute != null && quantiteBrute > 0) ? quantiteBrute.clamp(1, 999) : 1;
          // `Vivino cellar export.csv` n'a pas de colonne quantité : il répète 1 ligne par bouteille.
          // Dans un même fichier sans colonne quantité, on additionne les bouteilles ; entre deux
          // fichiers différents (ex. `cellar.csv` + `full_wine_list.csv`), on garde le max pour ne pas doubler.
          final qtyCumuleeFichier = idx.quantite == null
              ? (quantiteDansCeFichier[cleBase] ?? 0) + qtyLigne
              : qtyLigne;
          quantiteDansCeFichier[cleBase] = qtyCumuleeFichier;
          final qty = qtyCumuleeFichier.clamp(1, 999);
          final exist = bouteillesMap[cleBase];
          if (exist == null) {
            bouteillesMap[cleBase] = VivinoBouteilleImport(
              cleCanonique: cleBase,
              nom: nom,
              producteur: producteur,
              millesime: millesime,
              type: type,
              pays: pays,
              region: region,
              appellation: region,
              quantite: qty,
              prixAchat: prix,
              devise: devise,
              emplacement: lieu,
              casier: casier,
              formatBouteille: formatBouteille,
              noteCave: noteCave,
              debutGarde: garde?.debut,
              finGarde: garde?.fin,
              dejaPresent: clesCaveExistantes.contains(cleBase),
            );
          } else {
            final nouvelleQty = qty > exist.quantite ? qty : exist.quantite;
            bouteillesMap[cleBase] = VivinoBouteilleImport(
              cleCanonique: cleBase,
              nom: exist.nom,
              producteur: exist.producteur ?? producteur,
              millesime: exist.millesime ?? millesime,
              type: exist.type,
              pays: exist.pays ?? pays,
              region: exist.region ?? region,
              appellation: exist.appellation ?? region,
              quantite: nouvelleQty,
              prixAchat: exist.prixAchat ?? prix,
              devise: exist.devise,
              emplacement: exist.emplacement ?? lieu,
              casier: exist.casier ?? casier,
              formatBouteille: exist.formatBouteille != '75cl' ? exist.formatBouteille : formatBouteille,
              noteCave: exist.noteCave ?? noteCave,
              debutGarde: exist.debutGarde ?? garde?.debut,
              finGarde: exist.finGarde ?? garde?.fin,
              dejaPresent: exist.dejaPresent,
            );
          }
        }

        if (versDegustation) {
          final cleDeg = cleDegustation(producteur: producteur, nom: nom, millesime: millesime, date: date);
          final exist = degustationsMap[cleDeg];
          if (exist == null || (exist.commentaire == null && commentaire != null)) {
            final deja = clesDegustationsExistantes.contains(cleDeg) || clesDegustationsExistantes.contains(cleBase);
            degustationsMap[cleDeg] = VivinoDegustationImport(
              cleCanonique: cleDeg,
              nom: nom,
              producteur: producteur,
              millesime: millesime,
              type: type,
              pays: pays,
              region: region,
              appellation: region,
              noteSur10: noteSur10 ?? exist?.noteSur10,
              noteOriginaleSur5: noteSur5 ?? exist?.noteOriginaleSur5,
              commentaire: commentaire ?? exist?.commentaire,
              dateDegustation: date ?? exist?.dateDegustation,
              lieu: lieu ?? exist?.lieu,
              estScanNonNote: false,
              dejaPresent: deja,
            );
          }
        }

        if (versScanNonNote) {
          // Dédoublonne les scans répétés du même vin (ex. scanné 2 fois en magasin) en gardant la date la plus récente.
          final exist = scansNonNotesMap[cleBase];
          final plusRecent = exist == null ||
              (date != null && (exist.dateDegustation == null || date.isAfter(exist.dateDegustation!)));
          if (plusRecent) {
            final deja = clesDegustationsExistantes.contains(cleBase);
            scansNonNotesMap[cleBase] = VivinoDegustationImport(
              cleCanonique: cleBase,
              nom: nom,
              producteur: producteur,
              millesime: millesime,
              type: type,
              pays: pays,
              region: region,
              appellation: region,
              dateDegustation: date ?? exist?.dateDegustation,
              lieu: lieu ?? exist?.lieu,
              estScanNonNote: true,
              dejaPresent: deja,
              selectionne: false,
            );
          }
        }

        if (versEnvies) {
          final noteEnvie = commentaire ?? noteCave;
          enviesMap.putIfAbsent(
            cleBase,
            () => VivinoEnvieImport(
              cleCanonique: cleBase,
              nom: nom,
              producteur: producteur,
              millesime: millesime,
              type: type,
              region: region ?? pays,
              note: noteEnvie != null ? 'Vivino · $noteEnvie' : 'Importé depuis Vivino',
              prixCible: prix,
              devise: devise,
              dejaPresent: clesEnviesExistantes.contains(cleBase),
            ),
          );
        }
      }
    }

    // Retire des scans non notés un vin qui a aussi été noté/dégusté dans le même export.
    final clesDegustVins = {
      for (final d in degustationsMap.values) cleVin(producteur: d.producteur, nom: d.nom, millesime: d.millesime),
    };
    scansNonNotesMap.removeWhere((k, _) => clesDegustVins.contains(k));

    final degustations = degustationsMap.values.toList()
      ..sort((a, b) => (b.dateDegustation ?? DateTime(1970)).compareTo(a.dateDegustation ?? DateTime(1970)));
    final scansNonNotes = scansNonNotesMap.values.toList()
      ..sort((a, b) => (b.dateDegustation ?? DateTime(1970)).compareTo(a.dateDegustation ?? DateTime(1970)));

    return VivinoImportResult(
      fichiersLus: fichiersLus,
      bouteilles: bouteillesMap.values.toList(),
      degustations: degustations,
      scansNonNotes: scansNonNotes,
      envies: enviesMap.values.toList(),
      lignesIgnorees: lignesIgnorees,
    );
  }

  static int _prioriteRole(_RoleFichier role) => switch (role) {
        _RoleFichier.cave => 0,
        _RoleFichier.envies => 1,
        _RoleFichier.degustations => 2,
        _RoleFichier.complet => 3,
      };

  /// Ignore les fichiers annexes de l'archive RGPD Vivino (prix relevés, profil, scans bruts
  /// d'étiquettes, comptes externes, connexions, commandes, amis…) qui ne sont pas des listes de vins.
  static bool _estFichierAnnexeAIgnorer(String fileName) {
    final n = sansAccents(fileName.toLowerCase());
    return RegExp(
      r'(user_prices|prices|profile|account|external_account|last_login|mobile_client|label_scans|orders|payments|addresses|friends|followers|following|likes|comments|activities|notifications|settings|devices|sessions|badges|coupons|subscriptions)',
    ).hasMatch(n);
  }

  static _RoleFichier _detecterRoleFichier(String fileName) {
    final n = sansAccents(fileName.toLowerCase());
    if (n.contains('wish') || n.contains('envie') || n.contains('saved')) return _RoleFichier.envies;
    if (n.contains('review') || n.contains('rating') || n.contains('tasting') || n.contains('scan') || n.contains('degust')) {
      return _RoleFichier.degustations;
    }
    if (n.contains('cellar') || n.contains('cave')) return _RoleFichier.cave;
    return _RoleFichier.complet;
  }

  static String _decoderTexte(Uint8List bytes) {
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      text = latin1.decode(bytes);
    }
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    return text;
  }

  static String _normaliserEntete(String brut) =>
      sansAccents(brut.trim()).replaceAll(RegExp(r'[\s_\-]+'), ' ').trim();

  static ({
    int? producteur,
    int? nom,
    int? millesime,
    int? region,
    int? pays,
    int? style,
    int? type,
    int? cepages,
    int? quantite,
    int? noteUtilisateur,
    int? commentaire,
    int? notePersonnelle,
    int? noteCave,
    int? date,
    int? prix,
    int? devise,
    int? lieu,
    int? casier,
    int? formatBouteille,
    int? fenetreGarde,
  }) _mapperColonnes(List<String> headers) {
    int? chercher(List<String> exacts, [List<String> partiels = const []]) {
      for (final ex in exacts) {
        final idx = headers.indexOf(ex);
        if (idx >= 0) return idx;
      }
      for (final part in partiels) {
        for (var i = 0; i < headers.length; i++) {
          if (headers[i].contains(part)) return i;
        }
      }
      return null;
    }

    // Ne jamais confondre `average rating` (note communautaire Vivino) avec la note personnelle de l'utilisateur
    int? notePerso = chercher(
      ['your rating', 'user rating', 'my rating', 'personal rating', 'rating', 'note personnelle', 'ma note'],
    );
    if (notePerso == null) {
      for (var i = 0; i < headers.length; i++) {
        final h = headers[i];
        if ((h.contains('rating') || h == 'note' || h == 'score') && !h.contains('average') && !h.contains('community')) {
          notePerso = i;
          break;
        }
      }
    }

    // Ne jamais confondre `cellar note` (rangement) ni `scan/review location` (lieu) avec un avis de dégustation
    final noteCave = chercher(['cellar note', 'note de cave', 'storage note'], ['cellar note']);
    final notePersonnelle = chercher(['personal note', 'note personnelle', 'my note']);
    int? avis = chercher(['your review', 'review', 'review note', 'tasting note', 'tasting notes', 'comment', 'commentaire', 'avis']);
    if (avis == null) {
      for (var i = 0; i < headers.length; i++) {
        if (i == noteCave || i == notePersonnelle) continue;
        final h = headers[i];
        if (h.contains('location') || h.contains('date')) continue;
        if (h.contains('review') || h.contains('tasting note') || h.contains('comment') || h == 'note' || h == 'notes') {
          avis = i;
          break;
        }
      }
    }

    return (
      producteur: chercher(['winery', 'producer', 'producteur', 'domaine', 'chateau', 'bodega'], ['winery', 'produc']),
      nom: chercher(['wine name', 'wine', 'name', 'nom', 'cuvee', 'nom du vin'], ['wine name', 'cuvee']),
      millesime: chercher(['vintage', 'year', 'millesime', 'annee'], ['vintage', 'millesim']),
      region: chercher(['region', 'appellation', 'wine region', 'sub region'], ['region', 'appellation']),
      pays: chercher(['country', 'pays', 'nation'], ['country', 'pays']),
      style: chercher(['regional wine style', 'wine style', 'style'], ['wine style', 'style']),
      type: chercher(['wine type', 'type', 'color', 'colour', 'couleur'], ['wine type', 'couleur']),
      cepages: chercher(['grapes', 'grape', 'varietal', 'cepage', 'cepages'], ['grape', 'cepage']),
      quantite: chercher(
        ['user cellar count', 'cellar count', 'quantity', 'bottles', 'count', 'quantite', 'nb bouteilles'],
        ['cellar count', 'quantity', 'quantite', 'bottles'],
      ),
      noteUtilisateur: notePerso,
      commentaire: avis,
      notePersonnelle: notePersonnelle,
      noteCave: noteCave,
      date: chercher(
        ['review date', 'scan date', 'wishlisted date', 'tasted at', 'cellar date', 'purchase date', 'date', 'created at', 'added at', 'added date', 'consumed at'],
        ['date', 'created at', 'tasted'],
      ),
      prix: chercher(['purchase price', 'user price', 'price', 'prix', 'avg price', 'average price'], ['price', 'prix']),
      devise: chercher(['purchase price currency', 'currency', 'devise'], ['currency', 'devise']),
      lieu: chercher(['cellar location', 'scan/review location', 'location', 'rack', 'emplacement', 'lieu', 'purchase location'], ['cellar location', 'location', 'emplacement']),
      casier: chercher(['bin number', 'bin', 'shelf', 'casier', 'etagere'], ['bin number', 'shelf']),
      formatBouteille: chercher(['bottle size', 'size', 'format', 'volume'], ['bottle size']),
      fenetreGarde: chercher(['drinking window', 'fenetre de garde'], ['drinking window']),
    );
  }

  static ({int debut, int fin})? _parserFenetreGarde(String? brut) {
    if (brut == null || brut.trim().isEmpty) return null;
    final m = RegExp(r'(19\d{2}|20\d{2})\D+(19\d{2}|20\d{2})').firstMatch(brut);
    if (m == null) return null;
    final a = int.parse(m.group(1)!);
    final b = int.parse(m.group(2)!);
    return b >= a ? (debut: a, fin: b) : null;
  }

  /// Normalise les formats Vivino (`0.75l`, `1.5l`, `0.375l`, `0.5l`, `750ml`, `1500ml`, `Magnum`…)
  /// au format Chatmelier (`37.5cl`, `50cl`, `75cl`, `150cl`, `300cl`).
  static String _parserFormatBouteille(String? brut) {
    if (brut == null) return '75cl';
    final s = sansAccents(brut.trim().toLowerCase());
    if (s.isEmpty) return '75cl';
    if (s.contains('magnum') && s.contains('double')) return '300cl';
    if (s.contains('jeroboam') || s.contains('3000') || s == '3l' || s == '3.0l' || s == '3,0l') return '300cl';
    if (s.contains('magnum') || s.contains('1500') || s.contains('1.5') || s.contains('1,5')) return '150cl';
    if (s.contains('375') || s.contains('37.5') || s.contains('half') || s.contains('demi')) return '37.5cl';
    if (s.contains('500') || s.contains('50cl') || s == '0.5l' || s == '0,5l' || s == '0.5') return '50cl';
    return '75cl';
  }

  /// Déduit la couleur canonique Chatmelier (`red`, `white`, `rose`, `sparkling`, `sweet`, `fortified`).
  static String infererCouleur({
    String? typeBrut,
    String? styleRegional,
    String? nomVin,
    String? region,
    String? cepages,
  }) {
    final bloc = sansAccents([typeBrut, styleRegional, nomVin, region, cepages].whereType<String>().join(' '));
    if (bloc.isEmpty) return 'red';

    if (RegExp(r'\b(champagne|sparkling|prosecco|cava|cremant|franciacorta|sekt|spumante|effervescent|bulles|pet[\s-]?nat|brut nature|blanc de blancs)\b')
        .hasMatch(bloc)) {
      return 'sparkling';
    }
    if (RegExp(r'\b(port|porto|sherry|jerez|madeira|madere|marsala|fortified|mute|vdn|banyuls|maury|rivesaltes|vermouth)\b')
        .hasMatch(bloc)) {
      return 'fortified';
    }
    if (RegExp(r'\b(sauternes|barsac|tokaj|tokaji|icewine|eiswein|dessert|sweet|moelleux|liquoreux|vendanges tardives|vin santo|coteaux du layon|monbazillac)\b')
        .hasMatch(bloc)) {
      return 'sweet';
    }
    if (RegExp(r'\b(rose|rosado|rosato|tavel|clairet)\b').hasMatch(bloc)) {
      return 'rose';
    }
    if (RegExp(
            r'\b(white|blanc|bianco|blanco|weiss|chablis|sancerre|pouilly[\s-]?fume|pouilly[\s-]?fuisse|meursault|puligny|chassagne|condrieu|vouvray|muscadet|soave|gavi|lugana|rueda|rias baixas|chasselas|riesling|sauvignon|chardonnay|chenin|viognier|albarino|gruner veltliner|pinot grigio|pinot gris|gewurztraminer|vermentino|assyrtiko|semillon|torrontes|marsanne|roussanne|melons? de bourgogne|savagnin)\b')
        .hasMatch(bloc)) {
      return 'white';
    }
    if (RegExp(r'\b(orange wine|vin orange|amber wine)\b').hasMatch(bloc)) {
      return 'orange';
    }
    return 'red';
  }

  static int? _parserMillesime(String? brut) {
    if (brut == null) return null;
    final clean = brut.trim().toUpperCase();
    if (clean.isEmpty || clean == 'N.V.' || clean == 'NV' || clean == 'U.V.' || clean == '0') return null;
    final match = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(clean);
    if (match == null) return null;
    final y = int.tryParse(match.group(1)!);
    return (y != null && y >= 1850 && y <= 2100) ? y : null;
  }

  static int? _parserEntier(String? brut) {
    if (brut == null) return null;
    final clean = brut.trim().replaceAll(RegExp(r'[^\d\-]'), '');
    return int.tryParse(clean);
  }

  /// Convertit une note Vivino (généralement sur 5 étoiles, ex. `4.2` ou `4,5`) en note sur 10 (`8.4` / `9.0`).
  static ({double sur5, double sur10})? _parserNote(String? brut) {
    if (brut == null) return null;
    final clean = brut.trim().replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
    final val = double.tryParse(clean);
    if (val == null || val <= 0) return null;
    if (val <= 5.0) {
      final sur10 = double.parse((val * 2.0).clamp(0.0, 10.0).toStringAsFixed(1));
      return (sur5: val, sur10: sur10);
    }
    if (val <= 10.0) {
      return (sur5: double.parse((val / 2.0).toStringAsFixed(2)), sur10: double.parse(val.toStringAsFixed(1)));
    }
    return null;
  }

  static double? _parserPrix(String? brut) {
    if (brut == null) return null;
    final clean = brut.trim().replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
    final v = double.tryParse(clean);
    return (v != null && v >= 0 && v <= 100000) ? v : null;
  }

  static String _parserDevise(String? deviseCol, String? prixBrut) {
    final d = (deviseCol ?? '').trim().toUpperCase();
    if (d.length >= 3 && d.length <= 6 && RegExp(r'^[A-Z]+$').hasMatch(d)) return d;
    final p = prixBrut ?? '';
    if (p.contains('\$') && p.toUpperCase().contains('CA')) return 'CAD';
    if (p.contains('\$')) return 'USD';
    if (p.contains('£')) return 'GBP';
    if (p.toUpperCase().contains('CHF')) return 'CHF';
    return 'EUR';
  }

  static DateTime? _parserDate(String? brut) {
    if (brut == null) return null;
    final clean = brut.trim();
    if (clean.isEmpty) return null;
    // ISO 8601 (`2024-06-15`, `2024-06-15T19:30:00Z`, `2024-06-15 19:30:00 UTC`)
    final isoLike = clean.replaceFirst(RegExp(r'\s+UTC$'), 'Z').replaceFirst(' ', 'T');
    final direct = DateTime.tryParse(isoLike);
    if (direct != null) return direct;

    // YYYY-MM-DD ou YYYY/MM/DD
    final ymd = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(clean);
    if (ymd != null) {
      return DateTime.tryParse(
        '${ymd.group(1)}-${ymd.group(2)!.padLeft(2, '0')}-${ymd.group(3)!.padLeft(2, '0')}',
      );
    }
    // DD/MM/YYYY ou MM/DD/YYYY
    final dmy = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})').firstMatch(clean);
    if (dmy != null) {
      final a = int.parse(dmy.group(1)!);
      final b = int.parse(dmy.group(2)!);
      final y = int.parse(dmy.group(3)!);
      final month = a > 12 ? b : (b > 12 ? a : b);
      final day = a > 12 ? a : (b > 12 ? b : a);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return DateTime(y, month, day);
      }
    }
    return null;
  }

  /// Parseur CSV RFC 4180 tolérant (détecte automatiquement `,`, `;` ou `\t`, gère les guillemets multilignes).
  static List<List<String>> _parserCsv(String texte) {
    if (texte.trim().isEmpty) return const [];
    final sep = _detecterSeparateur(texte);
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < texte.length; i++) {
      final ch = texte[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < texte.length && texte[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else {
        if (ch == '"' && cell.isEmpty) {
          inQuotes = true;
        } else if (ch == sep) {
          row.add(cell.toString());
          cell.clear();
        } else if (ch == '\r') {
          if (i + 1 < texte.length && texte[i + 1] == '\n') i++;
          row.add(cell.toString());
          cell.clear();
          if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
          row = <String>[];
        } else if (ch == '\n') {
          row.add(cell.toString());
          cell.clear();
          if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
          row = <String>[];
        } else {
          cell.write(ch);
        }
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
    }
    return rows;
  }

  static String _detecterSeparateur(String texte) {
    final firstLineEnd = texte.indexOf('\n');
    final header = firstLineEnd < 0 ? texte : texte.substring(0, firstLineEnd);
    var inQ = false;
    var commas = 0;
    var semis = 0;
    var tabs = 0;
    for (var i = 0; i < header.length; i++) {
      final ch = header[i];
      if (ch == '"') {
        inQ = !inQ;
      } else if (!inQ) {
        if (ch == ',') commas++;
        if (ch == ';') semis++;
        if (ch == '\t') tabs++;
      }
    }
    if (tabs > commas && tabs > semis) return '\t';
    if (semis > commas) return ';';
    return ',';
  }
}
