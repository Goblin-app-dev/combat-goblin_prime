import '../models/wahapedia_models.dart';

/// Parses the raw CSV bytes from N041M/grimstat-wahapedia into [WahapediaFaction]
/// objects ready for [IndexBuilder].
///
/// All CSV files are pipe-delimited (`|`) with a header row. Field values may
/// contain HTML entities (`&amp;`, `&lt;`, etc.) which are decoded here.
class WahapediaCsvParser {
  /// Parses all downloaded CSV content into a list of [WahapediaFaction].
  ///
  /// [factionsCsv]        — raw text of Factions.csv
  /// [datasheetsCsv]      — raw text of Datasheets.csv
  /// [modelsCsv]          — raw text of Datasheets_models.csv
  /// [wargearCsv]         — raw text of Datasheets_wargear.csv
  /// [keywordsCsv]        — raw text of Datasheets_keywords.csv
  /// [costsCsv]           — raw text of Datasheets_models_cost.csv
  /// [abilitiesCsv]       — raw text of Datasheets_abilities.csv
  List<WahapediaFaction> parse({
    required String factionsCsv,
    required String datasheetsCsv,
    required String modelsCsv,
    required String wargearCsv,
    required String keywordsCsv,
    required String costsCsv,
    required String abilitiesCsv,
  }) {
    // Build lookup tables from each CSV.
    final factionNames = _parseFactions(factionsCsv);
    final datasheetsByFaction = _parseDatasheets(datasheetsCsv);
    final profilesById = _parseModels(modelsCsv);
    final weaponsById = _parseWargear(wargearCsv);
    final keywordsById = _parseKeywords(keywordsCsv);
    final costsById = _parseCosts(costsCsv);
    final abilitiesById = _parseAbilities(abilitiesCsv);

    final factions = <WahapediaFaction>[];
    for (final entry in datasheetsByFaction.entries) {
      final factionId = entry.key;
      final dsMap = entry.value;
      factions.add(WahapediaFaction(
        factionId: factionId,
        factionName: factionNames[factionId] ?? factionId,
        datasheets: dsMap,
        profiles: {
          for (final id in dsMap.keys)
            if (profilesById.containsKey(id)) id: profilesById[id]!,
        },
        weapons: {
          for (final id in dsMap.keys)
            if (weaponsById.containsKey(id)) id: weaponsById[id]!,
        },
        abilities: {
          for (final id in dsMap.keys)
            if (abilitiesById.containsKey(id)) id: abilitiesById[id]!,
        },
        keywords: {
          for (final id in dsMap.keys)
            if (keywordsById.containsKey(id)) id: keywordsById[id]!,
        },
        costs: {
          for (final id in dsMap.keys)
            if (costsById.containsKey(id)) id: costsById[id]!,
        },
      ));
    }
    return factions;
  }

  // ---------------------------------------------------------------------------
  // Per-file parsers
  // ---------------------------------------------------------------------------

  /// Factions.csv: id|name|link  → {factionId: factionName}
  Map<String, String> _parseFactions(String csv) {
    final result = <String, String>{};
    final rows = _parseRows(csv);
    final h = rows.headers;
    final idCol = h['id'] ?? 0;
    final nameCol = h['name'] ?? 1;
    for (final row in rows.data) {
      if (row.length <= nameCol) continue;
      result[row[idCol]] = _decode(row[nameCol]);
    }
    return result;
  }

  /// Datasheets.csv: id|name|faction_id|...role...
  /// Groups datasheets by faction_id.
  Map<String, Map<String, WahapediaDatasheet>> _parseDatasheets(String csv) {
    final result = <String, Map<String, WahapediaDatasheet>>{};
    final rows = _parseRows(csv);
    final h = rows.headers;
    final idCol = h['id'] ?? 0;
    final nameCol = h['name'] ?? 1;
    final factionIdCol = h['faction_id'] ?? 2;
    final roleCol = h['role'] ?? 5;
    for (final row in rows.data) {
      if (row.length <= factionIdCol) continue;
      final ds = WahapediaDatasheet(
        id: row[idCol],
        name: _decode(row[nameCol]),
        factionId: row[factionIdCol],
        role: roleCol < row.length ? _decode(row[roleCol]) : '',
      );
      (result[ds.factionId] ??= {})[ds.id] = ds;
    }
    return result;
  }

  /// Datasheets_models.csv: datasheet_id|line|name|M|T|Sv|inv_sv|inv_sv_descr|W|Ld|OC|...
  Map<String, List<WahapediaModelProfile>> _parseModels(String csv) {
    final result = <String, List<WahapediaModelProfile>>{};
    final rows = _parseRows(csv);
    final h = rows.headers;
    final dsIdCol = h['datasheet_id'] ?? 0;
    final nameCol = h['name'] ?? 2;
    final mCol = h['m'] ?? 3;
    final tCol = h['t'] ?? 4;
    final svCol = h['sv'] ?? 5;
    final invSvCol = h['inv_sv'] ?? 6;
    final wCol = h['w'] ?? 8;
    final ldCol = h['ld'] ?? 9;
    final ocCol = h['oc'] ?? 10;
    for (final row in rows.data) {
      if (row.length <= ocCol) continue;
      final profile = WahapediaModelProfile(
        datasheetId: row[dsIdCol],
        name: _decode(row[nameCol]),
        m: row[mCol],
        t: row[tCol],
        sv: row[svCol],
        w: row[wCol],
        ld: row[ldCol],
        oc: row[ocCol],
        invSv: invSvCol < row.length ? row[invSvCol] : '-',
      );
      (result[profile.datasheetId] ??= []).add(profile);
    }
    return result;
  }

