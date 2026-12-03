// ignore_for_file: avoid_print
import 'dart:io';
import 'package:combat_goblin_prime/modules/m9_index/models/index_bundle.dart';
import 'package:combat_goblin_prime/modules/wahapedia/wahapedia_service.dart';
import 'package:combat_goblin_prime/voice/voice_search_facade.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Question demo', () async {
    final tmp = await Directory.systemTemp.createTemp('cg_demo_');
    final svc = WahapediaService(storageRoot: tmp.path);
    final facade = VoiceSearchFacade();
    final bundles = await svc.fetchAndCache();
    final slots = <String, IndexBundle>{
      for (var i = 0; i < bundles.length; i++) 'slot_$i': bundles[i]
    };

    final questions = [
      // --- Stats ---
      'Mephiston stats',
      'what are the stats for Necron Warriors',
      'Hive Tyrant stats',
      'Dreadnought stats',
      'what is the toughness of Carnifexes',
      'Wraithknight stats',
      // --- Unit rules / abilities ---
      'Mephiston abilities',
      'what are the abilities of Hive Tyrant',
      'Intercessor Squad rules',
      'Necron Warriors abilities',
      'Assault Intercessor Squad abilities',
      // --- Weapons ---
      'Mephiston weapons',
      'Necron Warriors weapons',
      'what are the weapons of Hive Tyrant',
      // --- Named rules ---
      'Bolter Discipline',
      'Synapse',
      'Reanimation Protocols',
      'Deep Strike',
      'Leader',
      // --- General unit queries ---
      'Mephiston',
      'Necron Warriors',
      'Assault Intercessor Squad',
      'Carnifexes',
    ];

    print('\n${"═" * 70}');
    print('  COMBAT GOBLIN — VOICE QUERY RESULTS');
    print('${"═" * 70}\n');

    for (final q in questions) {
      final r = facade.searchText(slots, q);
      print('Q: $q');
      print('A: ${r.spokenSummary}');
      print('');
    }

    svc.dispose();
    await tmp.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
