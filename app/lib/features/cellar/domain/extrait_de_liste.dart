import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'lecteur_de_classeur.dart';

/// Un morceau d'une liste, assez fidèle pour se lire aussi mal que le tout (25/12).
///
/// Le 24/12, deux cents lignes sont entrées en cave sous de faux noms, et rien n'en restait pour comprendre. Ce que l'app
/// avait lu n'aurait rien dit : la faute était dans la façon dont le fichier écrit ses cases. L'extrait est donc un vrai
/// fichier du même genre, d'où des lignes sont ôtées sans toucher à celles qui restent, ni à leur numéro.
///
/// Il ne garde que ce qui se relit : ni auteur, ni commentaire, ni formule, ni feuille masquée, ni chemin sur un disque.
class ExtraitDeListe {
  ExtraitDeListe._(this.octets, this.lignes) : texte = base64.encode(const GZipEncoder().encodeBytes(octets));

  /// Le petit fichier, à relire avec le même lecteur que le grand.
  final Uint8List octets;

  /// Combien de lignes il garde, toutes feuilles comprises.
  final int lignes;

  /// Le même, serré, pour tenir dans une ligne de journal.
  final String texte;

  static const lignesAuPlus = 50;

  /// L'extrait d'un fichier : ses premières lignes, ses dernières, quelques-unes au hasard, et de celles où l'app hésite
  /// ([aVoir], par feuille). Rien des feuilles [aTaire] : « Fournisseurs », à côté de la cave, n'est pas une liste de vins.
  /// [nom], celui du fichier, sert de nom aux tableaux d'une page web, comme dans le lecteur.
  ///
  /// Nul quand le fichier n'a pas de lignes : un PDF, une photo, l'ancien Excel.
  static ExtraitDeListe? tirer(Uint8List octets,
      {String nom = '', Map<String, Set<int>> aVoir = const {}, Set<String> aTaire = const {}, int auPlus = 18000, Random? hasard}) {
    // Trop lourd, ou trop bavard : on en prend moins. Au bout du compte, trente feuilles n'en donnent pas toutes.
    for (final part in const [10, 5, 2, 1]) {
      final tirage = _Tirage(part, LecteurDeClasseur.nomDeLaListe(nom), aVoir, aTaire, hasard ?? Random());
      final petit = tirage.faire(octets);
      if (petit == null) return null;
      final extrait = ExtraitDeListe._(petit, tirage.gardees);
      if (tirage.gardees > 0 && extrait.texte.length <= auPlus && (tirage.complet || part == 1)) return extrait;
    }
    return null;
  }
}

/// Une rangée dans le fichier : où elle s'écrit, son numéro et s'il y est écrit, sur combien de lignes elle se répète, et
/// combien de ses cases disent quelque chose.
typedef _Rangee = ({int debut, int fin, int numero, bool numerotee, int fois, int pleines});

/// Comment un format écrit une rangée.
class _Ecriture {
  final Iterable<(int, int)> Function(String xml) rangees;

  /// Ce qui n'apparaît que dans une case qui dit quelque chose.
  final RegExp pleine;

  /// Les attributs où il écrit le numéro d'une rangée, et sur combien de lignes elle se répète.
  final String? numero, repete;

  /// Une case à cheval sur plusieurs lignes : combien il en compte après la sienne.
  final RegExp? surPlusieurs;
  final bool compteLaSienne;

  /// Ce qui tient la place de [n] rangées ôtées : les suivantes gardent leur numéro.
  final String Function(int n) place;

  const _Ecriture({required this.rangees, required this.pleine, required this.place, this.numero, this.repete, this.surPlusieurs, this.compteLaSienne = true});
}

/// Un élément entier, avec ce qu'il contient, quel que soit son préfixe.
RegExp _element(String nom) => RegExp('<((?:\\w+:)?)$nom(?=[\\s/>])[^>]*?(?:/>|>[\\s\\S]*?</\\1$nom\\s*>)');

/// La valeur d'un attribut, quels que soient son préfixe et ses guillemets.
String? _attribut(String balise, String nom) {
  final m = RegExp('[\\s:]$nom\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')').firstMatch(balise);
  return m == null ? null : m[1] ?? m[2];
}

String _balise(String element) => element.substring(0, element.indexOf('>') + 1);

