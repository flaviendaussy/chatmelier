import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/note_sur_dix.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../journal/data/degustation_rapide.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/fin_de_soiree.dart';

/// La note donnée, et la dégustation qui la porte au journal (nulle quand elle n'y entre pas encore).
typedef NoteDonnee = ({double note, String? idDegustation});

/// « Notez-le d'un geste » (V2.3 · E2) : la bouteille choisie par la table, notée par
/// chacun sur son téléphone. Une note sur 10 suffit ; « vous en reprendriez ? » est facultatif.
///
/// Rend `null` si la personne referme sans noter.
class NoteDUnGesteSheet extends ConsumerStatefulWidget {
  final VinChoisi vin;
  final String restaurant;
  final List<String> convives;

  /// Faux pour l'hôte d'une dégustation à plusieurs : sa bouteille entre à son journal quand il la sort de sa cave,
  /// avec cette note. L'écrire ici la compterait deux fois.
  final bool auJournal;

  /// Sa note d'avant, et la dégustation qu'elle a déjà au journal : changer d'avis corrige cette ligne-là.
  final double? note;
  final String? idDegustation;

  const NoteDUnGesteSheet({
    super.key,
    required this.vin,
    required this.restaurant,
    this.convives = const [],
    this.auJournal = true,
    this.note,
    this.idDegustation,
  });

  static Future<NoteDonnee?> show(
    BuildContext context, {
    required VinChoisi vin,
    required String restaurant,
    List<String> convives = const [],
    bool auJournal = true,
    double? note,
    String? idDegustation,
  }) {
    return showModalBottomSheet<NoteDonnee>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NoteDUnGesteSheet(
        vin: vin,
        restaurant: restaurant,
        convives: convives,
        auJournal: auJournal,
        note: note,
        idDegustation: idDegustation,
      ),
    );
  }

  @override
  ConsumerState<NoteDUnGesteSheet> createState() => _NoteDUnGesteSheetState();
}

class _NoteDUnGesteSheetState extends ConsumerState<NoteDUnGesteSheet> {
  static const _or = Color(0xFFD4AF37);
  late double? _note = widget.note;
  String? _racheter;
  bool _enCours = false;

  Future<void> _enregistrer() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final note = _note;
    if (note == null || _enCours) return;
    if (!widget.auJournal) return Navigator.pop(context, (note: note, idDegustation: null));
    setState(() => _enCours = true);
    final v = widget.vin;
    final degustation = VinBuDehors(
      nom: v.nom,
      producteur: v.producteur,
      millesime: v.millesime,
      couleur: v.couleur,
      note: note,
      lieu: widget.restaurant,
      convives: widget.convives,
      convivesApprennent: false,
      racheter: _racheter,
    );
    try {
      final service = conteneur.read(degustationRapideProvider);
      final deja = widget.idDegustation;
      if (deja != null) await service.renoter(deja, degustation);
      final id = deja ?? (await service.enregistrer(degustation)).id;
      conteneur.invalidate(tastingLogProvider);
      conteneur.invalidate(tasteProfilesListProvider);
      if (mounted) Navigator.pop(context, (note: note, idDegustation: id));
    } catch (e, pile) {
      AppLogger.error('TABLE', 'Note d\'un geste non enregistrée', e, pile);
      if (!mounted) return;
      setState(() => _enCours = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('La note n\'a pas pu être enregistrée : réessayez.', 'The rating could not be saved: try again.')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = [
      ('yes', tr('Oui', 'Yes')),
      ('maybe', tr('Peut-être', 'Maybe')),
      ('no', tr('Non', 'No')),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF1B1622),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: _or, width: 1.2)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            tr('Le {vin}, ce soir', '{vin}, tonight', {'vin': widget.vin.libelle}),
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            widget.auJournal
                ? tr('Un geste suffit : votre palais en tiendra compte.', 'One tap is enough: your palate will learn from it.')
                : tr('Votre note entrera au journal quand vous sortirez la bouteille de votre cave.',
                    'Your rating goes into your journal when you take the bottle out of your cellar.'),
            style: const TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          const SizedBox(height: 18),
          NoteSurDix(note: _note, onNote: (n) => setState(() => _note = n), surFondSombre: true),
          // Là d'emblée : si elle n'arrivait qu'avec la note, la feuille grandirait et le curseur remonterait sous le doigt.
          if (widget.auJournal) ...[
            const SizedBox(height: 18),
            Text(
              tr('Vous en reprendriez ?', 'Would you have it again?'),
              style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final (id, libelle) in options)
                  ChoiceChip(
                    label: Text(libelle),
                    selected: _racheter == id,
                    selectedColor: _or.withValues(alpha: 0.3),
                    onSelected: (oui) => setState(() => _racheter = oui ? id : null),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF8B1E3F),
                foregroundColor: Colors.white,
                // Lisible aussi tant que rien n'est noté : la feuille est sombre même en thème clair.
                disabledBackgroundColor: const Color(0xFF8B1E3F).withValues(alpha: 0.35),
                disabledForegroundColor: Colors.white60,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: _note == null || _enCours ? null : _enregistrer,
              icon: _enCours
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check_rounded),
              label: Text(tr('Enregistrer', 'Save')),
            ),
          ),
        ],
      ),
    );
  }
}
