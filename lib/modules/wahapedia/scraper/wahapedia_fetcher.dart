import 'package:http/http.dart' as http;

/// Downloads the Wahapedia 11th edition CSV files from the
/// N041M/grimstat-wahapedia GitHub mirror.
///
/// Base URL: https://raw.githubusercontent.com/N041M/grimstat-wahapedia/refs/heads/main/wh40k-11e/
///
/// All files are fetched over plain HTTPS with no authentication.
class WahapediaFetcher {
  static const _base =
      'https://raw.githubusercontent.com/N041M/grimstat-wahapedia/refs/heads/main/wh40k-11e';

  static const _files = [
    'Factions.csv',
    'Datasheets.csv',
    'Datasheets_models.csv',
    'Datasheets_wargear.csv',
    'Datasheets_keywords.csv',
    'Datasheets_models_cost.csv',
    'Datasheets_abilities.csv',
  ];

  final http.Client _client;

  WahapediaFetcher({http.Client? client}) : _client = client ?? http.Client();

  /// Fetches all required CSV files and returns them as a [FetchedCsvSet].
  ///
  /// Throws [WahapediaFetchException] if any file cannot be downloaded.
  Future<FetchedCsvSet> fetchAll() async {
    final results = <String, String>{};
    for (final file in _files) {
      results[file] = await _fetchFile(file);
    }
    return FetchedCsvSet(
      factionsCsv: results['Factions.csv']!,
      datasheetsCsv: results['Datasheets.csv']!,
      modelsCsv: results['Datasheets_models.csv']!,
      wargearCsv: results['Datasheets_wargear.csv']!,
      keywordsCsv: results['Datasheets_keywords.csv']!,
      costsCsv: results['Datasheets_models_cost.csv']!,
      abilitiesCsv: results['Datasheets_abilities.csv']!,
    );
  }

  Future<String> _fetchFile(String filename) async {
    final uri = Uri.parse('$_base/$filename');
    final response = await _client.get(uri);
    if (response.statusCode != 200) {
      throw WahapediaFetchException(
        'Failed to fetch $filename: HTTP ${response.statusCode}',
      );
    }
    return response.body;
  }

  void dispose() => _client.close();
}

/// The raw CSV text for each required file.
class FetchedCsvSet {
  final String factionsCsv;
  final String datasheetsCsv;
  final String modelsCsv;
  final String wargearCsv;
  final String keywordsCsv;
  final String costsCsv;
  final String abilitiesCsv;

  const FetchedCsvSet({
    required this.factionsCsv,
    required this.datasheetsCsv,
    required this.modelsCsv,
    required this.wargearCsv,
    required this.keywordsCsv,
    required this.costsCsv,
    required this.abilitiesCsv,
  });
}

class WahapediaFetchException implements Exception {
  final String message;
  const WahapediaFetchException(this.message);

  @override
  String toString() => 'WahapediaFetchException: $message';
}
