import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/widgets/chatmelier_loader.dart';
import 'package:chatmelier/shared/widgets/chatmelier_waiting_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ChatmelierWaitingStage et ChatmelierLoader suivent la locale anglaise même si Langue.code vaut fr', (tester) async {
    Langue.code = 'fr';
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Column(
            children: [
              ChatmelierWaitingStage.compact(
                mascotte: Mascotte.detective,
                phrases: [Phrase('Le détective cherche…', 'The detective is searching…')],
              ),
              ChatmelierLoader.detective(size: 64),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('The detective is searching…'), findsOneWidget);
    expect(find.text('Chatmelier is examining the label...'), findsOneWidget);
    expect(find.text('Le détective cherche…'), findsNothing);
    expect(find.text('Chatmelier examine l\'étiquette...'), findsNothing);
  });
}
