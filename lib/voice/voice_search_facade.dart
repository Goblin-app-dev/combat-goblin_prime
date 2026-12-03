import 'package:combat_goblin_prime/modules/m9_index/m9_index.dart';
import 'package:combat_goblin_prime/modules/m10_structured_search/m10_structured_search.dart';
import 'package:combat_goblin_prime/services/multi_pack_search_service.dart';

import 'models/spoken_entity.dart';
import 'models/voice_search_response.dart';
import 'services/answer_builder.dart';
import 'services/query_intent_parser.dart';
import 'services/search_result_grouper.dart';

/// App-layer voice search entrypoint.
///
/// Calls M10 [StructuredSearchService] per slot bundle directly —
/// bypasses [MultiPackSearchService] to preserve duplicate variants that
/// would otherwise be deduplicated by docId.
///
/// Slot bundles are iterated in lexicographic key order for determinism
/// (e.g. 'slot_0' before 'slot_1').
///
/// Returns a [VoiceSearchResponse] with deterministically grouped and
/// ordered [SpokenEntity] results, and a [VoiceSearchResponse.spokenSummary]
/// that is a real spoken answer (stats / weapons / abilities / general).
class VoiceSearchFacade {
  final _search = StructuredSearchService();
  final _multiPackService = MultiPackSearchService();
  final _grouper = const SearchResultGrouper();
  final _intentParser = QueryIntentParser();
  final _answerBuilder = const AnswerBuilder();

  /// Search [slotBundles] for [query], grouping results by canonicalKey
  /// per slot.
  ///
  /// [slotBundles] is keyed by slot id ('slot_0', 'slot_1', ...).
  /// Returns [VoiceSearchResponse.empty] for empty query or empty bundles.
  VoiceSearchResponse searchText(
    Map<String, IndexBundle> slotBundles,
    String query, {
    int limit = 50,
  }) {
    if (query.isEmpty || slotBundles.isEmpty) {
      return VoiceSearchResponse.empty;
    }

    // Parse intent and strip qualifiers before M10 sees the query.
    final parsed = _intentParser.parse(query);
    final searchQuery =
        parsed.entityQuery.isNotEmpty ? parsed.entityQuery : query;

    final allEntities = <SpokenEntity>[];
    final allDiagnostics = <SearchDiagnostic>[];

    // Lexicographic order ensures slot_0 always processed before slot_1.
    final sortedKeys = slotBundles.keys.toList()..sort();

    for (final slotId in sortedKeys) {
      final bundle = slotBundles[slotId]!;
      final result = _search.search(
        bundle,
        SearchRequest(
            text: searchQuery, limit: limit, sort: SearchSort.relevance),
      );
      allDiagnostics.addAll(result.diagnostics);
      allEntities.addAll(_grouper.group(slotId, result.hits));
    }

    // Final cross-slot sort: slotId → groupKey → first variant tieBreakKey.
    allEntities.sort((a, b) {
      final sc = a.slotId.compareTo(b.slotId);
      if (sc != 0) return sc;
      final gc = a.groupKey.compareTo(b.groupKey);
      if (gc != 0) return gc;
      return a.variants.first.tieBreakKey
          .compareTo(b.variants.first.tieBreakKey);
    });

    final answer = _answerBuilder.build(
      entities: allEntities,
      slotBundles: slotBundles,
      intent: parsed.intent,
      originalQuery: query,
      specificStat: parsed.specificStat,
    );

    return VoiceSearchResponse(
      entities: List.unmodifiable(allEntities),
      diagnostics: List.unmodifiable(allDiagnostics),
      spokenSummary: answer,
    );
  }

  /// Typeahead suggestions. Delegates to [MultiPackSearchService.suggest].
  List<String> suggest(
    Map<String, IndexBundle> slotBundles,
    String prefix, {
    int limit = 8,
  }) {
    return _multiPackService.suggest(slotBundles, prefix, limit: limit);
  }
}
