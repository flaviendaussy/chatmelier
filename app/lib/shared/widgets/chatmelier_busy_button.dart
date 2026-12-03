import 'package:flutter/material.dart';

/// Un bouton qui se verrouille pendant son travail (03/12) : zéro clic mort, zéro double envoi. Tant que
/// l'action tourne, il est désactivé et un anneau fin (16 px) remplace son icône — sans que sa largeur
/// bouge. L'action rend un `Future` : le verrou tombe quand elle finit, même en erreur.
///
/// [occupe] force l'état de l'extérieur (une attente commune à plusieurs boutons d'un écran).
class ChatmelierBusyButton extends StatefulWidget {
  final Future<void> Function()? onPressed;
  final Widget label;
  final Widget? icon;
  final ButtonStyle? style;
  final bool occupe;
  final _Genre _genre;

  const ChatmelierBusyButton({super.key, required this.onPressed, required this.label, this.icon, this.style, this.occupe = false})
      : _genre = _Genre.plein;

  const ChatmelierBusyButton.contour({super.key, required this.onPressed, required this.label, this.icon, this.style, this.occupe = false})
      : _genre = _Genre.contour;

  const ChatmelierBusyButton.texte({super.key, required this.onPressed, required this.label, this.icon, this.style, this.occupe = false})
      : _genre = _Genre.texte;

  @override
  State<ChatmelierBusyButton> createState() => _ChatmelierBusyButtonState();
}

enum _Genre { plein, contour, texte }

/// L'anneau d'attente d'un bouton : fin, 16 px, dans la couleur du texte du bouton.
class AnneauDeBouton extends StatelessWidget {
  final Color? couleur;
  const AnneauDeBouton({super.key, this.couleur});

  @override
  Widget build(BuildContext context) {
    // La place de l'icône du bouton (18 px d'ordinaire) : l'anneau de 16 px y tient sans rien déplacer.
    final place = IconTheme.of(context).size ?? 18;
    return SizedBox.square(
      dimension: place < 16 ? 16 : place,
      child: Center(
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: couleur ?? DefaultTextStyle.of(context).style.color),
        ),
      ),
    );
  }
}

/// La place d'une icône absente : la même largeur, que le bouton travaille ou non.
class _PlaceDIcone extends StatelessWidget {
  const _PlaceDIcone();

  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: IconTheme.of(context).size ?? 18);
}

class _ChatmelierBusyButtonState extends State<ChatmelierBusyButton> {
  bool _enCours = false;

  bool get _occupe => _enCours || widget.occupe;

  Future<void> _appuyer() async {
    final action = widget.onPressed;
    if (action == null || _occupe) return;
    setState(() => _enCours = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.onPressed == null || _occupe ? null : _appuyer;
    // L'icône et l'anneau occupent la même place : le bouton ne change pas de largeur.
    final icone = _occupe ? const AnneauDeBouton() : (widget.icon ?? const _PlaceDIcone());
    final contenu = Semantics(
      button: true,
      enabled: onPressed != null,
      child: widget.label,
    );
    return switch (widget._genre) {
      _Genre.plein => FilledButton.icon(onPressed: onPressed, style: widget.style, icon: icone, label: contenu),
      _Genre.contour => OutlinedButton.icon(onPressed: onPressed, style: widget.style, icon: icone, label: contenu),
      _Genre.texte => TextButton.icon(onPressed: onPressed, style: widget.style, icon: icone, label: contenu),
    };
  }
}