  /// Datasheets_wargear.csv:
  /// datasheet_id|line|line_in_wargear|dice|name|description|range|type|A|BS_WS|S|AP|D
  Map<String, List<WahapediaWeapon>> _parseWargear(String csv) {
    final result = <String, List<WahapediaWeapon>>{};
    final rows = _parseRows(csv);
    final h = rows.headers;
    final dsIdCol = h['datasheet_id'] ?? 0;
    final nameCol = h['name'] ?? 4;
    final descCol = h['description'] ?? 5;
    final rangeCol = h['range'] ?? 6;
    final typeCol = h['type'] ?? 7;
    final aCol = h['a'] ?? 8;
    final bsWsCol = h['bs_ws'] ?? 9;
    final sCol = h['s'] ?? 10;
    final apCol = h['ap'] ?? 11;
    final dCol = h['d'] ?? 12;
    for (final row in rows.data) {
      if (row.length <= dCol) continue;
      final typVal = typeCol < row.length ? row[typeCol].trim() : '';
      final weapon = WahapediaWeapon(
        datasheetId: row[dsIdCol],
        name: _decode(row[nameCol]),
        isMelee: typVal.toLowerCase() == 'melee',
        range: rangeCol < row.length ? row[rangeCol] : '',
        attacks: aCol < row.length ? row[aCol] : '',
        skill: bsWsCol < row.length ? row[bsWsCol] : '',
        strength: sCol < row.length ? row[sCol] : '',
        ap: apCol < row.length ? row[apCol] : '',
        damage: dCol < row.length ? row[dCol] : '',
        keywordsText: descCol < row.length ? _decode(row[descCol]) : '',
      );
      (result[weapon.datasheetId] ??= []).add(weapon);
    }
    return result;
  }

  /// Datasheets_keywords.csv: datasheet_id|keyword|model|is_faction_keyword
  Map<String, List<String>> _parseKeywords(String csv) {
    final result = <String, List<String>>{};
    final rows = _parseRows(csv);
    final h = rows.headers;
    final dsIdCol = h['datasheet_id'] ?? 0;
    final kwCol = h['keyword'] ?? 1;
    for (final row in rows.data) {
      if (row.length <= kwCol) continue;
      final kw = _decode(row[kwCol]).trim();
      if (kw.isNotEmpty) (result[row[dsIdCol]] ??= []).add(kw);
    }
    return result;
  }

  /// Datasheets_models_cost.csv: datasheet_id|line|description|cost
  /// Rows with an empty `cost` column are section headers — skip them.
  Map<String, List<WahapediaCost>> _parseCosts(String csv) {
    final result = <String, List<WahapediaCost>>{};
    final rows = _parseRows(csv);
    final h = rows.headers;
    final dsIdCol = h['datasheet_id'] ?? 0;
    final descCol = h['description'] ?? 2;
    final costCol = h['cost'] ?? 3;
    for (final row in rows.data) {
      if (row.length <= costCol) continue;
      final costStr = row[costCol].trim();
      if (costStr.isEmpty) continue; // section header row
      final pts = int.tryParse(costStr);
      if (pts == null) continue;
      final cost = WahapediaCost(
        datasheetId: row[dsIdCol],
        description: descCol < row.length ? _decode(row[descCol]) : '',
        points: pts,
      );
      (result[cost.datasheetId] ??= []).add(cost);
    }
    return result;
  }

  /// Datasheets_abilities.csv: datasheet_id|...|name|description|...
  /// Exact column positions resolved from header row.
  Map<String, List<WahapediaAbility>> _parseAbilities(String csv) {
    final result = <String, List<WahapediaAbility>>{};
    final rows = _parseRows(csv);
    final h = rows.headers;
    final dsIdCol = h['datasheet_id'] ?? 0;
    final nameCol = h['name'];
    final descCol = h['description'];
    if (nameCol == null || descCol == null) return result;
    for (final row in rows.data) {
      if (row.length <= descCol) continue;
      final name = _decode(row[nameCol]).trim();
      if (name.isEmpty) continue;
      final ability = WahapediaAbility(
        datasheetId: row[dsIdCol],
        name: name,
        description: _decode(row[descCol]),
      );
      (result[ability.datasheetId] ??= []).add(ability);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  _CsvTable _parseRows(String csv) {
    final lines = csv.split('\n').map((l) => l.trimRight()).toList();
    if (lines.isEmpty) return _CsvTable({}, []);
    final headerLine = lines.first;
    final headers = <String, int>{};
    final rawHeaders = headerLine.split('|');
    for (var i = 0; i < rawHeaders.length; i++) {
      headers[rawHeaders[i].trim().toLowerCase()] = i;
    }
    final data = <List<String>>[];
    for (var i = 1; i < lines.length; i++) {
      final line = lines[i];
      if (line.isEmpty) continue;
      data.add(line.split('|'));
    }
    return _CsvTable(headers, data);
  }

  static String _decode(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .trim();
}

class _CsvTable {
  final Map<String, int> headers;
  final List<List<String>> data;
  const _CsvTable(this.headers, this.data);
}
