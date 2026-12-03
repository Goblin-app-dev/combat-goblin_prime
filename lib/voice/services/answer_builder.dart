import 'package:combat_goblin_prime/modules/m9_index/models/index_bundle.dart';
import 'package:combat_goblin_prime/modules/m9_index/models/rule_doc.dart';
import 'package:combat_goblin_prime/modules/m9_index/models/unit_doc.dart';
import 'package:combat_goblin_prime/modules/m9_index/models/weapon_doc.dart';
import 'package:combat_goblin_prime/modules/m10_structured_search/models/search_doc_type.dart';

import '../models/query_intent.dart';
import '../models/spoken_entity.dart';
import 'stat_formatter.dart';

/// Resolves full document content from [IndexBundle] and formats a spoken
/// answer for the user based on the matched entities and [QueryIntent].
///
/// Multi-result policy:
///   1 entity  → full answer per intent
///   2–5       → list names, ask user to be more specific
///   6+        → count only, too many to list
class AnswerBuilder {
  const AnswerBuilder();

  /// Builds a spoken answer for [entities] found in [slotBundles].
  ///
  /// [originalQuery] is used for the "no results" message only.
  /// [specificStat] restricts a stats query to one stat suffix (e.g. 'T').
  String build({
    required List<SpokenEntity> entities,
    required Map<String, IndexBundle> slotBundles,
    required QueryIntent intent,
    required String originalQuery,
    String? specificStat,
  }) {
    if (entities.isEmpty) return 'No results for "$originalQuery".';

    if (entities.length == 1) {
      return _buildSingleAnswer(entities.first, slotBundles, intent,
          specificStat: specificStat);
    }

    if (entities.length <= 5) {
      final names = entities.map((e) => e.displayName).join(', ');
      return 'Found ${entities.length} results: $names. '
          'Say the full name for details.';
    }

    return 'Found ${entities.length} results for "$originalQuery". '
        'Be more specific.';
  }

  String _buildSingleAnswer(
    SpokenEntity entity,
    Map<String, IndexBundle> slotBundles,
    QueryIntent intent, {
    String? specificStat,
  }) {
    final bundle = slotBundles[entity.slotId];
    if (bundle == null) return 'Found ${entity.displayName}.';

    final variant = entity.primaryVariant;

    switch (variant.docType) {
      case SearchDocType.unit:
        final unit = bundle.unitByDocId(variant.docId);
        if (unit == null) return 'Found ${entity.displayName}.';
        return _answerUnit(unit, bundle, intent, specificStat: specificStat);

      case SearchDocType.weapon:
        final weapon = bundle.weaponByDocId(variant.docId);
        if (weapon == null) return 'Found ${entity.displayName}.';
        return _answerWeapon(weapon);

      case SearchDocType.rule:
        final rule = bundle.ruleByDocId(variant.docId);
        if (rule == null) return 'Found ${entity.displayName}.';
        return _answerRule(rule);
    }
  }

  String _answerUnit(UnitDoc unit, IndexBundle bundle, QueryIntent intent,
      {String? specificStat}) {
    switch (intent) {
      case QueryIntent.stats:
        if (specificStat != null) {
          return StatFormatter.formatSingleStat(
              unit.name, unit.characteristics, specificStat);
        }
        return StatFormatter.formatStatBlock(unit.name, unit.characteristics);

      case QueryIntent.weapons:
        final weapons = unit.weaponDocRefs
            .map(bundle.weaponByDocId)
            .whereType<WeaponDoc>()
            .toList();
        if (weapons.isEmpty) return '${unit.name} has no weapon data.';
        final names = weapons.map((w) => w.name).toSet().join(', ');
        return '${unit.name} has ${weapons.length} weapons: $names. '
            'Say a weapon name for its profile.';

      case QueryIntent.abilities:
        final rules = unit.ruleDocRefs
            .map(bundle.ruleByDocId)
            .whereType<RuleDoc>()
            .toList();
        if (rules.isEmpty) return '${unit.name} has no ability data.';
        if (rules.length == 1) return _answerRule(rules.first);
        final names = rules.map((r) => r.name).join(', ');
        return '${unit.name} has ${rules.length} abilities: $names. '
            'Say an ability name for the full description.';

      case QueryIntent.general:
        return _answerGeneral(unit, bundle);
    }
  }

  String _answerGeneral(UnitDoc unit, IndexBundle bundle) {
    final parts = <String>[];

    // Stats (single-model only for general — multi-model is too verbose).
    final byModel = StatFormatter.groupByModel(unit.characteristics);
    if (byModel.length == 1) {
      parts.add(byModel.values.first);
    } else if (byModel.isNotEmpty) {
      parts.add('${byModel.length} model profiles');
    }

    // Weapon names.
    final weaponNames = unit.weaponDocRefs
        .map(bundle.weaponByDocId)
        .whereType<WeaponDoc>()
        .map((w) => w.name)
        .toSet()
        .toList();
    if (weaponNames.isNotEmpty) {
      parts.add('weapons: ${weaponNames.take(3).join(', ')}'
          '${weaponNames.length > 3 ? " and ${weaponNames.length - 3} more" : ""}');
    }

    // Ability names.
    final abilityNames = unit.ruleDocRefs
        .map(bundle.ruleByDocId)
        .whereType<RuleDoc>()
        .map((r) => r.name)
        .toList();
    if (abilityNames.isNotEmpty) {
      parts.add('abilities: ${abilityNames.join(', ')}');
    }

    if (parts.isEmpty) return 'Found ${unit.name}.';
    return '${unit.name}: ${parts.join('. ')}.';
  }

  String _answerWeapon(WeaponDoc weapon) {
    if (weapon.characteristics.isEmpty) return '${weapon.name}: no profile data.';
    final stats = weapon.characteristics
        .map((c) => '${c.name} ${StatFormatter.formatValue(c.valueText)}')
        .join(', ');
    final keywords =
        weapon.keywordTokens.isNotEmpty ? ' [${weapon.keywordTokens.join(', ')}]' : '';
    return '${weapon.name}: $stats$keywords.';
  }

  String _answerRule(RuleDoc rule) {
    final desc = _stripMarkdown(rule.description);
    if (desc.isEmpty) return '${rule.name}: no description available.';
    // Truncate very long descriptions to ~300 chars at a sentence boundary.
    final spoken = _truncate(desc, 300);
    return '${rule.name}: $spoken';
  }

  /// Strips Wahapedia markdown and HTML for clean TTS output.
  static String _stripMarkdown(String text) {
    return text
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<li\s*>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), '') // remaining HTML tags
        .replaceAll(RegExp(r'\*\*'), '')
        .replaceAll(RegExp(r'\^\^'), '')
        .replaceAll(RegExp(r'`'), '')
        .replaceAll(RegExp(r'\[([^\]]+)\]'), r'\1') // [KEYWORD] → KEYWORD
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _truncate(String text, int maxLen) {
    if (text.length <= maxLen) return text;
    // Find last sentence end within maxLen.
    final sub = text.substring(0, maxLen);
    final lastDot = sub.lastIndexOf('.');
    if (lastDot > maxLen ~/ 2) return '${sub.substring(0, lastDot + 1)}';
    return '$sub...';
  }
}
