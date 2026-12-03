// Intermediate models produced by the Wahapedia CSV parser.
// Internal to this module — nothing outside depends on these types.
// The public output is IndexBundle via IndexBuilder.

/// A single weapon profile row from Datasheets_wargear.csv.
class WahapediaWeapon {
  final String datasheetId;
  final String name;
  final bool isMelee; // derived from `type` column: "Melee" → true
  final String range;
  final String attacks;
  final String skill; // BS_WS column — same field for ranged (BS) and melee (WS)
  final String strength;
  final String ap;
  final String damage;
  final String keywordsText; // `description` column, e.g. "Rapid Fire 1, Lethal Hits"

  const WahapediaWeapon({
    required this.datasheetId,
    required this.name,
    required this.isMelee,
    required this.range,
    required this.attacks,
    required this.skill,
    required this.strength,
    required this.ap,
    required this.damage,
    required this.keywordsText,
  });
}

/// A single model variant row from Datasheets_models.csv.
class WahapediaModelProfile {
  final String datasheetId;
  final String name; // model name or variant label
  final String m;
  final String t;
  final String sv;
  final String w;
  final String ld;
  final String oc;
  final String invSv; // "-" or empty when no invulnerable save

  const WahapediaModelProfile({
    required this.datasheetId,
    required this.name,
    required this.m,
    required this.t,
    required this.sv,
    required this.w,
    required this.ld,
    required this.oc,
    required this.invSv,
  });
}

/// An ability row from Datasheets_abilities.csv.
class WahapediaAbility {
  final String datasheetId;
  final String name;
  final String description;

  const WahapediaAbility({
    required this.datasheetId,
    required this.name,
    required this.description,
  });
}

/// A points cost row from Datasheets_models_cost.csv.
/// Rows with an empty `cost` column are section headers — skip them.
class WahapediaCost {
  final String datasheetId;
  final String description; // e.g. "5 models", "10 models"
  final int points;

  const WahapediaCost({
    required this.datasheetId,
    required this.description,
    required this.points,
  });
}

/// Top-level datasheet row from Datasheets.csv.
class WahapediaDatasheet {
  final String id; // datasheet_id
  final String name;
  final String factionId;
  final String role; // e.g. "Battleline Infantry", "Infantry Character"

  const WahapediaDatasheet({
    required this.id,
    required this.name,
    required this.factionId,
    required this.role,
  });
}

/// A fully assembled faction after joining all CSV tables on datasheet_id.
class WahapediaFaction {
  final String factionId;
  final String factionName;

  /// Datasheets (units) for this faction, keyed by datasheet_id.
  final Map<String, WahapediaDatasheet> datasheets;

  /// Model stat profiles per datasheet_id (may be multiple rows per unit).
  final Map<String, List<WahapediaModelProfile>> profiles;

  /// Weapon profiles per datasheet_id.
  final Map<String, List<WahapediaWeapon>> weapons;

  /// Abilities per datasheet_id.
  final Map<String, List<WahapediaAbility>> abilities;

  /// Keywords per datasheet_id (all keywords, faction + unit).
  final Map<String, List<String>> keywords;

  /// Points costs per datasheet_id (MFM-sourced, embedded by Wahapedia).
  final Map<String, List<WahapediaCost>> costs;

  const WahapediaFaction({
    required this.factionId,
    required this.factionName,
    required this.datasheets,
    required this.profiles,
    required this.weapons,
    required this.abilities,
    required this.keywords,
    required this.costs,
  });
}