/// Un fichier XML réduit à sa racine et à quelques-uns de ses éléments : le reste dit qui l'a écrit, où il est rangé, ce
/// qui s'imprime en haut de ses pages.
String _reduire(String xml, String racine, List<String> elements) {
  final r = RegExp('<((?:\\w+:)?)$racine(?=[\\s>])[^>]*>').firstMatch(xml);
  if (r == null) return '';
  final declaration = RegExp(r'<\?xml\b[^>]*\?>').firstMatch(xml)?[0] ?? '';
  final gardes = [for (final e in elements) for (final m in _element(e).allMatches(xml)) m[0]!];
  return '$declaration${r[0]}${gardes.join()}</${r[1]}$racine>';
}

final _excel = _Ecriture(
  rangees: (xml) => _element('row').allMatches(xml).map((m) => (m.start, m.end)),
  pleine: RegExp(r'<(?:\w+:)?(?:v|t)\b[^>/]*>[^<]'),
  numero: 'r',
  place: (n) => '<row/>' * n,
);

final _libreOffice = _Ecriture(
  rangees: (xml) => _element('table-row').allMatches(xml).map((m) => (m.start, m.end)),
  pleine: RegExp(r'<text:p(?:\s[^>/]*)?>(?!</text:p>)'),
  repete: 'number-rows-repeated',
  surPlusieurs: RegExp(r'number-rows-spanned="(\d+)"'),
  place: (n) => '<table:table-row table:number-rows-repeated="$n"><table:table-cell/></table:table-row>',
);

final _excel2003 = _Ecriture(
  rangees: (xml) => _element('Row').allMatches(xml).map((m) => (m.start, m.end)),
  pleine: RegExp(r'<(?:\w+:)?Data\b[^>]*>(?!</)'),
  numero: 'Index',
  surPlusieurs: RegExp(r'MergeDown="(\d+)"'),
  compteLaSienne: false,
  place: (n) => '<Row/>' * n,
);

final _pageWeb = _Ecriture(
  rangees: (page) sync* {
    // Une rangée s'arrête à la suivante, quand la page oublie de la fermer.
    int? debut;
    for (final m in RegExp(r'<(/?)(tr|table)\b[^>]*>', caseSensitive: false).allMatches(page)) {
      final fermee = m[1]!.isNotEmpty && m[2]!.toLowerCase() == 'tr';
      if (debut != null) yield (debut, fermee ? m.end : m.start);
      debut = m[1]!.isEmpty && m[2]!.toLowerCase() == 'tr' ? m.start : null;
    }
    if (debut != null) yield (debut, page.length);
  },
  pleine: RegExp(r'>\s*[^<\s]'),
  surPlusieurs: RegExp(r'\browspan\s*=\s*["' "'" r']?(\d+)', caseSensitive: false),
  place: (n) => '<tr></tr>' * n,
);

class _Tirage {
  _Tirage(this.part, this.nom, this.aVoir, this.aTaire, this.hasard);

  int part;
  final String nom;
  final Map<String, Set<int>> aVoir;
  final Set<String> aTaire;
  final Random hasard;
  int gardees = 0;

  /// Faux quand une feuille n'a rien donné, faute de place.
  bool complet = true;

  /// La feuille qui ferait dépasser le compte n'en donne aucune.
  Set<int> _tenir(Set<int> choisies) {
    if (gardees + choisies.length > ExtraitDeListe.lignesAuPlus) {
      complet = false;
      return const {};
    }
    gardees += choisies.length;
    return choisies;
  }

  /// Le petit fichier. Un octet y vaut un caractère : les accents restent tels que l'ordinateur de la personne les a écrits.
  Uint8List? faire(Uint8List octets) {
    bool commence(List<int> marque) => octets.length > marque.length && [for (final (i, o) in marque.indexed) octets[i] == o].every((x) => x);
    if (commence(const [0x50, 0x4B, 3, 4])) return _archive(octets);
    String eclaircir(String brut) => RegExp(r'^[^\w]*<[?!a-zA-Z]').hasMatch(brut) ? _page(brut) : _texte(brut);
    if (commence(const [0xFF, 0xFE]) || commence(const [0xFE, 0xFF])) {
      final bas = octets[0] == 0xFF ? 0 : 1;
      final brut = String.fromCharCodes([for (var i = 2; i + 1 < octets.length; i += 2) octets[i + bas] | octets[i + 1 - bas] << 8]);
      return Uint8List.fromList([
        ...octets.take(2),
        for (final c in eclaircir(brut).codeUnits) ...bas == 0 ? [c & 0xFF, c >> 8] : [c >> 8, c & 0xFF],
      ]);
    }
    final brut = latin1.decode(octets);
    if (brut.contains('\u0000') || brut.startsWith('%PDF')) return null;
    return latin1.encode(eclaircir(brut));
  }

