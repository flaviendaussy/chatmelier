import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../domain/vin_partage.dart';

/// Écran ouvert depuis un lien de partage de vin (`https://chatmelier.github.io/vin/?d=...` ou
/// `/#/vin?d=...`). Permet d'enregistrer le vin en 1 tap dans sa liste d'envies (ou de se
/// connecter / créer un compte avant d'y revenir automatiquement avec `?auto=1`).
class VinPartageScreen extends ConsumerStatefulWidget {
  final String? donneesBrutes;
  final bool enregistrerAuto;

  const VinPartageScreen({
    super.key,
    required this.donneesBrutes,
    this.enregistrerAuto = false,
  });

  @override
  ConsumerState<VinPartageScreen> createState() => _VinPartageScreenState();
}

class _VinPartageScreenState extends ConsumerState<VinPartageScreen> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFD4AF37);

  late final VinPartage? _vin;
  bool _enCours = false;
  bool _ajoute = false;
  bool _autoTente = false;

  @override
  void initState() {
    super.initState();
    _vin = VinPartage.decoder(widget.donneesBrutes);
    if (widget.enregistrerAuto && _vin != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _essayerEnregistrementAuto());
    }
  }

  Future<void> _essayerEnregistrementAuto() async {
    final vin = _vin;
    if (_autoTente || !mounted || vin == null) return;
    _autoTente = true;
    final uid = ref.read(monIdentifiantProvider);
    if (uid == null || uid.isEmpty) return;
    final existantes = await ref.read(enviesProvider.future).catchError((_) => const <EnvieVin>[]);
    if (!mounted) return;
    if (_dejaDansEnvies(existantes, vin)) {
      setState(() => _ajoute = true);
      return;
    }
    await _enregistrerDansEnvies();
  }

  bool _dejaDansEnvies(List<EnvieVin> liste, VinPartage vin) {
    final nomNorm = vin.nom.trim().toLowerCase();
    final prodNorm = (vin.producteur ?? '').trim().toLowerCase();
    for (final e in liste) {
      if (e.estAchete) continue;
      final eNom = e.nomLibre.trim().toLowerCase();
      final eProd = (e.producteur ?? '').trim().toLowerCase();
      if (eNom == nomNorm && (prodNorm.isEmpty || eProd.isEmpty || eProd == prodNorm)) {
        if (vin.millesime == null || e.millesime == null || e.millesime == vin.millesime) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _enregistrerDansEnvies() async {
    final vin = _vin;
    if (vin == null || _enCours) return;
    final uid = ref.read(monIdentifiantProvider);
    if (uid == null || uid.isEmpty) {
      final raw = widget.donneesBrutes ?? vin.encoder();
      final suite = Uri(path: '/vin', queryParameters: {'d': raw, 'auto': '1'}).toString();
      context.go('/register?suite=${Uri.encodeComponent(suite)}');
      return;
    }
    final messager = ScaffoldMessenger.maybeOf(context);
    setState(() => _enCours = true);
    try {
      await ref.read(enviesRepositoryProvider).ajouter(
            nomLibre: vin.nom,
            producteur: vin.producteur,
            millesime: vin.millesime,
            couleur: vin.type,
            region: vin.appellation ?? vin.region ?? vin.pays,
            source: 'manuel',
            note: vin.notePourEnvie,
            prixCible: vin.prixEstime,
            devise: vin.devise,
          );
      ref.invalidate(enviesProvider);
      if (mounted) {
        setState(() => _ajoute = true);
        messager?.showSnackBar(
          SnackBar(content: Text(tr('Enregistré dans votre liste d\'envies !', 'Saved to your wishlist!'))),
        );
      }
    } catch (e) {
      messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  void _ajouterEnCave() {
    final vin = _vin;
    if (vin == null) return;
    context.push('/review', extra: {
      'path': '',
      'scanResult': vin.enScanResult(),
      'initialScanResult': vin.enScanResult(),
    });
  }

  Color _couleurType(String type) => switch (VinPartage.normaliserType(type)) {
        'white' => _or,
        'rose' => const Color(0xFFD87A96),
        'sparkling' => const Color(0xFFE0C26B),
        'sweet' => const Color(0xFFC98B2B),
        'orange' => const Color(0xFFD47A37),
        _ => _bordeaux,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final uid = ref.watch(monIdentifiantProvider);
    final connecte = uid != null && uid.isNotEmpty;
    final envies = connecte ? (ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[]) : const <EnvieVin>[];

    final vin = _vin;
    final dejaEnEnvie = _ajoute || (vin != null && connecte && _dejaDansEnvies(envies, vin));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            if (router != null && router.canPop()) {
              router.pop();
            } else {
              context.go(connecte ? '/' : '/login');
            }
          },
        ),
        title: Text(tr('Vin partagé', 'Shared wine')),
      ),
      body: vin == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.wine_bar_outlined, size: 54, color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(height: 14),
                    Text(
                      tr('Ce lien de vin semble incomplet ou expiré.', 'This wine link looks incomplete or invalid.'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () => context.go(connecte ? '/' : '/login'),
                      child: Text(tr('Aller sur Chatmelier', 'Go to Chatmelier')),
                    ),
                  ],
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  children: [
                    // Bandeau « Partagé par »
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: _or.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: _or.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.card_giftcard_rounded, size: 15, color: _or),
                              const SizedBox(width: 6),
                              Text(
                                vin.partagePar != null
                                    ? tr('Recommandé par {nom}', 'Recommended by {nom}', {'nom': vin.partagePar})
                                    : tr('Recommandé par un ami', 'Recommended by a friend'),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _or),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Carte éditoriale du vin
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1726) : Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: _or.withValues(alpha: 0.42), width: 1.2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _couleurType(vin.type).withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: _couleurType(vin.type).withValues(alpha: 0.55)),
                                ),
                                child: Text(
                                  VinPartage.libelleType(vin.type),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? Colors.white : _couleurType(vin.type),
                                  ),
                                ),
                              ),
                              if (vin.millesime != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  '${vin.millesime}',
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ],
                              const Spacer(),
                              if (vin.note != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: _or.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '★ ${aUneDecimale(vin.note!)}/10',
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _or),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            vin.nom,
                            style: GoogleFonts.playfairDisplay().copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                              height: 1.15,
                            ),
                          ),
                          if (vin.producteur != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              vin.producteur!,
                              style: theme.textTheme.titleMedium?.copyWith(color: _or, fontWeight: FontWeight.w600),
                            ),
                          ],
                          if (vin.origine.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Icon(Icons.location_on_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    vin.origine,
                                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (vin.cepages.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final g in vin.cepages)
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(g, style: const TextStyle(fontSize: 12)),
                                  ),
                              ],
                            ),
                          ],
                          if (vin.prixEstime != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              tr(
                                'Prix indicatif : ≈ {p} {c}',
                                'Estimated price: ≈ {p} {c}',
                                {'p': vin.prixEstime!.round(), 'c': vin.devise},
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                          if (vin.message != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: _or.withValues(alpha: 0.09),
                                borderRadius: BorderRadius.circular(14),
                                border: const Border(left: BorderSide(color: _or, width: 3)),
                              ),
                              child: Text(
                                guillemets(vin.message!),
                                style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic, height: 1.4),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Action principale : Ajouter à la liste d'envies
                    if (dejaEnEnvie)
                      Container(
                        key: const Key('vin_partage_enregistre'),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.green.withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.bookmark_added_rounded, color: Colors.green, size: 24),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                tr('Ce vin est dans votre liste d\'envies !', 'This wine is on your wishlist!'),
                                style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.green),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      FilledButton.icon(
                        key: const Key('vin_partage_ajouter_envie'),
                        onPressed: _enCours ? null : _enregistrerDansEnvies,
                        style: FilledButton.styleFrom(
                          backgroundColor: _bordeaux,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 52),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: _enCours
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.bookmark_add_rounded, size: 20),
                        label: Text(
                          connecte
                              ? tr('Enregistrer dans mes envies', 'Save to my wishlist')
                              : tr('Créer un compte & enregistrer en envies', 'Create an account & save to wishlist'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      ),

                    const SizedBox(height: 10),

                    if (connecte)
                      OutlinedButton.icon(
                        key: const Key('vin_partage_ajouter_cave'),
                        onPressed: _ajouterEnCave,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.add_circle_outline_rounded, size: 19),
                        label: Text(tr('Ajouter directement à ma cave', 'Add directly to my cellar')),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: () {
                          final raw = widget.donneesBrutes ?? vin.encoder();
                          final suite = Uri(path: '/vin', queryParameters: {'d': raw, 'auto': '1'}).toString();
                          context.go('/login?suite=${Uri.encodeComponent(suite)}');
                        },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.login_rounded, size: 19),
                        label: Text(tr('J\'ai déjà un compte · Me connecter', 'I already have an account · Sign in')),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
