// ignore_for_file: avoid_print
import 'dart:io';
import 'package:combat_goblin_prime/modules/wahapedia/wahapedia_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('data quality: UnitDoc characteristics, weaponDocRefs, ruleDocRefs', () async {
    final tmp = await Directory.systemTemp.createTemp('cg_dq_');
    final svc = WahapediaService(storageRoot: tmp.path);
    final bundles = await svc.fetchAndCache();

    // Find Space Marines bundle
    final smBundle = bundles.firstWhere((b) => b.packId == 'wahapedia_SM',
        orElse: () => bundles.first);
    print('Bundle: ${smBundle.packId}');
    print('Units: ${smBundle.units.length}  Weapons: ${smBundle.weapons.length}  Rules: ${smBundle.rules.length}');

    // Find Intercessor Squad
    final intercessor = smBundle.units
        .where((u) => u.name.toLowerCase().contains('intercessor squad'))
        .toList();
    print('\nIntercessor Squad units: ${intercessor.length}');
    for (final u in intercessor.take(1)) {
      print('  name: ${u.name}');
      print('  characteristics (${u.characteristics.length}): ${u.characteristics.map((c) => "${c.name}=${c.valueText}").join(", ")}');
      print('  weaponDocRefs: ${u.weaponDocRefs.length}');
      print('  ruleDocRefs: ${u.ruleDocRefs.length}');

      if (u.weaponDocRefs.isNotEmpty) {
        final w = smBundle.weaponByDocId(u.weaponDocRefs.first);
        print('  First weapon: ${w?.name} → ${w?.characteristics.map((c) => "${c.name}=${c.valueText}").join(", ")}');
      }
      if (u.ruleDocRefs.isNotEmpty) {
        final r = smBundle.ruleByDocId(u.ruleDocRefs.first);
        print('  First rule: ${r?.name} → ${r?.description.substring(0, r.description.length.clamp(0, 80))}...');
      }
    }

    // Mephiston if present
    final meph = smBundle.units.where((u) => u.name.toLowerCase().contains('mephiston')).toList();
    if (meph.isNotEmpty) {
      final u = meph.first;
      print('\nMephiston: ${u.characteristics.map((c) => "${c.name}=${c.valueText}").join(", ")}');
      print('  weaponDocRefs: ${u.weaponDocRefs.length}  ruleDocRefs: ${u.ruleDocRefs.length}');
    }

    svc.dispose();
    await tmp.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