  // ─────────────────────────── Quelles lignes ───────────────────────────

  Set<int> _choisir(Iterable<({int numero, int pleines})> lignes, Set<int>? aVoir) {
    final pleines = [for (final l in lignes) if (l.pleines > 0) l.numero];
    final choisies = {...pleines.take(part), ...pleines.skip(max(0, pleines.length - part ~/ 2))};
    void tirer(Iterable<int> parmi) => choisies.addAll((parmi.where((n) => !choisies.contains(n)).toList()..shuffle(hasard)).take(part));
    if (aVoir != null) tirer(pleines.where(aVoir.contains));
    tirer(pleines);
    // « BOURGOGNE », seul sur sa ligne, vaut pour toutes celles qui suivent : sans lui, elles se liraient autrement.
    final titres = [for (final l in lignes) if (l.pleines == 1) l.numero];
    if (titres.length * 3 < pleines.length) {
      choisies.addAll([for (final n in choisies) titres.lastWhere((t) => t < n, orElse: () => n)]);
    }
    return choisies;
  }

  /// Le même texte, sans les rangées qu'on ne garde pas. [fusions] : les lignes que lie une case à cheval sur plusieurs ;
  /// [garder] et [entre] : ce qu'on garde d'une rangée, et de ce qui les sépare.
  String _eclaircir(String xml, _Ecriture e, Set<int>? aVoir,
      {List<(int, int)> fusions = const [], String Function(String)? garder, String Function(String)? entre}) {
    final rangees = <_Rangee>[];
    final liees = [...fusions];
    var suivante = 1;
    for (final (debut, fin) in e.rangees(xml)) {
      final entiere = xml.substring(debut, fin), balise = _balise(entiere);
      final ecrit = e.numero == null ? null : int.tryParse(_attribut(balise, e.numero!) ?? '');
      final numero = ecrit ?? suivante;
      final fois = e.repete == null ? 1 : int.tryParse(_attribut(balise, e.repete!) ?? '') ?? 1;
      rangees.add((debut: debut, fin: fin, numero: numero, numerotee: ecrit != null, fois: fois, pleines: e.pleine.allMatches(entiere).length));
      for (final m in e.surPlusieurs?.allMatches(entiere) ?? const <RegExpMatch>[]) {
        liees.add((numero, numero + int.parse(m[1]!) - (e.compteLaSienne ? 1 : 0)));
      }
      suivante = numero + fois;
    }
    final voulues = _choisir(rangees.map((r) => (numero: r.numero, pleines: r.pleines)), aVoir);
    // De bas en haut : la ligne d'où vient une case peut dépendre à son tour d'une case plus haute.
    for (final (debut, fin) in liees..sort((a, b) => b.$1.compareTo(a.$1))) {
      if (voulues.any((n) => n > debut && n <= fin)) voulues.add(debut);
    }
    final choisies = _tenir(voulues);

    final s = StringBuffer();
    var ici = 0;
    suivante = 1;
    for (final r in rangees) {
      final separe = xml.substring(ici, r.debut);
      s.write(entre == null ? separe : entre(separe));
      ici = r.fin;
      if (!choisies.contains(r.numero)) continue;
      if (!r.numerotee && r.numero > suivante) s.write(e.place(r.numero - suivante));
      final entiere = xml.substring(r.debut, r.fin);
      s.write(garder == null ? entiere : garder(entiere));
      suivante = r.numero + r.fois;
    }
    final reste = xml.substring(ici);
    return (s..write(entre == null ? reste : entre(reste))).toString();
  }

  // ─────────────────────────── Un texte, une page web ───────────────────────────

  static final _separateurs = RegExp(r'[;\t|,]');

