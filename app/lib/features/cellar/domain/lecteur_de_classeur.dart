import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart' show XmlDefaultEntityMapping;
import 'package:xml/xml_events.dart';

/// Une ligne d'une feuille : son numéro dans le fichier, et chaque case à sa place, même vide.
class LigneLue {
  final int numero;
  final List<String> cases;

  /// Écrite en texte barré : pour beaucoup, une bouteille bue.
  final bool barree;

  const LigneLue(this.numero, this.cases, {this.barree = false});

  /// La case d'une colonne ; vide si la ligne s'arrête avant.
  String operator [](int colonne) => colonne >= 0 && colonne < cases.length ? cases[colonne] : '';

  int get remplies => cases.where((c) => c.isNotEmpty).length;
}

/// Une feuille d'un tableur, sans ses lignes vides.
class FeuilleLue {
  final String nom;
  final List<LigneLue> lignes;

  /// Chaque ligne entière, quand elle a été découpée à ses virgules : elles séparent des colonnes, ou les morceaux
  /// d'une phrase (« Tempier, Bandol 2019, 6 bouteilles »).
  final Map<int, String> phrases;

  const FeuilleLue(this.nom, this.lignes, {this.phrases = const {}});

  int get largeur => lignes.fold(0, (m, l) => l.cases.length > m ? l.cases.length : m);
}

typedef _Style = ({bool date, String monnaie, bool barre});

/// Pourquoi un fichier ne se lit pas : l'écran le dit, avec ce qu'il faut faire.
enum FichierRefuse implements Exception { vide, motDePasse, ancienExcel, numbers, archive, pdf, inconnu }

/// Lit un tableur sans rien deviner : Excel (.xlsx, et les « .xls » qui sont une page web ou le XML de 2003), LibreOffice
/// (.ods), CSV, texte.
///
/// Le 24/12, un testeur a importé sa cave et reçu 173 « Unknown Wine ID 38-263 ». Ses vins n'y étaient pour
/// rien : l'ancien lecteur ne reconnaissait une case de texte que si le fichier n'avait aucune mise en forme.
/// Dès qu'une case portait un style — presque tous les vrais fichiers — il en lisait le numéro interne. Il
/// perdait aussi les cases vides (tout se décalait d'une colonne), les textes en plusieurs polices (tous les
/// suivants glissaient d'un rang) et toutes les feuilles sauf la première.
class LecteurDeClasseur {
  LecteurDeClasseur._();

  /// Contre les archives piégées : aucun tableur de cave n'approche cette taille.
  static const _octetsAuPlus = 60 * 1024 * 1024;
  static const _colonnesAuPlus = 200;

  /// Les feuilles qui contiennent quelque chose. Lève un [FichierRefuse] quand le fichier n'est pas un tableur.
  static List<FeuilleLue> lire(Uint8List octets, {required String nomDuFichier}) {
    if (octets.isEmpty) throw FichierRefuse.vide;
    final feuilles = [for (final f in _feuilles(octets, nomDuFichier)) if (f.lignes.isNotEmpty) f];
    if (feuilles.isEmpty) throw FichierRefuse.vide;
    return feuilles;
  }

