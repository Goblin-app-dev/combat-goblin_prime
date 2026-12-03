// ignore_for_file: avoid_print
import 'dart:io';
import 'package:combat_goblin_prime/modules/m9_index/models/index_bundle.dart';
import 'package:combat_goblin_prime/modules/wahapedia/wahapedia_service.dart';
import 'package:combat_goblin_prime/voice/voice_search_facade.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Answer quality (live data)', () {
    late Directory tmpDir;
    late WahapediaService service;
    late VoiceSearchFacade facade;
    late Map<String, IndexBundle> slots;

    setUpAll(() async {
      tmpDir = await Directory.systemTemp.createTemp('cg_ans_');
      service = WahapediaService(storageRoot: tmpDir.path);
      facade = VoiceSearchFacade();
      final bundles = await service.fetchAndCache();
      slots = {for (var i = 0; i < bundles.length; i++) 'slot_$i': bundles[i]};
    });

    tearDownAll(() async {
      service.dispose();
      await tmpDir.delete(recursive: true);
    });

    void q(String query) {
      final r = facade.searchText(slots, query);
      print('  Q: "$query"');
      print('  A: ${r.spokenSummary}\n');
    }

    test('stat queries', () {
      print('');
      q('Mephiston stats');
      q('Intercessor Squad stats');
      q('what are the stats for Carnifex');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('ability queries', () {
      print('');
      q('Mephiston abilities');
      q('Intercessor Squad rules');
      q('what are the abilities of Hive Tyrant');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('weapon queries', () {
      print('');
      q('Mephiston weapons');
      q('Land Raider weapons');
      q('Carnifex weapons');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('general queries', () {
      print('');
      q('Mephiston');
      q('Necron Warriors');
      q('Rhino');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('direct rule/weapon lookups', () {
      print('');
      q('Bolter Discipline');
      q('Bolt Pistol');
      q('Psychic Hood');
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