  String _texte(String brut) {
    // Les lignes comme le lecteur les compte : un retour entre guillemets reste dans sa case.
    final lignes = <String>[];
    const guillemet = 0x22, retour = 0x0D, saut = 0x0A;
    int code(int i) => i < brut.length ? brut.codeUnitAt(i) : -1;
    var debut = 0, entreGuillemets = false, debutDeCase = true;
    for (var i = 0; i < brut.length; i++) {
      final c = code(i);
      if (entreGuillemets) {
        if (c != guillemet) continue;
        code(i + 1) == guillemet ? i++ : entreGuillemets = false;
      } else if (c == guillemet && debutDeCase) {
        entreGuillemets = true;
      } else if (c == saut || c == retour) {
        if (c == retour && code(i + 1) == saut) i++;
        lignes.add(brut.substring(debut, i + 1));
        debut = i + 1;
        debutDeCase = true;
      } else {
        // Point-virgule, virgule, tabulation, barre.
        debutDeCase = c == 0x3B || c == 0x2C || c == 0x09 || c == 0x7C || debutDeCase && c == 0x20;
      }
    }
    if (debut < brut.length) lignes.add(brut.substring(debut));
    final choisies = _tenir(_choisir([
      for (final (i, l) in lignes.indexed) (numero: i + 1, pleines: l.trim().isEmpty ? 0 : (_separateurs.hasMatch(l) ? 2 : 1)),
    ], aVoir.values.firstOrNull));
    return [for (final (i, l) in lignes.indexed) choisies.contains(i + 1) ? _pasTropLongue(l) : l.substring(l.indexOf(_finDeLigne))].join();
  }

  /// Le retour à la ligne, et lui seul : `trimRight` emporterait aussi la moitié d'un « à », dont le second octet est lu
  /// ici comme une espace insécable. Un seul octet orphelin, et tous les accents du fichier se liraient de travers.
  static final _finDeLigne = RegExp(r'[\r\n]*$');

  /// Un guillemet jamais refermé ferait de tout le fichier une seule ligne. On coupe entre deux lettres, pas dans une.
  static String _pasTropLongue(String ligne) {
    if (ligne.length <= 2000) return ligne;
    var fin = 2000;
    while (ligne.codeUnitAt(fin) & 0xC0 == 0x80 && fin > 1996) {
      fin--;
    }
    return '${ligne.substring(0, fin)}\n';
  }

  String _page(String brut) {
    if (brut.contains('urn:schemas-microsoft-com:office:spreadsheet')) {
      final propre = _sansElements(_reduire(brut, 'Workbook', const ['Styles', 'Worksheet']), 'Comment|Names|PageSetup');
      bool masquee(String f) => RegExp(r'Visible>\s*Sheet\w*Hidden').hasMatch(f) || aTaire.contains(_lisible(_attribut(_balise(f), 'Name')));
      _partager(_element('Worksheet').allMatches(propre).where((m) => !masquee(m[0]!)).length);
      return propre.replaceAllMapped(_element('Worksheet'), (m) {
        final feuille = m[0]!;
        if (masquee(feuille)) return '';
        return _eclaircir(feuille, _excel2003, _hesitations(_attribut(_balise(feuille), 'Name')),
            garder: (r) => r.replaceAll(RegExp(r'\s(?:\w+:)?(?:Formula|HRef|HRefScreenTip)="[^"]*"'), ''));
      });
    }
    if (brut.contains('<office:spreadsheet')) return _classeurLibreOffice(brut);
    // D'une page, ses tableaux seulement, chacun avec ses numéros de ligne, et de quoi lire ses accents.
    final nue = brut.replaceAll(RegExp(r'<!--[\s\S]*?-->|<(style|script|title|xml|comment|head)\b[\s\S]*?</\1\s*>', caseSensitive: false), '');
    final accents = RegExp(r'<meta\b[^>]*charset[^>]*>', caseSensitive: false).firstMatch(brut)?[0] ?? '';
    final debuts = [for (final m in RegExp(r'<table\b', caseSensitive: false).allMatches(nue)) m.start, nue.length];
    final tableaux = [
      for (var i = 0; i + 1 < debuts.length; i++)
        if (nue.substring(debuts[i], debuts[i + 1]) case final t when _pageWeb.rangees(t).any((r) => _pageWeb.pleine.hasMatch(t.substring(r.$1, r.$2)))) t,
    ];
    final noms = [for (var i = 1; i <= tableaux.length; i++) tableaux.length == 1 ? nom : '$nom $i'];
    _partager(noms.where((n) => !aTaire.contains(n)).length);
    final gardes = [
      for (final (i, t) in tableaux.indexed)
        if (!aTaire.contains(noms[i]))
          _eclaircir(t, _pageWeb, aVoir[noms[i]],
              garder: _sansAdresses,
              entre: (t) => _sansAdresses(RegExp(r'</?(?:table|thead|tbody)\b[^>]*>', caseSensitive: false).allMatches(t).map((m) => m[0]).join())),
    ];
    return '<html><head>$accents</head><body>${gardes.join()}</body></html>';
  }