  /// Un fichier d'un seul tableau lui donne son nom : « Mes blancs.csv » en dit la couleur.
  static String nomDeLaListe(String nomDuFichier) => nomDuFichier.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '');

  static List<FeuilleLue> _feuilles(Uint8List octets, String nomDuFichier) {
    bool commence(List<int> marque) =>
        octets.length >= marque.length && [for (var i = 0; i < marque.length; i++) octets[i] == marque[i]].every((x) => x);

    // La nature se lit dans le fichier, pas dans son extension : un « .xls » est parfois un CSV renommé.
    if (commence(const [0x50, 0x4B, 0x03, 0x04])) return _archive(octets);
    if (commence(const [0xD0, 0xCF, 0x11, 0xE0])) {
      // Un classeur protégé par un mot de passe est rangé dans la même enveloppe que l'ancien Excel.
      throw _contient(octets, _utf16('EncryptedPackage')) ? FichierRefuse.motDePasse : FichierRefuse.ancienExcel;
    }
    if (commence(const [0x25, 0x50, 0x44, 0x46])) throw FichierRefuse.pdf;
    if (commence(const [0xFF, 0xD8, 0xFF]) || commence(const [0x89, 0x50, 0x4E, 0x47])) throw FichierRefuse.inconnu;

    final texte = decoderTexte(octets);
    if (texte.contains('\u0000') || _pasUneListe.hasMatch(texte)) throw FichierRefuse.inconnu;
    final nom = nomDeLaListe(nomDuFichier);
    if (_balise.hasMatch(texte)) {
      if (texte.contains('urn:schemas-microsoft-com:office:spreadsheet')) return _xml2003(texte);
      if (texte.contains('<office:spreadsheet')) return _ods(texte);
      return _html(texte, nom);
    }
    // Des guillemets ou une annonce : c'est un tableur qui l'a écrit, ses virgules font des colonnes.
    final ecritALaMain = !_annonce.hasMatch(texte) && !texte.contains('"') && _separateur(texte) == ',';
    return [
      FeuilleLue(
        nom,
        [
          for (final (i, l) in lireCsv(texte).indexed)
            if (_ligne(i + 1, l) case final ligne when ligne.remplies > 0) ligne,
        ],
        phrases: {
          if (ecritALaMain)
            for (final (i, l) in const LineSplitter().convert(texte).indexed) i + 1: _propre(l),
        },
      ),
    ];
  }

  // ─────────────────────────── Les classeurs (des archives) ───────────────────────────

  static List<FeuilleLue> _archive(Uint8List octets) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(octets);
    } catch (_) {
      throw FichierRefuse.inconnu;
    }
    final fichiers = {
      for (final f in archive.files)
        if (f.isFile) f.name.toLowerCase().replaceFirst(RegExp('^/'), ''): f,
    };
    String? contenu(String chemin) {
      final f = fichiers[chemin.toLowerCase().replaceFirst(RegExp('^/'), '')];
      if (f == null || f.size > _octetsAuPlus) return null;
      return utf8.decode(f.content, allowMalformed: true);
    }

    if (fichiers.containsKey('xl/workbook.xml')) return _xlsx(fichiers.keys, contenu);
    if (fichiers.containsKey('xl/workbook.bin')) throw FichierRefuse.ancienExcel;
    final ods = contenu('content.xml');
    if (ods != null && ods.contains('<office:spreadsheet')) return _ods(ods);
    if (fichiers.keys.any((n) => n.startsWith('index/') && n.endsWith('.iwa') || n == 'index.zip')) throw FichierRefuse.numbers;
    if (fichiers.keys.any((n) => n.endsWith('.csv'))) throw FichierRefuse.archive;
    throw FichierRefuse.inconnu;
  }

  static List<FeuilleLue> _xlsx(Iterable<String> chemins, String? Function(String) contenu) {
    final chaines = _chainesPartagees(contenu('xl/sharedStrings.xml'));
    final styles = _styles(contenu('xl/styles.xml'));

    // Les feuilles dans l'ordre où la personne les voit, sans celles qu'elle a masquées.
    final cibles = <String, String>{};
    for (final e in parseEvents(contenu('xl/_rels/workbook.xml.rels') ?? '')) {
      if (e is XmlStartElementEvent && e.localName == 'Relationship') {
        final cible = _attribut(e, 'Target') ?? '';
        cibles[_attribut(e, 'Id') ?? ''] = cible.startsWith('/') ? cible.substring(1) : 'xl/$cible';
      }
    }
    var en1904 = false;
    final feuilles = <(String, String)>[];
    for (final e in parseEvents(contenu('xl/workbook.xml') ?? '')) {
      if (e is! XmlStartElementEvent) continue;
      if (e.localName == 'workbookPr') en1904 = const {'1', 'true'}.contains(_attribut(e, 'date1904'));
      if (e.localName != 'sheet' || (_attribut(e, 'state') ?? 'visible') != 'visible') continue;
      final chemin = cibles[_attribut(e, 'id')];
      if (chemin != null && chemin.contains('worksheets/')) feuilles.add((_attribut(e, 'name') ?? '', chemin));
    }
    if (feuilles.isEmpty) {
      // Un générateur qui oublie ses liens : les feuilles comme elles viennent.
      final trouvees = chemins.where((c) => c.startsWith('xl/worksheets/') && c.endsWith('.xml')).toList()..sort();
      feuilles.addAll([for (final (i, c) in trouvees.indexed) ('Feuille ${i + 1}', c)]);
    }
    return [
      for (final (nom, chemin) in feuilles)
        if (contenu(chemin) case final xml?) FeuilleLue(nom, _feuilleXlsx(xml, chaines, styles, en1904)),
    ];
  }

  /// Les textes du classeur, rangés une fois pour toutes ; les cases n'en gardent que le rang. Un texte écrit en
  /// plusieurs polices (« Château **Latour** ») est en plusieurs morceaux, mais ne compte que pour un.
  static List<String> _chainesPartagees(String? xml) {
    if (xml == null) return const [];
    final chaines = <String>[];
    final texte = StringBuffer();
    var dansT = false, phonetique = false;
    for (final e in parseEvents(xml)) {
      if (e is XmlStartElementEvent) {
        if (e.localName == 'si') {
          texte.clear();
          if (e.isSelfClosing) chaines.add('');
        } else if (e.localName == 't') {
          dansT = !e.isSelfClosing;
        } else if (e.localName == 'rPh') {
          phonetique = !e.isSelfClosing;
        }
      } else if (e is XmlEndElementEvent) {
        if (e.localName == 'si') chaines.add(_propre(texte.toString()));
        if (e.localName == 't') dansT = false;
        if (e.localName == 'rPh') phonetique = false;
      } else if (dansT && !phonetique) {
        texte.write(_texteDe(e));
      }
    }
    return chaines;
  }

  /// Ce que dit le style d'une case : son nombre est une date ou un prix, son texte est barré.
  static List<_Style> _styles(String? xml) {
    if (xml == null) return const [];
    final codes = <int, String>{};
    final polices = <bool>[];
    final styles = <_Style>[];
    var dansLesCases = false, dansLesPolices = false;
    for (final e in parseEvents(xml)) {
      if (e is XmlEndElementEvent && e.localName == 'cellXfs') dansLesCases = false;
      if (e is XmlEndElementEvent && e.localName == 'fonts') dansLesPolices = false;
      if (e is! XmlStartElementEvent) continue;
      switch (e.localName) {
        case 'numFmt':
          codes[int.tryParse(_attribut(e, 'numFmtId') ?? '') ?? -1] = _attribut(e, 'formatCode') ?? '';
        case 'fonts':
          dansLesPolices = !e.isSelfClosing;
        case 'font' when dansLesPolices:
          polices.add(false);
        case 'strike' when dansLesPolices && polices.isNotEmpty:
          polices.last = !const {'0', 'false'}.contains(_attribut(e, 'val'));
        case 'cellXfs':
          dansLesCases = !e.isSelfClosing;
        case 'xf' when dansLesCases:
          final id = int.tryParse(_attribut(e, 'numFmtId') ?? '') ?? 0;
          final format = _formatDe(id, codes[id]);
          final police = int.tryParse(_attribut(e, 'fontId') ?? '') ?? -1;
          styles.add((date: format.date, monnaie: format.monnaie, barre: _au(polices, police) ?? false));
      }
    }
    return styles;
  }

  static ({bool date, String monnaie}) _formatDe(int id, String? code) {
    if (code == null) {
      return (date: (id >= 14 && id <= 17) || id == 22 || (id >= 27 && id <= 36) || (id >= 50 && id <= 58), monnaie: '');
    }
    // « [$€-40C] » : le symbole d'abord, puis tout ce qui n'est pas du format (textes, couleurs, langue).
    final symbole = RegExp(r'\[\$([^\-\]]*)').firstMatch(code)?.group(1) ?? '';
    final nu = code.replaceAll(RegExp(r'\[[^\]]*\]|"[^"]*"|\\.'), '').toLowerCase();
    final date = nu.contains('y') || (nu.contains('d') && nu.contains('m'));
    final monnaie = [
      for (final m in const ['€', '£', 'CHF', r'$'])
        if (symbole.contains(m) || code.replaceAll(RegExp(r'\[[^\]]*\]'), '').contains(m)) m,
    ];
    return (date: date, monnaie: monnaie.isEmpty ? '' : monnaie.first);
  }

  static List<LigneLue> _feuilleXlsx(String xml, List<String> chaines, List<_Style> styles, bool en1904) {
    final cases = <int, Map<int, String>>{};
    final barrees = <int, int>{};
    final fusions = <String>[];
    final valeur = StringBuffer(), enLigne = StringBuffer();
    var ligne = 0, colonne = -1, type = '', style = -1;
    var dansV = false, dansT = false, phonetique = false;

    void poser() {
      final brut = valeur.toString().trim();
      final lu = switch (type) {
        's' => _au(chaines, int.tryParse(brut) ?? -1) ?? '',
        'inlineStr' => _propre(enLigne.toString()),
        'str' => _propre(brut),
        'b' => brut == '1' ? 'oui' : 'non',
        'e' => '', // #N/A, #REF! : une formule cassée ne dit rien
        'd' => brut.length >= 10 ? brut.substring(0, 10) : brut,
        _ => _nombre(brut, _au(styles, style), en1904),
      };
      if (lu.isEmpty || colonne >= _colonnesAuPlus) return;
      (cases[ligne] ??= {})[colonne] = lu;
      if (_au(styles, style)?.barre ?? false) barrees[ligne] = (barrees[ligne] ?? 0) + 1;
    }

    for (final e in parseEvents(xml)) {
      if (e is XmlStartElementEvent) {
        switch (e.localName) {
          case 'row':
            ligne = int.tryParse(_attribut(e, 'r') ?? '') ?? ligne + 1;
            colonne = -1;
          case 'c':
            final ref = _attribut(e, 'r');
            colonne = ref == null ? colonne + 1 : _colonneDe(ref);
            type = _attribut(e, 't') ?? 'n';
            style = int.tryParse(_attribut(e, 's') ?? '') ?? -1;
            valeur.clear();
            enLigne.clear();
          case 'v':
            dansV = !e.isSelfClosing;
          case 't':
            dansT = !e.isSelfClosing;
          case 'rPh':
            phonetique = !e.isSelfClosing;
          case 'mergeCell':
            fusions.add(_attribut(e, 'ref') ?? '');
        }
      } else if (e is XmlEndElementEvent) {
        switch (e.localName) {
          case 'v':
            dansV = false;
          case 't':
            dansT = false;
          case 'rPh':
            phonetique = false;
          case 'c':
            poser();
        }
      } else if (dansV) {
        valeur.write(_texteDe(e));
      } else if (dansT && !phonetique) {
        enLigne.write(_texteDe(e));
      }
    }
    for (final f in fusions) {
      final bornes = RegExp(r'^([A-Z]+)(\d+):([A-Z]+)(\d+)$').firstMatch(f);
      if (bornes == null) continue;
      _etendre(cases, _colonneDe(bornes.group(1)!), int.parse(bornes.group(2)!), int.parse(bornes.group(4)!));
    }
    return _lignes(cases, barrees);
  }

  /// « Bourgogne » dans une case fusionnée sur douze lignes : vrai pour les douze.
  static void _etendre(Map<int, Map<int, String>> cases, int colonne, int debut, int fin) {
    final valeur = cases[debut]?[colonne];
    if (valeur == null || fin <= debut || fin - debut > 5000) return;
    for (var l = debut + 1; l <= fin; l++) {
      cases[l]?.putIfAbsent(colonne, () => valeur);
    }
  }

  static List<FeuilleLue> _ods(String xml) {
    final feuilles = <FeuilleLue>[];
    var cases = <int, Map<int, String>>{};
    var barrees = <int, int>{};
    var fusions = <(int, int, int)>[];
    final stylesBarres = <String>{}, stylesMasques = <String>{};
    var styleDecrit = '', masquee = false, barre = false;
    var nom = '';
    var ligne = 0, colonne = 0, repeteLigne = 1, repeteCase = 1, enHauteur = 1, annotation = 0;
    var dansP = 0;
    String? valeur;
    final texte = StringBuffer();

    void poser() {
      final lu = valeur ?? _propre(texte.toString());
      if (lu.isNotEmpty) {
        for (var i = 0; i < repeteCase && colonne + i < _colonnesAuPlus; i++) {
          (cases[ligne] ??= {})[colonne + i] = lu;
          if (barre) barrees[ligne] = (barrees[ligne] ?? 0) + 1;
        }
        if (enHauteur > 1) fusions.add((colonne, ligne, ligne + enHauteur - 1));
      }
      colonne += repeteCase;
    }

    for (final e in parseEvents(xml)) {
      if (e is XmlStartElementEvent) {
        switch (e.qualifiedName) {
          case 'style:style':
            styleDecrit = _attribut(e, 'name') ?? '';
          case 'style:table-properties':
            if (_attribut(e, 'display') == 'false') stylesMasques.add(styleDecrit);
          case 'style:text-properties':
            if (!const {null, 'none'}.contains(_attribut(e, 'text-line-through-style'))) stylesBarres.add(styleDecrit);
          case 'table:table':
            nom = _attribut(e, 'name') ?? '';
            masquee = stylesMasques.contains(_attribut(e, 'style-name'));
            cases = {};
            barrees = {};
            fusions = [];
            ligne = 0;
          case 'table:table-row':
            ligne++;
            colonne = 0;
            repeteLigne = int.tryParse(_attribut(e, 'number-rows-repeated') ?? '') ?? 1;
            if (e.isSelfClosing) ligne += repeteLigne - 1;
          case 'table:table-cell' || 'table:covered-table-cell':
            repeteCase = int.tryParse(_attribut(e, 'number-columns-repeated') ?? '') ?? 1;
            enHauteur = int.tryParse(_attribut(e, 'number-rows-spanned') ?? '') ?? 1;
            barre = stylesBarres.contains(_attribut(e, 'style-name'));
            texte.clear();
            final v = _attribut(e, 'value');
            valeur = switch (_attribut(e, 'value-type')) {
              'float' || 'percentage' => _nombre(v ?? '', null, false),
              'currency' => _nombre(v ?? '', (date: false, monnaie: _symbole(_attribut(e, 'currency')), barre: false), false),
              'date' => (_attribut(e, 'date-value') ?? '').split('T').first,
              'boolean' => _attribut(e, 'boolean-value') == 'true' ? 'oui' : 'non',
              _ => null,
            };
            if (e.isSelfClosing) poser();
          case 'office:annotation':
            if (!e.isSelfClosing) annotation++;
          case 'text:p':
            if (texte.isNotEmpty) texte.write(' ');
            if (!e.isSelfClosing) dansP++;
          case 'text:s' || 'text:tab' || 'text:line-break':
            texte.write(' ');
        }
      } else if (e is XmlEndElementEvent) {
        switch (e.qualifiedName) {
          case 'table:table-cell' || 'table:covered-table-cell':
            poser();
          case 'table:table-row':
            // Une ligne répétée : la même bouteille notée plusieurs fois, ou mille lignes vides au bas de la feuille.
            final modele = cases[ligne];
            if (modele != null) {
              for (var i = 1; i < repeteLigne && i < 1000; i++) {
                cases[ligne + i] = Map.of(modele);
                if (barrees[ligne] case final n?) barrees[ligne + i] = n;
              }
            }
            ligne += repeteLigne - 1;
          case 'office:annotation':
            annotation--;
          case 'text:p':
            dansP--;
          case 'table:table':
            for (final (c, debut, fin) in fusions) {
              _etendre(cases, c, debut, fin);
            }
            if (!masquee) feuilles.add(FeuilleLue(nom, _lignes(cases, barrees)));
        }
      } else if (dansP > 0 && annotation == 0) {
        texte.write(_texteDe(e));
      }
    }
    return feuilles;
  }

  /// Le classeur en XML d'Excel 2003, que des logiciels écrivent encore sous « .xls ».
  static List<FeuilleLue> _xml2003(String xml) {
    final feuilles = <FeuilleLue>[];
    final styles = <String, _Style>{};
    var cases = <int, Map<int, String>>{};
    var barrees = <int, int>{};
    var fusions = <(int, int, int)>[];
    var prises = <(int, int)>{};
    var decrit = '', nom = '', visible = '', ligne = 0, colonne = -1, enLargeur = 0, enHauteur = 0, commentaires = 0;
    _Style? style;
    String? type;
    var dansVisible = false;
    final texte = StringBuffer();
    int entier(XmlStartElementEvent e, String attribut) => int.tryParse(_attribut(e, attribut) ?? '') ?? 0;

    for (final e in parseEvents(xml)) {
      if (e is XmlStartElementEvent) {
        switch (e.localName) {
          case 'Style':
            decrit = _attribut(e, 'ID') ?? '';
            styles[decrit] = (date: false, monnaie: '', barre: false);
          case 'NumberFormat':
            final code = _attribut(e, 'Format') ?? '';
            final monnaie = code == 'Euro Currency' ? '€' : _formatDe(-1, code).monnaie;
            styles[decrit] = (date: false, monnaie: monnaie, barre: styles[decrit]?.barre ?? false);
          case 'Font' when const {'1', 'true'}.contains(_attribut(e, 'StrikeThrough')):
            styles[decrit] = (date: false, monnaie: styles[decrit]?.monnaie ?? '', barre: true);
          case 'Worksheet':
            nom = _attribut(e, 'Name') ?? '';
            cases = {};
            barrees = {};
            fusions = [];
            prises = {};
            ligne = 0;
            visible = '';
          case 'Row':
            ligne = _attribut(e, 'Index') == null ? ligne + 1 : entier(e, 'Index');
            colonne = -1;
            enLargeur = 0;
          case 'Cell':
            if (_attribut(e, 'Index') != null) {
              colonne = entier(e, 'Index') - 1;
            } else {
              // LibreOffice saute sans le dire la place d'une case fusionnée venue de plus haut.
              do {
                colonne += 1 + enLargeur;
                enLargeur = 0;
              } while (prises.contains((ligne, colonne)));
            }
            enLargeur = entier(e, 'MergeAcross');
            enHauteur = entier(e, 'MergeDown');
            for (var l = 1; l <= enHauteur && l < 1000; l++) {
              prises.addAll([for (var c = 0; c <= enLargeur && c < _colonnesAuPlus; c++) (ligne + l, colonne + c)]);
            }
            style = styles[_attribut(e, 'StyleID')];
          case 'Comment' when !e.isSelfClosing:
            commentaires++;
          case 'Data' when commentaires == 0 && !e.isSelfClosing:
            type = _attribut(e, 'Type') ?? 'String';
            texte.clear();
          case 'Visible':
            dansVisible = !e.isSelfClosing;
        }
      } else if (e is XmlEndElementEvent) {
        switch (e.localName) {
          case 'Comment':
            commentaires--;
          case 'Visible':
            dansVisible = false;
          case 'Data' when type != null:
            final brut = texte.toString().trim();
            final lu = switch (type) {
              'Number' => _nombre(brut, style, false),
              'DateTime' => brut.split('T').first,
              'Boolean' => brut == '1' ? 'oui' : 'non',
              'Error' => '',
              _ => _propre(brut),
            };
            type = null;
            if (lu.isEmpty || colonne < 0 || colonne >= _colonnesAuPlus) continue;
            (cases[ligne] ??= {})[colonne] = lu;
            if (style?.barre ?? false) barrees[ligne] = (barrees[ligne] ?? 0) + 1;
            if (enHauteur > 0) fusions.add((colonne, ligne, ligne + enHauteur));
          case 'Worksheet':
            for (final (c, debut, fin) in fusions) {
              _etendre(cases, c, debut, fin);
            }
            if (!visible.contains('Hidden')) feuilles.add(FeuilleLue(nom, _lignes(cases, barrees)));
        }
      } else if (type != null) {
        texte.write(_texteDe(e));
      } else if (dansVisible) {
        visible += _texteDe(e);
      }
    }
    return feuilles;
  }

  /// Une page web enregistrée sous « .xls », comme l'exportent bien des sites : chaque tableau est une feuille.
  static List<FeuilleLue> _html(String page, String nom) {
    final tableaux = <_Tableau>[], ouverts = <_Tableau>[];
    void finirLaCase(_Tableau t) {
      if (!t.dansUneCase) return;
      t.dansUneCase = false;
      final lu = _propre(const XmlDefaultEntityMapping.html().decode(t.texte.toString()));
      if (t.enHauteur > 1) {
        // Les lignes suivantes n'écrivent pas cette case : leurs places commencent après elle.
        for (var l = 1; l < t.enHauteur && l < 1000; l++) {
          t.prises.addAll([for (var c = 0; c < t.enLargeur; c++) (t.ligne + l, t.colonne + c)]);
        }
        t.fusions.add((t.colonne, t.ligne, t.ligne + t.enHauteur - 1));
      }
      if (lu.isNotEmpty && t.colonne < _colonnesAuPlus) {
        (t.cases[t.ligne] ??= {})[t.colonne] = lu;
        if (t.barre) t.barrees[t.ligne] = (t.barrees[t.ligne] ?? 0) + 1;
      }
      t.colonne += t.enLargeur;
    }

    var fin = 0;
    for (final m in _baliseHtml.allMatches(page)) {
      final t = ouverts.lastOrNull;
      if (t != null && t.dansUneCase) t.texte.write(page.substring(fin, m.start));
      fin = m.end;
      final balise = m.group(3)?.toLowerCase(), attributs = m.group(4) ?? '';
      if (balise == 'table' && m.group(2) == '') {
        ouverts.add(_Tableau());
        tableaux.add(ouverts.last);
      }
      if (t == null || balise == null) continue;
      final ouvre = m.group(2) == '';
      switch (balise) {
        case 'table' when !ouvre:
          finirLaCase(t);
          ouverts.removeLast();
        case 'tr':
          finirLaCase(t);
          if (ouvre) {
            t.ligne++;
            t.colonne = 0;
          }
        case 'td' || 'th':
          finirLaCase(t);
          if (!ouvre) continue;
          int etendue(String a) => (int.tryParse(RegExp('$a\\s*=\\s*["\']?(\\d+)', caseSensitive: false).firstMatch(attributs)?.group(1) ?? '') ?? 1).clamp(1, 5000);
          while (t.prises.contains((t.ligne, t.colonne))) {
            t.colonne++;
          }
          t
            ..dansUneCase = true
            ..enHauteur = etendue('rowspan')
            ..enLargeur = etendue('colspan')
            ..barre = attributs.contains('line-through')
            ..texte.clear();
        case 'br' || 'p' || 'div' || 'li':
          t.texte.write(' ');
        case 's' || 'strike' || 'del' when ouvre:
          t.barre = true;
        case _ when attributs.contains('line-through'):
          t.barre = true;
      }
    }
    for (final t in tableaux) {
      finirLaCase(t);
      for (final (c, debut, fin) in t.fusions) {
        _etendre(t.cases, c, debut, fin);
      }
    }
    final pleins = [for (final t in tableaux) if (t.cases.isNotEmpty) t];
    return [for (final (i, t) in pleins.indexed) FeuilleLue(pleins.length == 1 ? nom : '$nom ${i + 1}', _lignes(t.cases, t.barrees))];
  }

  /// Un fichier qui commence par une balise n'est pas une liste au fil de la plume.
  static final _balise = RegExp(r'^\s*<[?!a-z]', caseSensitive: false);
  static final _baliseHtml = RegExp(r'<!--[\s\S]*?-->|<(style|script|title|xml|comment)\b[\s\S]*?</\1\s*>|<(/?)([a-z][a-z0-9:]*)\b([^>]*)>', caseSensitive: false);

  /// Du texte aussi, mais d'un autre métier : un document Word enregistré en RTF, une page en un seul fichier, du JSON,
  /// des contacts.
  static final _pasUneListe = RegExp(r'^\s*(\{\\rtf|MIME-Version:|BEGIN:V|\{\s*"|\[\s*[\{\[])');

  static List<LigneLue> _lignes(Map<int, Map<int, String>> cases, Map<int, int> barrees) {
    final numeros = cases.keys.toList()..sort();
    return [
      for (final n in numeros)
        if (cases[n]!.isNotEmpty)
          LigneLue(
            n,
            [for (var c = 0, fin = cases[n]!.keys.reduce((a, b) => a > b ? a : b); c <= fin; c++) cases[n]![c] ?? ''],
            // La plupart de ses cases : un seul mot barré corrige une faute, il ne vide pas une bouteille.
            barree: (barrees[n] ?? 0) * 2 > cases[n]!.length,
          ),
    ];
  }

  static LigneLue _ligne(int numero, List<String> cases) => LigneLue(numero, [for (final c in cases) _propre(c)]);

  /// Nul hors de la liste : une case sans style porte -1.
  static T? _au<T>(List<T> liste, int i) => i >= 0 && i < liste.length ? liste[i] : null;

  static String? _attribut(XmlStartElementEvent e, String nom) {
    for (final a in e.attributes) {
      if (a.localName == nom) return a.value;
    }
    return null;
  }

  static String _texteDe(XmlEvent e) => switch (e) {
        XmlTextEvent(:final value) => value,
        XmlCDATAEvent(:final value) => value,
        _ => '',
      };

  /// « AB12 » → 27 : la colonne, comptée de zéro.
  static int _colonneDe(String ref) {
    var n = 0;
    for (final c in ref.toUpperCase().codeUnits) {
      if (c < 0x41 || c > 0x5A) break;
      n = n * 26 + c - 0x40;
    }
    return n - 1;
  }

  /// Un nombre tel qu'on l'écrirait : « 2005 », « 12.5 », « 45.9 € », ou une date (« 2019-03-12 »).
  static String _nombre(String brut, _Style? format, bool en1904) {
    final n = double.tryParse(brut);
    if (n == null) return _propre(brut);
    if (format != null && format.date && n >= 1 && n < 2958466) {
      return DateTime.utc(1899, 12, 30 + n.floor() + (en1904 ? 1462 : 0)).toIso8601String().substring(0, 10);
    }
    // 0,1 + 0,2 ne fait pas 0,30000000000000004.
    final arrondi = double.parse(n.toStringAsFixed(4));
    final ecrit = arrondi == arrondi.roundToDouble() && arrondi.abs() < 1e15 ? arrondi.toStringAsFixed(0) : '$arrondi';
    return format == null || format.monnaie.isEmpty ? ecrit : '$ecrit ${format.monnaie}';
  }

  static String _symbole(String? code) => switch (code) { 'EUR' => '€', 'GBP' => '£', 'USD' => r'$', final c? => c, _ => '' };

  /// Un texte sur une seule ligne, sans espaces insécables ni doubles.
  static String _propre(String brut) => brut.replaceAll('_x000D_', ' ').replaceAll(_blancs, ' ').trim();
  static final _blancs = RegExp(r'[\s\u00A0\u2007\u202F\uFEFF]+');

  // ─────────────────────────── Le texte et le CSV ───────────────────────────

  /// Le texte d'un fichier, quel que soit l'ordinateur qui l'a écrit : UTF-8, l'« Unicode » d'Excel (UTF-16), le CSV
  /// d'Excel sous Windows (« Ch\x89teau » pour qui le lit mal) ou sous Mac.
  static String decoderTexte(Uint8List octets) {
    if (octets.length >= 2 && octets[0] == 0xFF && octets[1] == 0xFE) return _depuisUtf16(octets, petitBout: true);
    if (octets.length >= 2 && octets[0] == 0xFE && octets[1] == 0xFF) return _depuisUtf16(octets, petitBout: false);
    try {
      final texte = utf8.decode(octets);
      return texte.startsWith('\uFEFF') ? texte.substring(1) : texte;
    } catch (_) {
      // Les lettres accentuées du français, à leur place sous Mac et sous Windows : la plus fréquente décide.
      final mac = octets.where(const {0x8E, 0x8F, 0x88, 0x90, 0x99, 0x9D, 0x8D, 0x94}.contains).length;
      final windows = octets.where(const {0xE9, 0xE8, 0xE0, 0xEA, 0xF4, 0xF9, 0xE7, 0xEE}.contains).length;
      final haut = mac > windows ? _mac : _windows;
      return String.fromCharCodes([for (final o in octets) o < 0x80 ? o : haut.codeUnitAt(o - 0x80)]);
    }
  }

  static String _depuisUtf16(Uint8List octets, {required bool petitBout}) => String.fromCharCodes([
        for (var i = 2; i + 1 < octets.length; i += 2) petitBout ? octets[i] | octets[i + 1] << 8 : octets[i] << 8 | octets[i + 1],
      ]);

  // Les 128 caractères au-delà de l'ASCII, dans l'ordre de chaque système.
  static const _windows = '€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008DŽ\u008F\u0090‘’“”•–—˜™š›œ\u009DžŸ'
      '\u00A0¡¢£¤¥¦§¨©ª«¬\u00AD®¯°±²³´µ¶·¸¹º»¼½¾¿ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞßàáâãäåæçèéêëìíîïðñòóôõö÷øùúûüýþÿ';
  static const _mac = 'ÄÅÇÉÑÖÜáàâäãåçéèêëíìîïñóòôöõúùûü†°¢£§•¶ß®©™´¨≠ÆØ∞±≤≥¥µ∂∑∏π∫ªºΩæø¿¡¬√ƒ≈∆«»…\u00A0ÀÃÕŒœ–—“”‘’÷◊ÿŸ⁄€‹›ﬁﬂ‡·‚„‰'
      'ÂÊÁËÈÍÎÏÌÓÔ\uF8FFÒÚÛÙıˆ˜¯˘˙˚¸˝˛ˇ';

  /// Un CSV tel que la RFC 4180 le décrit, et tel que les tableurs l'écrivent : point-virgule, virgule, tabulation ou
  /// barre, guillemets sur plusieurs lignes, ligne « sep=; » d'Excel. Les lignes vides restent, pour leur numéro.
  static List<List<String>> lireCsv(String texte) {
    if (texte.trim().isEmpty) return const [];
    final annonce = _annonce.firstMatch(texte);
    final separateur = annonce?.group(1) ?? _separateur(texte);
    final lignes = <List<String>>[if (annonce != null) const []];
    var ligne = <String>[];
    final valeur = StringBuffer();
    var entreGuillemets = false;
    void finirLaCase() {
      ligne.add(valeur.toString());
      valeur.clear();
    }

    void finirLaLigne() {
      finirLaCase();
      lignes.add(ligne);
      ligne = <String>[];
    }

    for (var i = annonce?.end ?? 0; i < texte.length; i++) {
      final c = texte[i];
      if (entreGuillemets) {
        if (c != '"') {
          valeur.write(c);
        } else if (i + 1 < texte.length && texte[i + 1] == '"') {
          valeur.write('"');
          i++;
        } else {
          entreGuillemets = false;
        }
      } else if (c == '"' && valeur.toString().trim().isEmpty) {
        valeur.clear();
        entreGuillemets = true;
      } else if (c == separateur) {
        finirLaCase();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < texte.length && texte[i + 1] == '\n') i++;
        finirLaLigne();
      } else {
        valeur.write(c);
      }
    }
    if (valeur.isNotEmpty || ligne.isNotEmpty) finirLaLigne();
    return lignes;
  }

  static final _annonce = RegExp(r'^sep=(.)\r?\n', caseSensitive: false);

  /// Le séparateur qui revient le plus régulièrement sur les premières lignes. À égalité, le point-virgule : dans
  /// « Latour;450,00 », la virgule est celle du prix.
  static String _separateur(String texte) {
    var meilleur = ',';
    var score = 0.0;
    for (final candidat in const [';', '\t', '|', ',']) {
      final parLigne = <int>[0];
      var entreGuillemets = false;
      for (var i = 0; i < texte.length && parLigne.length <= 30; i++) {
        final c = texte[i];
        if (c == '"') entreGuillemets = !entreGuillemets;
        if (entreGuillemets) continue;
        if (c == candidat) parLigne.last++;
        if (c == '\n') parLigne.add(0);
      }
      final comptes = [for (final n in parLigne) if (n > 0) n]..sort();
      if (comptes.isEmpty) continue;
      final median = comptes[comptes.length ~/ 2];
      final reguliers = comptes.where((n) => n == median).length / parLigne.length;
      final s = (median > 6 ? 6 : median) * reguliers;
      if (s > score) {
        score = s;
        meilleur = candidat;
      }
    }
    return meilleur;
  }

  static List<int> _utf16(String s) => [for (final c in s.codeUnits) ...[c & 0xFF, c >> 8]];

  static bool _contient(Uint8List octets, List<int> motif) {
    for (var i = 0; i + motif.length <= octets.length; i++) {
      var j = 0;
      while (j < motif.length && octets[i + j] == motif[j]) {
        j++;
      }
      if (j == motif.length) return true;
    }
    return false;
  }
}

/// Un tableau d'une page web, pendant qu'il se lit. Il peut en contenir un autre.
class _Tableau {
  final cases = <int, Map<int, String>>{};
  final barrees = <int, int>{};
  final fusions = <(int, int, int)>[];

  /// Les places tenues par une case venue d'une ligne plus haut.
  final prises = <(int, int)>{};
  final texte = StringBuffer();
  var ligne = 0, colonne = 0, enHauteur = 1, enLargeur = 1;
  var dansUneCase = false, barre = false;
}
