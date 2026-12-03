/// End-to-end voice query test.
///
/// Fetches live Wahapedia CSV data from GitHub, builds IndexBundles, then
/// runs VoiceSearchFacade.searchText() — the same code path the app executes
/// after ASR converts speech to text.
///
/// This test verifies the full pipeline from raw CSV → IndexBundle → query
/// result without requiring microphone hardware.
///
/// Run with:
///   flutter test test/e2e/voice_query_e2e_test.dart --reporter expanded
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:combat_goblin_prime/modules/wahapedia/wahapedia_service.dart';
import 'package:combat_goblin_prime/voice/voice_search_facade.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Voice query e2e (live Wahapedia data)', () {
    late Directory tmpDir;
    late WahapediaService service;
    late VoiceSearchFacade facade;

    setUpAll(() async {
      tmpDir = await Directory.systemTemp.createTemp('cg_e2e_');
      service = WahapediaService(storageRoot: tmpDir.path);
      facade = VoiceSearchFacade();
    });

    tearDownAll(() async {
      service.dispose();
      await tmpDir.delete(recursive: true);
    });

    test('Intercessor Squad query returns stat results', () async {
      print('\n[E2E] Fetching Wahapedia CSV data from GitHub...');
      final bundles = await service.fetchAndCache();
      print('[E2E] Fetched ${bundles.length} faction bundles.');
      expect(bundles, isNotEmpty, reason: 'fetchAndCache should return bundles');

      // Load all factions into separate slots — mirrors how the production app
      // searches across every loaded bundle simultaneously.
      final slotBundles = {
        for (var i = 0; i < bundles.length; i++) 'slot_$i': bundles[i],
      };

      print('[E2E] Searching across ${slotBundles.length} faction bundles '
          '(packIds: ${bundles.map((b) => b.packId).take(5).join(', ')}…)');
      const query = 'Intercessor Squad';

      print('[E2E] Querying: "$query"');
      final response = facade.searchText(slotBundles, query);

      print('[E2E] Entities returned: ${response.entities.length}');
      print('[E2E] Spoken summary: "${response.spokenSummary}"');
      for (final entity in response.entities.take(3)) {
        print('[E2E]   Entity group: ${entity.groupKey} '
            '(${entity.variants.length} variants)');
        for (final v in entity.variants.take(2)) {
          print('[E2E]     Variant: ${v.displayName}');
        }
      }

      expect(
        response.entities,
        isNotEmpty,
        reason: 'Voice query "$query" should return at least one entity',
      );
      expect(
        response.entities.any((e) =>
            e.groupKey.toLowerCase().contains('intercessor') ||
            e.variants.any(
              (v) => v.displayName.toLowerCase().contains('intercessor'),
            )),
        isTrue,
        reason: 'At least one result should mention Intercessor',
      );
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
