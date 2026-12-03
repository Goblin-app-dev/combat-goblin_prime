import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:combat_goblin_prime/ui/downloads/faction_picker_screen.dart';
import 'package:combat_goblin_prime/ui/import/import_session_controller.dart';
import 'package:combat_goblin_prime/ui/import/import_session_provider.dart';

void main() {
  group('FactionPickerScreen: acceptance test 2 — no "library" visible in UI',
      () {
    testWidgets(
        'no rendered text contains "library" when faction display names are clean',
        (WidgetTester tester) async {
      final factions = [
        const FactionOption(displayName: 'Tyranids', factionId: 'fac_tyranids'),
        const FactionOption(
            displayName: 'Chaos Knights', factionId: 'fac_chaos_knights'),
        const FactionOption(displayName: 'Orks', factionId: 'fac_orks'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: ImportSessionProvider(
            controller: ImportSessionController(),
            child: FactionPickerScreen(
              slotIndex: 0,
              factions: factions,
            ),
          ),
        ),
      );

      // Collect every Text widget rendered on screen and assert none contain
      // "library" (case-insensitive).
      final renderedTexts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .toList();

      for (final text in renderedTexts) {
        expect(
          text.toLowerCase(),
          isNot(contains('library')),
          reason: 'Rendered text "$text" must not contain "library"',
        );
      }
    });
  });
}
