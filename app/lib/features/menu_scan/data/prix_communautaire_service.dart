import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../domain/indice_prix_marge.dart';

/// Clé de requête stable (par valeur) pour `prixCommunautaireProvider`.
typedef RequetePrixCommunautaire = ({
  String nom,
  String? producteur,
  int? millesime,
  String? wineId,
});

/// Appelle la RPC `public.prix_communautaire_vin(p_wine_id, p_nom, p_producteur, p_millesime)`
/// (0 € d'IA, privacy-safe >= 5 membres non anonymes, format 75 cl, agrégation par clé canonique)
/// avec mémoïsation de session.
class PrixCommunautaireService {
  final SupabaseClient? _supabase;
  final Map<String, PrixCommunautaire?> _cache = {};

  PrixCommunautaireService(this._supabase);

  static final _uuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

  Future<PrixCommunautaire?> consulter({
    required String nom,
    String? producteur,
    int? millesime,
    String? wineId,
  }) async {
    final cleanNom = nom.trim();
    final validWineId = (wineId != null && _uuid.hasMatch(wineId)) ? wineId : null;
    if (cleanNom.length < 3 && validWineId == null) return null;

    final cle = '${cleanNom.toLowerCase()}|${(producteur ?? '').trim().toLowerCase()}|${millesime ?? ''}|${validWineId ?? ''}';
    if (_cache.containsKey(cle)) return _cache[cle];

    final client = _supabase;
    final user = client?.auth.currentUser;
    if (client == null || user == null || user.isAnonymous) return null;

    try {
      final res = await client.rpc('prix_communautaire_vin', params: {
        'p_wine_id': validWineId,
        'p_nom': cleanNom.isEmpty ? null : cleanNom,
        'p_producteur': (producteur ?? '').trim().isEmpty ? null : producteur!.trim(),
        'p_millesime': millesime,
      });
      final prix = PrixCommunautaire.fromJson(res);
      _cache[cle] = prix;
      return prix;
    } catch (_) {
      return null;
    }
  }
}

final prixCommunautaireServiceProvider = Provider<PrixCommunautaireService>((ref) {
  ref.watch(monIdentifiantProvider);
  SupabaseClient? client;
  try {
    client = ref.watch(supabaseProvider);
  } catch (_) {
    client = null;
  }
  return PrixCommunautaireService(client);
});

final prixCommunautaireProvider =
    FutureProvider.family<PrixCommunautaire?, RequetePrixCommunautaire>((ref, req) {
  return ref.watch(prixCommunautaireServiceProvider).consulter(
        nom: req.nom,
        producteur: req.producteur,
        millesime: req.millesime,
        wineId: req.wineId,
      );
});
