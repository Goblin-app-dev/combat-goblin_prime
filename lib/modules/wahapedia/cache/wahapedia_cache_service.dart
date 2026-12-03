import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/wahapedia_models.dart';

/// Reads and writes per-faction Wahapedia data to a local JSON cache.
///
/// Cache layout:
///   <storageRoot>/wahapedia_cache/
///     meta.json              — schema version + last-fetch timestamp
///     <faction_id>.json      — serialised WahapediaFaction
///
/// The cache is intentionally simple: one flat JSON file per faction.
/// If the schema version changes, all cached factions are considered stale.
class WahapediaCacheService {
  static const _schemaVersion = 1;
  static const _cacheDir = 'wahapedia_cache';

  final String _storageRoot;

  WahapediaCacheService({required String storageRoot})
      : _storageRoot = storageRoot;

  String get _cacheDirPath => p.join(_storageRoot, _cacheDir);
  String get _metaPath => p.join(_cacheDirPath, 'meta.json');

  /// Throws [ArgumentError] if [factionId] is empty or contains path-unsafe characters.
  String _factionPath(String factionId) {
    if (factionId.isEmpty) throw ArgumentError.value(factionId, 'factionId', 'must not be empty');
    if (!RegExp(r'^[A-Za-z0-9_\-]+$').hasMatch(factionId)) {
      throw ArgumentError.value(factionId, 'factionId', 'must contain only alphanumerics, hyphens, or underscores');
    }
    return p.join(_cacheDirPath, '$factionId.json');
  }

  // --- Write ---

  /// Saves [factions] to cache, overwriting any existing data.
  Future<void> saveAll(List<WahapediaFaction> factions) async {
    final dir = Directory(_cacheDirPath);
    await dir.create(recursive: true);

    // Write faction files atomically via tmp→rename so a mid-write crash does
    // not leave a truncated file that silently drops the faction on next boot.
    for (final faction in factions) {
      final target = _factionPath(faction.factionId);
      final tmp = File('$target.tmp');
      await tmp.writeAsString(jsonEncode(_factionToJson(faction)), flush: true);
      await tmp.rename(target);
    }

    // Write meta atomically via a temp file so a mid-write crash leaves the
    // previous meta intact rather than a truncated file that invalidates the
    // already-written faction files.
    final metaContent = jsonEncode({
      'schemaVersion': _schemaVersion,
      'savedAt': DateTime.now().toIso8601String(),
      'factionIds': factions.map((f) => f.factionId).toList(),
    });
    final tmp = File('${_metaPath}.tmp');
    await tmp.writeAsString(metaContent, flush: true);
    await tmp.rename(_metaPath);
  }

  // --- Read ---

  /// Returns all cached factions, or an empty list if the cache is absent,
  /// unreadable, or on a stale schema version.
  Future<List<WahapediaFaction>> loadAll() async {
    if (!await _isCacheValid()) return [];
    final meta = await _readMeta();
    if (meta == null) return [];
    final ids = (meta['factionIds'] as List?)?.cast<String>() ?? [];
    final factions = <WahapediaFaction>[];
    for (final id in ids) {
      final f = await _loadFaction(id);
      if (f != null) factions.add(f);
    }
    return factions;
  }

  Future<bool> _isCacheValid() async {
    final meta = await _readMeta();
    if (meta == null) return false;
    return (meta['schemaVersion'] as int?) == _schemaVersion;
  }

