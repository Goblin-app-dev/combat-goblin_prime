import 'package:combat_goblin_prime/modules/m9_index/m9_index.dart';

import 'cache/wahapedia_cache_service.dart';
import 'index_builder.dart';
import 'scraper/wahapedia_csv_parser.dart';
import 'scraper/wahapedia_fetcher.dart';

export 'scraper/wahapedia_fetcher.dart' show WahapediaFetchException;

/// Coordinates fetching, parsing, caching, and indexing of Wahapedia data.
///
/// Typical usage:
/// ```dart
/// final service = WahapediaService(storageRoot: appDataRoot.path);
///
/// // Cold boot — load from cache (no network).
/// final cached = await service.loadFromCache();
///
/// // Refresh — re-fetch from GitHub then rebuild.
/// final fresh = await service.fetchAndCache();
/// ```
class WahapediaService {
  final WahapediaCacheService _cache;
  final WahapediaFetcher _fetcher;
  final WahapediaCsvParser _parser;
  final IndexBuilder _builder;

  WahapediaService({
    required String storageRoot,
    WahapediaFetcher? fetcher,
  })  : _cache = WahapediaCacheService(storageRoot: storageRoot),
        _fetcher = fetcher ?? WahapediaFetcher(),
        _parser = WahapediaCsvParser(),
        _builder = IndexBuilder();

  /// Returns [IndexBundle]s loaded from the local cache.
  ///
  /// Returns an empty list if no valid cache exists; callers should then
  /// call [fetchAndCache] to populate.
  Future<List<IndexBundle>> loadFromCache() async {
    final factions = await _cache.loadAll();
    return factions.map((f) => _builder.build(f)).toList();
  }

  /// Fetches fresh CSV data from GitHub, parses it, saves to cache, and
  /// returns [IndexBundle]s for all factions.
  ///
  /// Throws [WahapediaFetchException] on network failure.
  Future<List<IndexBundle>> fetchAndCache() async {
    final csvSet = await _fetcher.fetchAll();
    final factions = _parser.parse(
      factionsCsv: csvSet.factionsCsv,
      datasheetsCsv: csvSet.datasheetsCsv,
      modelsCsv: csvSet.modelsCsv,
      wargearCsv: csvSet.wargearCsv,
      keywordsCsv: csvSet.keywordsCsv,
      costsCsv: csvSet.costsCsv,
      abilitiesCsv: csvSet.abilitiesCsv,
    );
    await _cache.saveAll(factions);
    return factions.map((f) => _builder.build(f)).toList();
  }

  /// Returns all faction names currently in the cache.
  ///
  /// Returns an empty map if no cache exists.
  Future<Map<String, String>> cachedFactionNames() async {
    final factions = await _cache.loadAll();
    return {for (final f in factions) f.factionId: f.factionName};
  }

  void dispose() => _fetcher.dispose();
}

/// A named [IndexBundle] with its faction label for display in the UI.
class WahapediaBundle {
  final String factionId;
  final String factionName;
  final IndexBundle bundle;

  const WahapediaBundle({
    required this.factionId,
    required this.factionName,
    required this.bundle,
  });
}
