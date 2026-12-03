import 'dart:collection';

import 'package:combat_goblin_prime/modules/m3_wrap/models/node_ref.dart';
import 'package:combat_goblin_prime/modules/m9_index/m9_index.dart';

import 'models/wahapedia_models.dart';

// Sentinel NodeRef for docs not originating from BSD XML.
const _kNoNode = NodeRef(-1);
const _kWahapediaSource = 'wahapedia';

/// Builds an [IndexBundle] directly from merged Wahapedia + MFM data,
/// bypassing the M1–M5 BSD XML pipeline entirely.
///
/// Input: a [WahapediaFaction] whose points have already been overridden
/// by the MFM via [DataMerger]. Output: an [IndexBundle] ready for M10
/// search and the voice pipeline.
class IndexBuilder {
  /// Builds an [IndexBundle] from [faction].
  ///
  /// [packId] is used as the bundle identifier — typically
  /// `'wahapedia_${faction.factionId}'`.
  IndexBundle build(WahapediaFaction faction, {String? packId}) {
    final id = packId ?? 'wahapedia_${faction.factionId}';
    final now = DateTime.now();

    final units = <UnitDoc>[];
    final weapons = <WeaponDoc>[];
    final rules = <RuleDoc>[];

    for (final ds in faction.datasheets.values) {
      final profiles = faction.profiles[ds.id] ?? [];
      final dsWeapons = faction.weapons[ds.id] ?? [];
      final abilities = faction.abilities[ds.id] ?? [];

      // Build WeaponDocs first so we have docIds for UnitDoc.weaponDocRefs.
      final weaponDocIds = <String>[];
      for (final w in dsWeapons) {
        final weaponDocId = 'weapon:${ds.id}_${_slug(w.name)}';
        final weaponDoc = WeaponDoc(
          docId: weaponDocId,
          canonicalKey: _normalise(w.name),
          profileId: '${ds.id}_${_slug(w.name)}',
          name: w.name,
          characteristics: [
            if (w.range.isNotEmpty) _char('Range', w.range),
            _char('A', w.attacks),
            _char(w.isMelee ? 'WS' : 'BS', w.skill),
            _char('S', w.strength),
            _char('AP', w.ap),
            _char('D', w.damage),
          ],
          keywordTokens: _parseKeywords(w.keywordsText),
          ruleDocRefs: const [],
          sourceFileId: _kWahapediaSource,
          sourceNode: _kNoNode,
        );
        weapons.add(weaponDoc);
        weaponDocIds.add(weaponDocId);
      }

      // Build RuleDocs for abilities.
      final ruleDocIds = <String>[];
      for (final ab in abilities) {
        final ruleDocId = 'rule:${ds.id}_${_slug(ab.name)}';
        final ruleDoc = RuleDoc(
          docId: ruleDocId,
          canonicalKey: _normalise(ab.name),
          ruleId: '${ds.id}_${_slug(ab.name)}',
          name: ab.name,
          description: ab.description,
          sourceFileId: _kWahapediaSource,
          sourceNode: _kNoNode,
        );
        rules.add(ruleDoc);
        ruleDocIds.add(ruleDocId);
      }

      // Build UnitDoc — one per datasheet; multiple model variant rows
      // become multiple IndexedCharacteristic groups via name prefix.
      final characteristics = <IndexedCharacteristic>[];
      for (final p in profiles) {
        final prefix = profiles.length > 1 ? '${p.name} ' : '';
        characteristics.addAll([
          _char('${prefix}M', p.m),
          _char('${prefix}T', p.t),
          _char('${prefix}Sv', p.sv),
          _char('${prefix}W', p.w),
          _char('${prefix}Ld', p.ld),
          _char('${prefix}OC', p.oc),
          if (p.invSv != '-' && p.invSv.isNotEmpty)
            _char('${prefix}Inv', p.invSv),
        ]);
      }

      final dsKeywords = faction.keywords[ds.id] ?? [];
      final keywordTokens = dsKeywords.map((k) => k.toLowerCase().trim()).toList();

      final dsCosts = faction.costs[ds.id] ?? [];
      final indexedCosts = dsCosts
          .map((c) => IndexedCost(typeId: 'pts', typeName: 'pts', value: c.points.toDouble()))
          .toList();

      final unitDocId = 'unit:${ds.id}';

      units.add(UnitDoc(
        docId: unitDocId,
        canonicalKey: _normalise(ds.name),
        entryId: ds.id,
        name: ds.name,
        characteristics: characteristics,
        keywordTokens: keywordTokens,
        categoryTokens: [_normalise(faction.factionName)],
        weaponDocRefs: List.unmodifiable(weaponDocIds),
        ruleDocRefs: List.unmodifiable(ruleDocIds),
        costs: indexedCosts,
        sourceFileId: _kWahapediaSource,
        sourceNode: _kNoNode,
      ));
    }

    // Sort all doc lists by docId for deterministic iteration (IndexBundle contract).
    units.sort((a, b) => a.docId.compareTo(b.docId));
    weapons.sort((a, b) => a.docId.compareTo(b.docId));
    rules.sort((a, b) => a.docId.compareTo(b.docId));

    // Build lookup maps.
    final unitKeyToDocIds = SplayTreeMap<String, List<String>>();
    final weaponKeyToDocIds = SplayTreeMap<String, List<String>>();
    final ruleKeyToDocIds = SplayTreeMap<String, List<String>>();
    final keywordToUnitDocIds = SplayTreeMap<String, List<String>>();
    final charNameToDocIds = SplayTreeMap<String, List<String>>();

    for (final u in units) {
      (unitKeyToDocIds[u.canonicalKey] ??= []).add(u.docId);
      for (final kw in u.keywordTokens) {
        (keywordToUnitDocIds[kw] ??= []).add(u.docId);
      }
      for (final c in u.characteristics) {
        (charNameToDocIds[c.name] ??= []).add(u.docId);
      }
    }
    for (final w in weapons) {
      (weaponKeyToDocIds[w.canonicalKey] ??= []).add(w.docId);
    }
    for (final r in rules) {
      (ruleKeyToDocIds[r.canonicalKey] ??= []).add(r.docId);
    }

    return IndexBundle(
      packId: id,
      indexedAt: now,
      units: List.unmodifiable(units),
      weapons: List.unmodifiable(weapons),
      rules: List.unmodifiable(rules),
      unitKeyToDocIds: unitKeyToDocIds,
      weaponKeyToDocIds: weaponKeyToDocIds,
      ruleKeyToDocIds: ruleKeyToDocIds,
      keywordToUnitDocIds: keywordToUnitDocIds,
      characteristicNameToDocIds: charNameToDocIds,
      diagnostics: const [],
      // boundBundle intentionally null — no BSD pipeline in Wahapedia path.
    );
  }

  // --- helpers ---

  static IndexedCharacteristic _char(String name, String value) =>
      IndexedCharacteristic(name: name, typeId: name.toLowerCase(), valueText: value);

  static String _normalise(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ').replaceAll(RegExp(r' +'), ' ').trim();

  static String _slug(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');

  static List<String> _parseKeywords(String raw) {
    if (raw.isEmpty) return const [];
    return raw
        .split(RegExp(r'[,;|]+'))
        .map((k) => k.trim().toLowerCase())
        .where((k) => k.isNotEmpty)
        .toList();
  }
}
