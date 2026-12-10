import 'package:flutter/material.dart';

import '../../sommelier/domain/guest_matcher_engine.dart';
import '../domain/menu_wine.dart';
import '../domain/questions_par_axe.dart';
import '../domain/table_matchmaker.dart';
import '../../../shared/utils/langue.dart';

/// Le matchmaker de la table : quelques questions par axe (rouge ou pas, tannique ou pas, frais ou pas…),
/// comme le matchmaker seul — plus un vin après l'autre (retour du 07/12). Rien n'est écarté : les réponses
/// deviennent un avis sur chacun des [candidats], que le consensus pèse comme avant.
///
/// Rend les avis (clé du vin → avis), même si l'on ferme avant la fin : deux réponses aident déjà la
/// table. Fermer sans avoir répondu rend les avis d'avant.
class TableMatchmakerSheet extends StatefulWidget {
  final List<MenuWine> candidats;
  final GuestProfile moi;
  final Map<String, AvisDeTable> avisDeja;
  final bool isFr;

  const TableMatchmakerSheet({
    super.key,
    required this.candidats,
    required this.moi,
    required this.isFr,
    this.avisDeja = const {},
  });

  static Future<Map<String, AvisDeTable>?> show(
    BuildContext context, {
    required List<MenuWine> candidats,
    required GuestProfile moi,
    required bool isFr,
    Map<String, AvisDeTable> avisDeja = const {},
  }) =>
      showModalBottomSheet<Map<String, AvisDeTable>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        // Le glissement fermerait la feuille sans rendre les avis déjà donnés : la croix,
        // le retour et « Voir le choix de la table » les rendent tous.
        enableDrag: false,
        builder: (_) => TableMatchmakerSheet(candidats: candidats, moi: moi, isFr: isFr, avisDeja: avisDeja),
      );

  @override
  State<TableMatchmakerSheet> createState() => _TableMatchmakerSheetState();
}

class _TableMatchmakerSheetState extends State<TableMatchmakerSheet> {
  final Map<String, ReponseDAxe> _reponses = {};
  late QuestionDAxe? _question = QuestionsParAxe.prochaine(widget.candidats, _reponses);
  double _glisse = 0;

  static const _or = Color(0xFFD4AF37);
  static const _bordeaux = Color(0xFF8B1E3F);

  /// Les avis que valent les réponses ; ceux d'avant tant qu'on n'a rien répondu.
  Map<String, AvisDeTable> get _avis =>
      _reponses.isEmpty ? widget.avisDeja : QuestionsParAxe.avisSurLesVins(widget.candidats, _reponses);

  void _repondre(ReponseDAxe r) {
    final q = _question;
    if (q == null) return;
    setState(() {
      _reponses[q.id] = r;
      _question = QuestionsParAxe.prochaine(widget.candidats, _reponses);
      _glisse = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fr = widget.isFr;
    final q = _question;
    // La barre avance d'une question sur le maximum ; elle se remplit quand il n'y a plus rien à demander.
    final avancee = q == null ? 1.0 : _reponses.length / QuestionsParAxe.nombreMax;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (aPop, _) {
        if (!aPop) Navigator.of(context).pop(_avis);
      },
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        decoration: const BoxDecoration(
          color: Color(0xFF1A1322),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.how_to_vote_rounded, color: _or),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trSi(fr, 'Donner son avis', 'Give your view'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                  ),
                  IconButton(
                    tooltip: trSi(fr, 'Fermer', 'Close'),
                    icon: const Icon(Icons.close, color: Colors.white54),
                    onPressed: () => Navigator.of(context).pop(_avis),
                  ),
                ],
              ),
              Text(
                trSi(fr, 'Rien n\'est écarté : vos réponses rapprochent ou éloignent chaque vin, et la table trouve celui qui plaira à tous.',
                    'Nothing is ruled out: your answers bring each wine closer or push it away, and the table finds the one everyone enjoys.'),
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: avancee, color: _or, backgroundColor: Colors.white12),
              const SizedBox(height: 16),
              if (q == null) ..._merci(fr) else ..._carteDeLaQuestion(q, fr),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _carteDeLaQuestion(QuestionDAxe q, bool fr) {
    // Glisser à droite : oui ; à gauche : non (comme le matchmaker seul).
    const seuil = 90.0;
    final carte = Container(
      key: const ValueKey('question-d-axe'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF251C30),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _glisse > 20
              ? const Color(0xFF2E7D32)
              : _glisse < -20
                  ? const Color(0xFFC62828)
                  : q.couleur.withValues(alpha: 0.6),
          width: 1.5,
        ),
      ),
      child: Column(
        children: [
          Icon(q.icone, color: q.couleur, size: 40),
          const SizedBox(height: 10),
          Text(
            q.titre.dans(fr),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
          ),
          const SizedBox(height: 6),
          Text(
            q.sousTitre.dans(fr),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
        ],
      ),
    );
    return [
      Text(
        trSi(fr, 'Question {n}', 'Question {n}', {'n': _reponses.length + 1}),
        style: const TextStyle(color: _or, fontSize: 12, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      GestureDetector(
        onHorizontalDragUpdate: (d) => setState(() => _glisse += d.delta.dx),
        onHorizontalDragEnd: (_) {
          if (_glisse > seuil) {
            _repondre(ReponseDAxe.oui);
          } else if (_glisse < -seuil) {
            _repondre(ReponseDAxe.non);
          } else {
            setState(() => _glisse = 0);
          }
        },
        child: Transform.translate(
          offset: Offset(_glisse, 0),
          child: Transform.rotate(angle: _glisse / 1200, child: carte),
        ),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('reponse-non'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF616161),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _repondre(ReponseDAxe.non),
              icon: const Icon(Icons.close, size: 18),
              label: Text(trSi(fr, 'Non', 'No'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('reponse-oui'),
              style: FilledButton.styleFrom(
                backgroundColor: _bordeaux,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _repondre(ReponseDAxe.oui),
              icon: const Icon(Icons.favorite, size: 18),
              label: Text(trSi(fr, 'Oui', 'Yes'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      Center(
        child: TextButton(
          key: const ValueKey('reponse-peu-importe'),
          onPressed: () => _repondre(ReponseDAxe.peuImporte),
          child: Text(trSi(fr, 'Peu importe', 'Don\'t mind'), style: const TextStyle(color: Colors.white54)),
        ),
      ),
    ];
  }

  List<Widget> _merci(bool fr) => [
        const Center(child: Icon(Icons.check_circle, color: _or, size: 48)),
        const SizedBox(height: 10),
        Center(
          child: Text(
            _reponses.isEmpty
                ? trSi(fr, 'Pas de question à poser sur cette carte.', 'No question to ask about this list.')
                : trSi(fr, 'Merci ! Vos réponses partent à la table.', 'Thanks! Your answers are on their way to the table.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(
            trSi(fr, 'Le classement de la table se met à jour avec les avis de chacun.', 'The table\'s ranking updates with everyone\'s views.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _bordeaux, padding: const EdgeInsets.symmetric(vertical: 12)),
            onPressed: () => Navigator.of(context).pop(_avis),
            child: Text(trSi(fr, 'Voir le choix de la table', 'See the table\'s choice')),
          ),
        ),
      ];
}
