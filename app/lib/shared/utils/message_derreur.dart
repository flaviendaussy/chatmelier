import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/offline/data/coupure_reseau.dart';
import '../services/fonctions_ia.dart';
import 'app_logger.dart';
import 'langue.dart';

/// Une erreur déjà dite pour la personne : sa phrase se montre telle quelle.
class ErreurDite implements Exception {
  final String phrase;

  const ErreurDite(this.phrase);

  @override
  String toString() => phrase;
}

/// Une erreur, dite à la personne : une phrase qu'elle peut comprendre, jamais une exception.
///
/// Axel, le 29/11, lisait « PostgrestException(message: insert or update on table "cellars"
/// violates foreign key constraint… ». Une erreur montrée laisse aussi toujours une trace : le
/// partage de cave par lien a été cassé des mois sans une ligne dans les journaux, parce que
/// l'écran la montrait sans la noter.
String messageDErreur(Object erreur) {
  final (phrase, coupure) = _phrase(erreur);
  AppLogger.warning('ERREUR_MONTREE', '${coupure ? 'réseau : ' : ''}$erreur');
  return phrase;
}

(String, bool) _phrase(Object e) {
  if (e is ErreurDite) return (e.phrase, false);
  if (e is LimiteIaAtteinte) return (e.message(), false);
  if (e is TimeoutException || estUneCoupureReseau(e)) {
    return (tr('pas de réseau, ou un réseau trop lent. Réessayez dans un instant.', 'no connection, or too slow. Try again in a moment.'), true);
  }
  if (e is PostgrestException) {
    final code = e.code ?? '';
    if (code == '23503') {
      return (tr('votre compte n\'est pas complet. Fermez et rouvrez l\'app, puis réessayez.', 'your account isn\'t complete. Close and reopen the app, then try again.'), false);
    }
    if (code == '42501' || e.message.contains('row-level security')) {
      return (tr('vous n\'avez pas le droit de faire cela ici.', 'you\'re not allowed to do this here.'), false);
    }
    if (code == '23505') return (tr('cela existe déjà.', 'this already exists.'), false);
    if (code.startsWith('PGRST30')) {
      return (tr('votre session vient d\'être renouvelée. Réessayez.', 'your session has just been renewed. Try again.'), false);
    }
  }
  if (e is AuthException) {
    return (tr('la connexion a échoué. Réessayez.', 'sign-in failed. Try again.'), false);
  }
  return (
    tr('quelque chose n\'a pas marché. Réessayez ; si cela recommence, secouez le téléphone pour nous le dire.',
        'something went wrong. Try again; if it keeps happening, shake your phone to tell us.'),
    false,
  );
}
