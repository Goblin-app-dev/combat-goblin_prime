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
    final bodies = await Future.wait(_files.map(_fetchFile));
    return FetchedCsvSet(
      factionsCsv: bodies[0],
      datasheetsCsv: bodies[1],
      modelsCsv: bodies[2],
      wargearCsv: bodies[3],
      keywordsCsv: bodies[4],
      costsCsv: bodies[5],
      abilitiesCsv: bodies[6],
    );
  }

  Future<String> _fetchFile(String filename) async {
    final uri = Uri.parse('$_base/$filename');
    late http.Response response;
    try {
      response = await _client.get(uri).timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw WahapediaFetchException(
          'Timed out fetching $filename after 30 seconds',
        ),
      );
    } on WahapediaFetchException {
      rethrow;
    } catch (e) {
      throw WahapediaFetchException('Network error fetching $filename: $e');
    }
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
