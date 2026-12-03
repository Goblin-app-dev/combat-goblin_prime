import 'package:combat_goblin_prime/modules/m9_index/models/indexed_characteristic.dart';

/// Converts raw IndexedCharacteristic values into natural spoken phrases.
///
/// Wahapedia characteristic names embed the model name when a datasheet has
/// multiple model lines (e.g. "Intercessor Sergeant M" for the M stat of the
/// Intercessor Sergeant model). This formatter groups by model, strips the
/// stat suffix, and formats each stat in a TTS-friendly form.
class StatFormatter {
  /// Ordered stat names as they appear in the characteristic name suffix.
  static const _statSuffixes = ['M', 'T', 'Sv', 'W', 'Ld', 'OC', 'Inv'];

  /// Human-readable spoken label for each stat suffix.
  static const _statLabels = {
    'M': 'Movement',
    'T': 'Toughness',
    'Sv': 'Save',
    'W': 'Wounds',
    'Ld': 'Leadership',
    'OC': 'OC',
    'Inv': 'invulnerable save',
  };

  /// Formats a stat value for TTS.
  ///
  /// Examples:
  ///   "6\""  → "6 inches"
  ///   "2+"   → "2 plus"
  ///   "6+"   → "6 plus"
  ///   "4"    → "4"
  ///   "-"    → "none"
  static String formatValue(String raw) {
    final v = raw.trim();
    if (v == '-' || v.isEmpty) return 'none';
    if (v.endsWith('"')) return '${v.replaceAll('"', '')} inches';
    if (v.endsWith('+')) return '${v.replaceAll('+', '')} plus';
    return v;
  }

  /// Parses a list of [IndexedCharacteristic] into per-model stat blocks.
  ///
  /// Each characteristic name is "[model name] [stat suffix]" or just
  /// "[stat suffix]" for single-model units. Groups by model name and
  /// returns a map of modelName → spoken stat string.
  static Map<String, String> groupByModel(List<IndexedCharacteristic> chars) {
    // Find which suffix each characteristic ends with.
    final modelStats = <String, Map<String, String>>{};

    for (final c in chars) {
      String? matchedSuffix;
      String modelName = '';

      for (final suffix in _statSuffixes) {
        if (c.name == suffix) {
          matchedSuffix = suffix;
          modelName = '';
          break;
        }
        if (c.name.endsWith(' $suffix')) {
          matchedSuffix = suffix;
          modelName = c.name.substring(0, c.name.length - suffix.length - 1);
          break;
        }
      }

      if (matchedSuffix == null) continue; // unknown characteristic — skip

      modelStats.putIfAbsent(modelName, () => {})[matchedSuffix] =
          formatValue(c.valueText);
    }

    // Build spoken string per model, stats in canonical order.
    final result = <String, String>{};
    for (final entry in modelStats.entries) {
      final parts = <String>[];
      for (final suffix in _statSuffixes) {
        final val = entry.value[suffix];
        if (val == null || val == 'none') continue;
        final label = _statLabels[suffix]!;
        parts.add('$label $val');
      }
      result[entry.key] = parts.join(', ');
    }

    return result;
  }

  /// Returns a spoken answer for one specific stat of a unit.
  ///
  /// [statSuffix] is a canonical suffix key (e.g. 'T', 'M', 'Sv').
  /// Multi-model units report the value for each model that has it.
  static String formatSingleStat(
      String unitName, List<IndexedCharacteristic> chars, String statSuffix) {
    final label = _statLabels[statSuffix] ?? statSuffix;
    final byModel = groupByModel(chars);
    if (byModel.isEmpty) return 'No stats available for $unitName.';

    // Collect the raw value per model from chars directly.
    final modelValues = <String, String>{};
    for (final c in chars) {
      if (c.name == statSuffix) {
        modelValues[''] = formatValue(c.valueText);
      } else if (c.name.endsWith(' $statSuffix')) {
        final model = c.name.substring(0, c.name.length - statSuffix.length - 1);
        modelValues[model] = formatValue(c.valueText);
      }
    }

    if (modelValues.isEmpty) return '$unitName has no $label stat.';

    if (modelValues.length == 1) {
      final val = modelValues.values.first;
      return '$unitName: $label $val.';
    }

    final parts = modelValues.entries.map((e) {
      final model = e.key.isEmpty ? unitName : e.key;
      return '$model $label ${e.value}';
    }).join(', ');
    return '$parts.';
  }

  /// Returns a fully spoken stat block for a unit.
  ///
  /// Single model: "Movement 6 inches, Toughness 5, Save 3 plus, 2 Wounds..."
  /// Multi-model: "Intercessor Sergeant: [stats]. Intercessor: [stats]."
  static String formatStatBlock(
      String unitName, List<IndexedCharacteristic> chars) {
    final byModel = groupByModel(chars);
    if (byModel.isEmpty) return 'No stats available for $unitName.';

    if (byModel.length == 1) {
      final stats = byModel.values.first;
      return '$unitName: $stats.';
    }

    final parts = byModel.entries.map((e) {
      final label = e.key.isEmpty ? unitName : e.key;
      return '$label: ${e.value}';
    }).toList();

    return '${parts.join('. ')}.';
  }
}
