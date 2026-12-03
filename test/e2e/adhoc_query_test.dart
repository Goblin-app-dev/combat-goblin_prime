// ignore_for_file: avoid_print
import 'dart:io';
import 'package:combat_goblin_prime/modules/m9_index/models/index_bundle.dart';
import 'package:combat_goblin_prime/modules/wahapedia/wahapedia_service.dart';
import 'package:combat_goblin_prime/voice/voice_search_facade.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Ad-hoc query tests', () {
    late Directory tmpDir;
    late WahapediaService service;
    late VoiceSearchFacade facade;
    late Map<String, IndexBundle> slots;

    setUpAll(() async {
      tmpDir = await Directory.systemTemp.createTemp('cg_adhoc_');
      service = WahapediaService(storageRoot: tmpDir.path);
      facade = VoiceSearchFacade();
      print('\nFetching Wahapedia data...');
      final bundles = await service.fetchAndCache();
      print('Loaded ${bundles.length} factions.\n');
      slots = {for (var i = 0; i < bundles.length; i++) 'slot_$i': bundles[i]};
    });

    tearDownAll(() async {
      service.dispose();
      await tmpDir.delete(recursive: true);
    });

    void query(String q) {
      final r = facade.searchText(slots, q);
      print('Query: "$q"');
      print('  Summary: ${r.spokenSummary}');
      for (final e in r.entities.take(3)) {
        print('  • ${e.groupKey} (${e.variants.length} variants)');
        for (final v in e.variants.take(2)) {
          print('      ${v.displayName}');
        }
      }
      print('');
    }

    test('unit name lookups', () {
      query('Dreadnought');
      query('Captain');
      query('Terminator');
      query('Mephiston');
      query('Land Raider');
      query('Intercessor Squad');
      query('Rhino');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('xenos unit lookups', () {
      query('Carnifex');
      query('Necron Warriors');
      query('Ork Boyz');
      query('Wraithknight');
      query('Hive Tyrant');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('single-stat queries', () {
      query('what is the toughness of Carnifexes');
      query('what is the movement of Mephiston');
      query('wounds of Necron Warriors');
      query('save of Carnifex');
      query('leadership of Intercessor Squad');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('single-ability returns description', () {
      query('Necron Warriors abilities');
      query('Assault Intercessor Squad abilities');
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
