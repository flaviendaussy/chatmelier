// Axel, 29/11 : « lors de la création de la cave, un message Erreur s'affiche en second plan ».
// Une erreur se lit dans le dialogue, en clair, et laisse toujours une trace.

import 'dart:async';

import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/cellar/domain/cellar.dart';
import 'package:chatmelier/features/cellar/presentation/create_cellar_dialog.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/utils/message_derreur.dart';
import 'package:chatmelier/shared/widgets/erreur_dans_le_dialogue.dart';
import 'package:chatmelier/shared/widgets/messages_devant.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Caves extends CellarRepository {
  _Caves() : super(SupabaseClient('https://t.supabase.co', 'c', authOptions: const AuthClientOptions(autoRefreshToken: false)));

  Object? panne = const PostgrestException(
      message: 'insert or update on table "cellars" violates foreign key constraint "cellars_owner_id_fkey"', code: '23503');

  @override
  Future<Cellar> createCellar({
    required String name,
    String? nickname,
    String? locationName,
    String? description,
    double? latitude,
    double? longitude,
    String? wifiSsid,
    int radiusMeters = 300,
    String storageCondition = 'cellar_cool',
    double? storageTempC,
  }) async {
    if (panne != null) throw panne!;
    return Cellar(id: 'c1', name: name, ownerId: 'u', createdAt: DateTime(2026, 11, 29));
  }
}

void main() {
  testWidgets('créer une cave : l\'erreur se lit dans le dialogue, sans jargon, et on réessaie', (t) async {
    await t.binding.setSurfaceSize(const Size(480, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final caves = _Caves();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [cellarRepositoryProvider.overrideWithValue(caves), sharedPreferencesInstanceProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
                onPressed: () => montrerAvecMessages(c, builder: (_) => const CreateCellarDialog()), child: const Text('ouvrir')),
          ),
        ),
      ),
    ));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, 'Chez Axel');
    final creer = find.byWidgetPredicate((w) => w is FilledButton || w is ElevatedButton).last;
    await t.tap(creer);
    await t.pumpAndSettle();
    expect(find.byType(ErreurDansLeDialogue), findsOneWidget);
    expect(find.textContaining('PostgrestException'), findsNothing);
    expect(find.textContaining('foreign key'), findsNothing);
    caves.panne = null;
    await t.tap(creer);
    await t.pumpAndSettle();
    expect(find.byType(ErreurDansLeDialogue), findsNothing);
    expect(find.textContaining('Chez Axel'), findsOneWidget, reason: 'la cave est créée, le partage est proposé');
  });

  testWidgets('un message lancé d\'un dialogue passe devant, et toucher le voile ferme', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => montrerAvecMessages(c,
                builder: (ctx) => AlertDialog(
                      title: const Text('Dialogue'),
                      actions: [
                        TextButton(
                            onPressed: () => ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Message'))),
                            child: const Text('dire')),
                      ],
                    )),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    await t.tap(find.text('dire'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Message').hitTestable(), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.text('Dialogue'), findsNothing);
  });

  test('chaque erreur a sa phrase, aucune ne montre une exception', () {
    final cas = <Object>[
      const PostgrestException(message: 'x violates foreign key', code: '23503'),
      const PostgrestException(message: 'new row violates row-level security policy', code: '42501'),
      const PostgrestException(message: 'duplicate key', code: '23505'),
      const PostgrestException(message: 'JWT issued at future', code: 'PGRST303'),
      const AuthException('invalid'),
      TimeoutException('x'),
      Exception('SocketException: Failed host lookup'),
      StateError('Bad state'),
    ];
    final phrases = cas.map(messageDErreur).toList();
    for (final p in phrases) {
      expect(p, isNot(matches(RegExp(r'Exception|PGRST|violates|SocketException|Bad state|\d{5}'))), reason: p);
    }
    expect(phrases[5], phrases[6], reason: 'deux coupures, une phrase');
    expect(phrases.toSet().length, 7);
  });
}