  /// Les attributs d'une page web gardent leur nom, pas leur valeur : un lien porte parfois la clé d'un compte. Restent
  /// ceux que le lecteur regarde, une case sur plusieurs lignes et un texte barré.
  static String _sansAdresses(String page) => page.replaceAllMapped(
      RegExp(r'<\w[^>]*>'),
      (m) => m[0]!.replaceAllMapped(RegExp(r'([\w:-]+)\s*=\s*("[^"]*"|' "'[^']*'" r'|[^\s>"' "'" r']+)'), (a) {
            final utile = const {'rowspan', 'colspan'}.contains(a[1]!.toLowerCase()) || a[2]!.contains('line-through');
            return utile ? a[0]! : '${a[1]}=""';
          }));

  static String _sansElements(String xml, String noms) => xml.replaceAll(RegExp('<((?:\\w+:)?(?:$noms))(?=[\\s/>])[^>]*?(?:/>|>[\\s\\S]*?</\\1\\s*>)'), '');

  Set<int>? _hesitations(String? feuille) => aVoir[_lisible(feuille)];

  /// Le nom d'une feuille, encore tel que ses octets l'écrivent : « MillÃ©simes » pour « Millésimes ».
  static String _lisible(String? nom) {
    try {
      return utf8
          .decode(latin1.encode(nom ?? ''))
          .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16)))
          .replaceAll('&apos;', '\'')
          .replaceAll('&quot;', '"')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&');
    } catch (_) {
      return nom ?? '';
    }
  }

  // ─────────────────────────── Un classeur, une archive ───────────────────────────

  Uint8List? _archive(Uint8List octets) {
    final fichiers = {
      for (final f in ZipDecoder().decodeBytes(octets).files)
        if (f.isFile && f.size < 60 * 1024 * 1024) f.name.replaceFirst(RegExp('^/'), ''): f,
    };
    final petite = Archive();
    void ajouter(String nom, String contenu) => petite.addFile(ArchiveFile.bytes(nom, latin1.encode(contenu)));
    String? lire(String nom) {
      final f = fichiers[nom] ?? fichiers[fichiers.keys.where((k) => k.toLowerCase() == nom.toLowerCase()).firstOrNull];
      return f == null ? null : latin1.decode(f.content);
    }

    final contenu = lire('content.xml');
    if (lire('xl/workbook.xml') case final sommaire?) {
      _classeurExcel(sommaire, fichiers.keys, lire, ajouter);
    } else if (contenu != null && contenu.contains('<office:spreadsheet')) {
      const genre = 'application/vnd.oasis.opendocument.spreadsheet';
      ajouter('mimetype', genre);
      ajouter('META-INF/manifest.xml',
          '<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0"><manifest:file-entry manifest:full-path="/" manifest:media-type="$genre"/><manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/></manifest:manifest>');
      ajouter('content.xml', _classeurLibreOffice(contenu));
    } else {
      return null;
    }
    return ZipEncoder().encodeBytes(petite, level: 9);
  }

  /// Un fichier de douze feuilles ne donne pas douze fois plus de lignes.
  void _partager(int feuilles) => part = max(1, part ~/ max(1, feuilles));

  void _classeurExcel(String sommaire, Iterable<String> chemins, String? Function(String) lire, void Function(String, String) ajouter) {
    final liens = lire('xl/_rels/workbook.xml.rels') ?? '';
    ajouter('xl/_rels/workbook.xml.rels', liens);
    if (lire('[Content_Types].xml') case final types?) ajouter('[Content_Types].xml', types);
    if (lire('xl/styles.xml') case final styles?) {
      // Des années de mises en forme pèsent plus que la liste ; ne disent quelque chose que les dates, les prix et le barré.
      ajouter('xl/styles.xml', styles.length < 40000 ? styles : _reduire(styles, 'styleSheet', const ['numFmts', 'fonts', 'cellXfs']));
    }

    // Quelle feuille est dans quel fichier, et lesquelles restent chez la personne : elle les a masquées, ou il n'y a pas
    // de vin dedans.
    final cibles = {
      for (final m in RegExp(r'<(?:\w+:)?Relationship\b[^>]*>').allMatches(liens))
        _attribut(m[0]!, 'Id'): (_attribut(m[0]!, 'Target') ?? '').split('/').last.toLowerCase(),
    };
    final noms = <String, String?>{}, tues = <String>{};
    ajouter('xl/workbook.xml', _reduire(sommaire, 'workbook', const ['workbookPr', 'sheets']).replaceAllMapped(_element('sheet'), (m) {
      final balise = _balise(m[0]!), fichier = cibles[_attribut(balise, 'id')] ?? '', nom = _attribut(balise, 'name');
      noms[fichier] = nom;
      if ((_attribut(balise, 'state') ?? 'visible') == 'visible' && !aTaire.contains(_lisible(nom))) return m[0]!;
      tues.add(fichier);
      return '';
    }));

    final feuilles = [
      for (final c in chemins)
        if (RegExp(r'^xl/worksheets/[^/]+\.xml$', caseSensitive: false).hasMatch(c) && !tues.contains(c.split('/').last.toLowerCase())) c,
    ];
    _partager(feuilles.length);
    final textes = <int>{};
    for (final chemin in feuilles) {
      final xml = lire(chemin)!;
      final fin = RegExp(r'</((?:\w+:)?)sheetData\s*>').firstMatch(xml);
      if (fin == null) continue; // une feuille vide
      final fusions = _element('mergeCells').firstMatch(xml)?[0] ?? '';
      final feuille = _eclaircir(xml.substring(0, fin.end), _excel, _hesitations(noms[chemin.split('/').last.toLowerCase()]),
          fusions: [for (final m in RegExp(r'ref="[A-Z]+(\d+):[A-Z]+(\d+)"').allMatches(fusions)) (int.parse(m[1]!), int.parse(m[2]!))],
          garder: (r) => r.replaceAllMapped(RegExp(r'(<(?:\w+:)?f\b[^>/]*>)[^<]*'), (m) => m[1]!));
      ajouter(chemin, '$feuille$fusions</${fin[1]}worksheet>');
      for (final m in RegExp(r'<(?:\w+:)?c\b((?:[^>/]|/(?!>))*)>([\s\S]*?)</(?:\w+:)?c\s*>').allMatches(feuille)) {
        if (_attribut('<c ${m[1]}>', 't') != 's') continue;
        if (int.tryParse(RegExp(r'<(?:\w+:)?v\b[^>]*>\s*(\d+)').firstMatch(m[2]!)?[1] ?? '') case final n?) textes.add(n);
      }
    }

    if (lire('xl/sharedStrings.xml') case final tous?) {
      // Chaque texte garde son rang et sa forme ; ceux des lignes ôtées perdent leurs mots.
      var rang = -1;
      ajouter('xl/sharedStrings.xml', tous.replaceAllMapped(_element('si'), (m) {
        rang++;
        return textes.contains(rang) ? m[0]! : m[0]!.replaceAllMapped(RegExp(r'(<(?:\w+:)?t\b[^>]*>)[^<]*'), (t) => t[1]!);
      }));
    }
  }

  String _classeurLibreOffice(String xml) {
    // Un fichier « à plat » (.fods) porte aussi son auteur et ses en-têtes de page.
    final nu = _reduire(xml, xml.contains('<office:document-content') ? 'document-content' : 'document', const ['styles', 'automatic-styles', 'body']);
    final propre = _sansElements(nu, 'annotation|forms|tracked-changes|shapes|named-expressions|database-ranges|content-validations');
    final masquees = {
      for (final m in _element('style').allMatches(propre))
        if (m[0]!.contains('table:display="false"')) _attribut(_balise(m[0]!), 'name'),
    };
    final feuille = RegExp(r'<table:table(?=[\s>])[^>]*>[\s\S]*?</table:table\s*>');
    bool masquee(String f) => masquees.contains(_attribut(_balise(f), 'style-name')) || aTaire.contains(_lisible(_attribut(_balise(f), 'name')));
    _partager(feuille.allMatches(propre).where((m) => !masquee(m[0]!)).length);
    return propre.replaceAllMapped(feuille, (m) {
      if (masquee(m[0]!)) return '';
      return _eclaircir(m[0]!, _libreOffice, _hesitations(_attribut(_balise(m[0]!), 'name')),
          garder: (r) => r.replaceAll(RegExp(r'\s(?:table:formula|xlink:href)="[^"]*"'), ''));
    });
  }
}
