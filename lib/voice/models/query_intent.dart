/// The user's intent extracted from a voice query.
enum QueryIntent {
  /// Return the full stat block (M, T, Sv, W, Ld, OC, Inv).
  stats,

  /// Return weapon names; a follow-up query on a weapon name gives the profile.
  weapons,

  /// Return ability names; a follow-up query on an ability name gives the text.
  abilities,

  /// Return a brief overview: stats + weapon names + ability names.
  general,
}
