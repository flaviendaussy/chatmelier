import 'package:intl/intl.dart';

import '../../../../shared/utils/langue.dart';
import '../../../recherche/domain/recherche_de_vin.dart';
import '../../domain/colonnes_de_liste.dart';
import '../../domain/lecteur_de_classeur.dart';
import '../../domain/liste_de_cave.dart';
import '../../domain/vins_connus/vins_connus.dart';

/// Les mots de l'import d'une liste (24/12).
class MotsDeLImport {
  MotsDeLImport._();

  static String nombre(int n) => NumberFormat.decimalPattern(Langue.code).format(n);

  static String vins(int n) => n == 1 ? tr('1 vin', '1 wine') : tr('{n} vins', '{n} wines', {'n': nombre(n)});

  static String bouteilles(int n) => n == 1 ? tr('1 bouteille', '1 bottle') : tr('{n} bouteilles', '{n} bottles', {'n': nombre(n)});

  /// Les couleurs proposées pour un vin ; un alcool a son propre mot.
  static String couleur(String type) {
    final c = RechercheDeVin.libelleDeCouleur(VinsConnus.couleurDe(type) ?? '');
    return c.isEmpty ? tr('Spiritueux', 'Spirits') : c;
  }

  static String colonne(RoleDeColonne r) => switch (r) {
        RoleDeColonne.vin => tr('Nom du vin', 'Wine name'),
        RoleDeColonne.domaine => tr('Domaine', 'Estate'),
        RoleDeColonne.cuvee => tr('Cuvée', 'Cuvée'),
        RoleDeColonne.appellation => tr('Appellation', 'Appellation'),
        RoleDeColonne.classement => tr('Classement', 'Classification'),
        RoleDeColonne.region => tr('Région', 'Region'),
        RoleDeColonne.sousRegion => tr('Sous-région', 'Sub-region'),
        RoleDeColonne.pays => tr('Pays', 'Country'),
        RoleDeColonne.millesime => tr('Millésime', 'Vintage'),
        RoleDeColonne.couleur => tr('Couleur', 'Colour'),
        RoleDeColonne.quantite => tr('Quantité', 'Quantity'),
        RoleDeColonne.quantiteBue => tr('Bouteilles bues', 'Bottles drunk'),
        RoleDeColonne.format => tr('Format', 'Bottle size'),
        RoleDeColonne.prix => tr('Prix d\'une bouteille', 'Price per bottle'),
        RoleDeColonne.prixTotal => tr('Prix du lot', 'Total price'),
        RoleDeColonne.devise => tr('Monnaie', 'Currency'),
        RoleDeColonne.casier => tr('Casier', 'Rack'),
        RoleDeColonne.etagere => tr('Étagère', 'Shelf'),
        RoleDeColonne.position => tr('Position', 'Position'),
        RoleDeColonne.dateDAchat => tr('Date d\'achat', 'Purchase date'),
        RoleDeColonne.lieuDAchat => tr('Lieu d\'achat', 'Bought from'),
        RoleDeColonne.boireDes => tr('À boire dès', 'Drink from'),
        RoleDeColonne.boireAvant => tr('À boire avant', 'Drink by'),
        RoleDeColonne.garde => tr('Période de garde', 'Drinking window'),
        RoleDeColonne.cepages => tr('Cépages', 'Grapes'),
        RoleDeColonne.degre => tr('Degré d\'alcool', 'Alcohol content'),
        RoleDeColonne.commentaire => tr('Notes', 'Notes'),
        RoleDeColonne.autre => tr('Gardée dans les notes', 'Kept in the notes'),
        RoleDeColonne.ignoree => tr('Ne pas importer', 'Don\'t import'),
      };

  /// Pourquoi une feuille attend un appui avant d'être importée.
  static String feuilleAPart(FeuilleAPart raison, String nom) => switch (raison) {
        FeuilleAPart.bues => tr('« {nom} » semble lister des bouteilles déjà bues.', '“{nom}” seems to list bottles already drunk.', {'nom': nom}),
        FeuilleAPart.envies => tr('« {nom} » semble lister des vins à acheter.', '“{nom}” seems to list wines to buy.', {'nom': nom}),
        FeuilleAPart.dejaDansUneAutre =>
          tr('Les vins de « {nom} » sont déjà dans une autre feuille.', 'The wines in “{nom}” are already in another sheet.', {'nom': nom}),
        FeuilleAPart.pasDesVins => tr('« {nom} » ne semble pas lister des vins.', '“{nom}” doesn\'t seem to list wines.', {'nom': nom}),
      };

  /// Ce qu'il faut faire d'un fichier que l'app ne lit pas.
  static String refus(FichierRefuse raison) => switch (raison) {
        FichierRefuse.vide => tr('Ce fichier est vide, ou votre appareil n\'a pas pu l\'ouvrir. Une liste Google Sheets se télécharge d\'abord : Fichier, Télécharger, Microsoft Excel.',
            'This file is empty, or your device couldn\'t open it. A Google Sheets list has to be downloaded first: File, Download, Microsoft Excel.'),
        FichierRefuse.motDePasse => tr('Ce classeur est protégé par un mot de passe. Enregistrez-en une copie sans mot de passe, puis choisissez-la.',
            'This workbook is password-protected. Save a copy without the password, then choose it.'),
        FichierRefuse.ancienExcel => tr('C\'est l\'ancien format d\'Excel (.xls). Ouvrez-le, enregistrez-le en .xlsx, puis choisissez-le.',
            'This is the old Excel format (.xls). Open it, save it as .xlsx, then choose it.'),
        FichierRefuse.numbers => tr('C\'est un document Numbers. Dans Numbers : Fichier, Exporter vers, Excel. Puis choisissez le fichier créé.',
            'This is a Numbers document. In Numbers: File, Export To, Excel. Then choose the new file.'),
        FichierRefuse.archive => tr('C\'est une archive, pas une liste. Celle de Vivino se lit avec le bouton Vivino, plus bas.',
            'This is an archive, not a list. A Vivino archive opens with the Vivino button below.'),
        FichierRefuse.pdf => tr('Un PDF perd les colonnes de votre liste. Choisissez le tableur d\'origine, ou copiez la liste et collez-la ici.',
            'A PDF loses the columns of your list. Choose the original spreadsheet, or copy the list and paste it here.'),
        FichierRefuse.inconnu => tr('Ce n\'est pas une liste que l\'app sait lire. Choisissez un fichier Excel, LibreOffice, CSV ou texte.',
            'This isn\'t a list the app can read. Choose an Excel, LibreOffice, CSV or text file.'),
      };
}