  Future<Map<String, dynamic>?> _readMeta() async {
    try {
      final file = File(_metaPath);
      if (!await file.exists()) return null;
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<WahapediaFaction?> _loadFaction(String factionId) async {
    try {
      final file = File(_factionPath(factionId));
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return _factionFromJson(json);
    } catch (_) {
      return null;
    }
  }

  // --- Serialisation ---

  Map<String, dynamic> _factionToJson(WahapediaFaction f) => {
        'factionId': f.factionId,
        'factionName': f.factionName,
        'datasheets': {
          for (final e in f.datasheets.entries) e.key: _dsToJson(e.value),
        },
        'profiles': {
          for (final e in f.profiles.entries)
            e.key: e.value.map(_profileToJson).toList(),
        },
        'weapons': {
          for (final e in f.weapons.entries)
            e.key: e.value.map(_weaponToJson).toList(),
        },
        'abilities': {
          for (final e in f.abilities.entries)
            e.key: e.value.map(_abilityToJson).toList(),
        },
        'keywords': {
          for (final e in f.keywords.entries) e.key: e.value,
        },
        'costs': {
          for (final e in f.costs.entries)
            e.key: e.value.map(_costToJson).toList(),
        },
      };

  WahapediaFaction _factionFromJson(Map<String, dynamic> j) {
    Map<K, V> castMap<K, V>(dynamic raw, V Function(dynamic) fromJson) =>
        (raw as Map<String, dynamic>).map(
          (k, v) => MapEntry(k as K, fromJson(v)),
        );

    return WahapediaFaction(
      factionId: j['factionId'] as String,
      factionName: j['factionName'] as String,
      datasheets: castMap(j['datasheets'], (v) => _dsFromJson(v as Map<String, dynamic>)),
      profiles: castMap(
        j['profiles'],
        (v) => (v as List).map((e) => _profileFromJson(e as Map<String, dynamic>)).toList(),
      ),
      weapons: castMap(
        j['weapons'],
        (v) => (v as List).map((e) => _weaponFromJson(e as Map<String, dynamic>)).toList(),
      ),
      abilities: castMap(
        j['abilities'],
        (v) => (v as List).map((e) => _abilityFromJson(e as Map<String, dynamic>)).toList(),
      ),
      keywords: castMap(j['keywords'], (v) => (v as List).cast<String>()),
      costs: castMap(
        j['costs'],
        (v) => (v as List).map((e) => _costFromJson(e as Map<String, dynamic>)).toList(),
      ),
    );
  }

  Map<String, dynamic> _dsToJson(WahapediaDatasheet d) => {
        'id': d.id,
        'name': d.name,
        'factionId': d.factionId,
        'role': d.role,
      };

  WahapediaDatasheet _dsFromJson(Map<String, dynamic> j) => WahapediaDatasheet(
        id: j['id'] as String,
        name: j['name'] as String,
        factionId: j['factionId'] as String,
        role: j['role'] as String? ?? '',
      );

  Map<String, dynamic> _profileToJson(WahapediaModelProfile p) => {
        'datasheetId': p.datasheetId,
        'name': p.name,
        'M': p.m,
        'T': p.t,
        'Sv': p.sv,
        'W': p.w,
        'Ld': p.ld,
        'OC': p.oc,
        'invSv': p.invSv,
      };

  WahapediaModelProfile _profileFromJson(Map<String, dynamic> j) =>
      WahapediaModelProfile(
        datasheetId: j['datasheetId'] as String,
        name: j['name'] as String,
        m: j['M'] as String,
        t: j['T'] as String,
        sv: j['Sv'] as String,
        w: j['W'] as String,
        ld: j['Ld'] as String,
        oc: j['OC'] as String,
        invSv: j['invSv'] as String? ?? '-',
      );

  Map<String, dynamic> _weaponToJson(WahapediaWeapon w) => {
        'datasheetId': w.datasheetId,
        'name': w.name,
        'isMelee': w.isMelee,
        'range': w.range,
        'attacks': w.attacks,
        'skill': w.skill,
        'strength': w.strength,
        'ap': w.ap,
        'damage': w.damage,
        'keywordsText': w.keywordsText,
      };

  WahapediaWeapon _weaponFromJson(Map<String, dynamic> j) => WahapediaWeapon(
        datasheetId: j['datasheetId'] as String,
        name: j['name'] as String,
        isMelee: j['isMelee'] as bool,
        range: j['range'] as String,
        attacks: j['attacks'] as String,
        skill: j['skill'] as String,
        strength: j['strength'] as String,
        ap: j['ap'] as String,
        damage: j['damage'] as String,
        keywordsText: j['keywordsText'] as String,
      );

  Map<String, dynamic> _abilityToJson(WahapediaAbility a) => {
        'datasheetId': a.datasheetId,
        'name': a.name,
        'description': a.description,
      };

  WahapediaAbility _abilityFromJson(Map<String, dynamic> j) => WahapediaAbility(
        datasheetId: j['datasheetId'] as String,
        name: j['name'] as String,
        description: j['description'] as String,
      );

  Map<String, dynamic> _costToJson(WahapediaCost c) => {
        'datasheetId': c.datasheetId,
        'description': c.description,
        'points': c.points,
      };

  WahapediaCost _costFromJson(Map<String, dynamic> j) => WahapediaCost(
        datasheetId: j['datasheetId'] as String,
        description: j['description'] as String,
        points: j['points'] as int,
      );
}
