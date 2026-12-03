import '../models/query_intent.dart';

/// Strips natural-language filler from a voice query and extracts intent.
///
/// Handles two transforms before the query reaches M10:
/// 1. Leading filler removal: "what are the abilities of Mephiston" →
///    "Mephiston abilities"
/// 2. Trailing qualifier removal: "Mephiston abilities" →
///    entityQuery="Mephiston", intent=QueryIntent.abilities
///
/// Only strips a trailing qualifier when it appears as the terminal word(s)
/// of the query — never mid-name (e.g. "Heavy Weapons Squad" keeps "weapons"
/// because it is not the final token).
class QueryIntentParser {
  static const _leadingFillers = [
    'what are the',
    'what are',
    'what is the',
    'what is',
    'tell me about',
    'tell me the',
    'show me',
    'give me',
    'get me',
    'list the',
    'list',
  ];

  static const _statsQualifiers = {
    'stats',
    'statistics',
    'stat',
    'toughness',
    'movement',
    'save',
    'wounds',
    'leadership',
    'oc',
    'objective control',
    'invulnerable save',
    'invulnerable',
    'points',
    'cost',
    'profile',
    'characteristics',
  };

  /// Maps a single-stat qualifier to its stat suffix key (e.g. 'toughness' → 'T').
  /// Qualifiers that mean "all stats" (stats/profile/etc.) are absent from this map.
  static const _singleStatMap = {
    'toughness': 'T',
    'movement': 'M',
    'save': 'Sv',
    'wounds': 'W',
    'leadership': 'Ld',
    'oc': 'OC',
    'objective control': 'OC',
    'invulnerable save': 'Inv',
    'invulnerable': 'Inv',
  };

  static const _weaponsQualifiers = {
    'weapons',
    'weapon',
    'guns',
    'gun',
    'attacks',
    'wargear',
    'armament',
    'loadout',
  };

  static const _abilitiesQualifiers = {
    'abilities',
    'ability',
    'rules',
    'rule',
    'special rules',
    'special abilities',
    'powers',
    'skills',
  };

  /// Parses [rawQuery] into a [ParsedQuery] with the entity search string
  /// and the detected [QueryIntent].
  ParsedQuery parse(String rawQuery) {
    var text = rawQuery.trim().toLowerCase();
    if (text.isEmpty) return ParsedQuery(entityQuery: '', intent: QueryIntent.general);

    // Strip leading filler phrases (longest first to avoid partial matches).
    final sortedFillers = [..._leadingFillers]
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final filler in sortedFillers) {
      if (text.startsWith('$filler ')) {
        text = text.substring(filler.length).trimLeft();
        break;
      }
    }

    // Strip "of [unit]" / "for [unit]" connectors left over after filler.
    if (text.startsWith('of ') || text.startsWith('for ')) {
      text = text.substring(text.indexOf(' ') + 1);
    }

    // Build sorted qualifier list (longest first to avoid partial matches).
    final allQualifiers = [
      ..._abilitiesQualifiers,
      ..._weaponsQualifiers,
      ..._statsQualifiers,
    ]..sort((a, b) => b.length.compareTo(a.length));

    QueryIntent intent = QueryIntent.general;
    String? matchedQualifier;

    // Pattern A: "[qualifier] for/of [entity]" — qualifier at start.
    // e.g. "stats for Carnifex", "abilities of Hive Tyrant"
    for (final q in allQualifiers) {
      for (final connector in [' for the ', ' of the ', ' for ', ' of ']) {
        final prefix = '$q$connector';
        if (text.startsWith(prefix)) {
          final candidate = text.substring(prefix.length).trim();
          if (candidate.isEmpty) continue;
          intent = _intentFor(q);
          matchedQualifier = q;
          text = candidate;
          break;
        }
      }
      if (intent != QueryIntent.general) break;
    }

    // Pattern B: trailing qualifier — "[entity] [qualifier]".
    // e.g. "Mephiston abilities", "Land Raider weapons"
    if (intent == QueryIntent.general) {
      for (final q in allQualifiers) {
        if (text.endsWith(' $q')) {
          final candidate = text.substring(0, text.length - q.length - 1).trim();
          if (candidate.isEmpty) break; // Don't strip if nothing remains.
          intent = _intentFor(q);
          matchedQualifier = q;
          text = candidate;
          break;
        }
      }
    }

    final specificStat =
        intent == QueryIntent.stats ? _singleStatMap[matchedQualifier] : null;

    return ParsedQuery(
      entityQuery: text.trim(),
      intent: intent,
      specificStat: specificStat,
    );
  }

  QueryIntent _intentFor(String qualifier) {
    if (_statsQualifiers.contains(qualifier)) return QueryIntent.stats;
    if (_weaponsQualifiers.contains(qualifier)) return QueryIntent.weapons;
    if (_abilitiesQualifiers.contains(qualifier)) return QueryIntent.abilities;
    return QueryIntent.general;
  }
}

/// Result of [QueryIntentParser.parse].
class ParsedQuery {
  final String entityQuery;
  final QueryIntent intent;

  /// Non-null when the query asks for one specific stat (e.g. 'T' for toughness).
  /// Null means return the full stat block.
  final String? specificStat;

  const ParsedQuery({
    required this.entityQuery,
    required this.intent,
    this.specificStat,
  });
}
