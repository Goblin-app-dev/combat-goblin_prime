import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:combat_goblin_prime/modules/m1_acquire/m1_acquire.dart';
import 'package:combat_goblin_prime/modules/m2_parse/m2_parse.dart';
import 'package:combat_goblin_prime/modules/m3_wrap/m3_wrap.dart';
import 'package:combat_goblin_prime/modules/m4_link/m4_link.dart';
import 'package:combat_goblin_prime/modules/m5_bind/m5_bind.dart';
import 'package:combat_goblin_prime/modules/m9_index/m9_index.dart';
import 'package:combat_goblin_prime/services/session_persistence_service.dart';

export 'package:combat_goblin_prime/modules/m1_acquire/models/source_locator.dart'
    show SourceLocator;
export 'package:combat_goblin_prime/services/session_persistence_service.dart'
    show PersistedSession, SessionPersistenceService;

// ---------------------------------------------------------------------------
// Minimal data types formerly provided by BsdResolverService.
// Downloads UI references these; they will be replaced by Wahapedia types in
// Phase 2 when the import flow is rebuilt.
// ---------------------------------------------------------------------------

class RepoTreeEntry {
  final String path;
  final String? blobSha;
  const RepoTreeEntry({required this.path, this.blobSha});
}

class RepoTreeResult {
  final List<RepoTreeEntry> entries;
  final DateTime fetchedAt;
  const RepoTreeResult({required this.entries, required this.fetchedAt});
  List<RepoTreeEntry> get catalogFiles =>
      entries.where((e) => e.path.endsWith('.cat')).toList();
  Map<String, String> get pathToBlobSha => {
        for (final e in entries)
          if (e.blobSha != null) e.path: e.blobSha!,
      };
}

class BsdResolverException implements Exception {
  final String userMessage;
  const BsdResolverException(this.userMessage);
  @override
  String toString() => 'BsdResolverException: $userMessage';
}

// FactionOption is defined in this file and available to all importers.

/// Build status for import workflow.
enum ImportStatus {
  /// Initial state, waiting for file selection.
  idle,

  /// Preparing pack storage (scanning files).
  preparing,

  /// Resolving missing dependencies from BSData.
  resolvingDeps,

  /// Running pipeline (M2-M9).
  building,

  /// Build succeeded, IndexBundle available.
  success,

  /// Build failed with error.
  failed,
}

/// Selected file for import.
class SelectedFile {
  final String fileName;
  final Uint8List bytes;

  /// Absolute file path (for session persistence).
  final String? filePath;

  /// Root ID extracted from the file (catalogue/gameSystem id attribute).
  final String? rootId;

  const SelectedFile({
    required this.fileName,
    required this.bytes,
    this.filePath,
    this.rootId,
  });

  /// Creates a copy with updated fields.
  SelectedFile copyWith({
    String? fileName,
    Uint8List? bytes,
    String? filePath,
    String? rootId,
  }) {
    return SelectedFile(
      fileName: fileName ?? this.fileName,
      bytes: bytes ?? this.bytes,
      filePath: filePath ?? this.filePath,
      rootId: rootId ?? this.rootId,
    );
  }
}

/// A selectable faction in the faction picker.
///
/// Derived from [RepoTreeResult] via [ImportSessionController.availableFactions].
/// Represents one primary `.cat` file and its associated library catalogs.
/// Library catalogs (e.g. "Library - Tyranids.cat") are excluded from the
/// picker list and appear only in [libraryPaths] for informational display.
class FactionOption {
  /// User-facing display name (e.g. "Tyranids", "Space Marines").
  final String displayName;

  /// Repository path of the primary faction catalog (e.g. "Tyranids.cat").
  final String primaryPath;

  /// Repository paths of library catalogs associated with this faction.
  /// Populated by filename matching at tree-build time. Additional deps
  /// declared via `catalogueLinks` are also resolved during
  /// [ImportSessionController.loadFactionIntoSlot].
  final List<String> libraryPaths;

  const FactionOption({
    required this.displayName,
    required this.primaryPath,
    this.libraryPaths = const [],
  });
}

/// Status of an individual catalog slot.
enum SlotStatus {
  /// No catalog assigned.
  empty,

  /// Downloading catalog bytes from GitHub.
  fetching,

  /// Bytes in memory, awaiting pipeline.
  ready,

  /// Running M2-M9 pipeline.
  building,

  /// IndexBundle built and available for search.
  loaded,

  /// Download or pipeline failed.
  error,
}

/// Immutable state for a single catalog slot.
class SlotState {
  final SlotStatus status;

  /// GitHub repo path (e.g. "path/to/Foo.cat").
  final String? catalogPath;

  /// Display name (filename only).
  final String? catalogName;

  final SourceLocator? sourceLocator;

  /// Bytes fetched from GitHub (available after [SlotStatus.ready]).
  final Uint8List? fetchedBytes;

  final String? errorMessage;

  /// Missing dependency target IDs (sorted), populated when the pipeline
  /// encounters unresolved references. Non-empty only in [SlotStatus.error].
  final List<String> missingTargetIds;

  /// Built index, available after [SlotStatus.loaded].
  final IndexBundle? indexBundle;

  /// True only when [status] == [SlotStatus.fetching] during the Phase-1
  /// boot restore (label population from snapshot). Distinguishes the fast
  /// in-memory restore pass from a live network download so the UI can show
  /// "Restoring…" instead of "Downloading…".
  final bool isBootRestoring;

  const SlotState({
    this.status = SlotStatus.empty,
    this.catalogPath,
    this.catalogName,
    this.sourceLocator,
    this.fetchedBytes,
    this.errorMessage,
    this.missingTargetIds = const [],
    this.indexBundle,
    this.isBootRestoring = false,
  });

  SlotState copyWith({
    SlotStatus? status,
    String? catalogPath,
    String? catalogName,
    SourceLocator? sourceLocator,
    Uint8List? fetchedBytes,
    String? errorMessage,
    List<String>? missingTargetIds,
    IndexBundle? indexBundle,
    bool? isBootRestoring,
  }) {
    return SlotState(
      status: status ?? this.status,
      catalogPath: catalogPath ?? this.catalogPath,
      catalogName: catalogName ?? this.catalogName,
      sourceLocator: sourceLocator ?? this.sourceLocator,
      fetchedBytes: fetchedBytes ?? this.fetchedBytes,
      errorMessage: errorMessage ?? this.errorMessage,
      missingTargetIds: missingTargetIds ?? this.missingTargetIds,
      indexBundle: indexBundle ?? this.indexBundle,
      isBootRestoring: isBootRestoring ?? this.isBootRestoring,
    );
  }

  /// Whether this slot has a searchable IndexBundle.
  bool get isSearchable => indexBundle != null;

  /// Whether this slot has unresolved dependencies.
  bool get hasMissingDeps => missingTargetIds.isNotEmpty;
}

/// Result of the non-blocking update check.
enum UpdateCheckStatus {
  /// Check has not run or is still in progress.
  unknown,

  /// Check completed and found no updates.
  upToDate,

  /// Check completed and found at least one changed blob SHA.
  updatesAvailable,

  /// Check failed (network error, no sync state, etc.).
  failed,
}

/// Maximum number of user-selected primary catalogs.
///
/// This is a **demo limitation**. The per-slot architecture supports
/// arbitrary N; the constant is intentionally low for the initial release
/// to keep memory and network usage bounded during testing.
const int kMaxSelectedCatalogs = 2;

/// Controller for import session state.
///
/// Manages:
/// - Selected files (game system, up to [kMaxSelectedCatalogs] primary catalogs)
/// - Per-slot download and pipeline state ([SlotState])
/// - Missing target IDs during dependency resolution
/// - Build status progression
/// - Cached BoundPackBundle and IndexBundle (per catalog)
/// - Repo mapping cache for BSData resolution
/// - Non-blocking update checks
///
/// ## Per-Slot Model
///
/// The controller manages [kMaxSelectedCatalogs] independent catalog slots.
/// Each slot follows a 1.5-step lifecycle:
/// 1. **Fetch-on-select** — assigning a catalog auto-fetches its bytes
/// 2. **Explicit Load** — user clicks Load to run the M2-M9 pipeline
///
/// Slots are independent: one slot can be loaded while another is fetching.
///
/// ## Legacy Multi-Catalog Support
///
/// The [selectedCatalogs]/[setSelectedCatalogs] API is preserved for
/// backward compatibility. Dependencies (library catalogs) are
/// auto-resolved and do NOT count toward the catalog limit.
///
/// Uses ChangeNotifier for minimal state management without external deps.
///
/// ## Public API surface
///
/// Types defined in this file:
/// - [ImportStatus] — global build lifecycle enum
/// - [SelectedFile] — file bytes + metadata for import
/// - [SlotStatus] — per-slot lifecycle enum
/// - [SlotState] — immutable snapshot of a single catalog slot
/// - [UpdateCheckStatus] — tri-state enum for background update check
/// - [kMaxSelectedCatalogs] — demo-limited slot count
///
/// Re-exported from other packages for consumer convenience:
/// - [SourceLocator] (from m1_acquire)
/// - [BsdResolverException], [BsdResolverErrorCode], [RepoTreeEntry],
///   [RepoTreeResult] (from bsd_resolver_service)
/// - [PersistedSession], [SessionPersistenceService]
///   (from session_persistence_service)
class ImportSessionController extends ChangeNotifier {
  // --- File Selection ---

  SelectedFile? _gameSystemFile;
  SelectedFile? get gameSystemFile => _gameSystemFile;

  /// Short display name for the loaded game system (strips `.gst` extension).
  ///
  /// Returns null if no game system file has been loaded yet.
  String? get gameSystemDisplayName {
    final name = _gameSystemFile?.fileName;
    if (name == null) return null;
    return name.endsWith('.gst') ? name.substring(0, name.length - 4) : name;
  }


  // --- Build State ---

  ImportStatus _status = ImportStatus.idle;
  ImportStatus get status => _status;

  String? _statusMessage;
  String? get statusMessage => _statusMessage;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  // --- Cached Bundles ---

  /// Index bundles per selected catalog.
  final Map<String, IndexBundle> _indexBundles = {};
  Map<String, IndexBundle> get indexBundles => Map.unmodifiable(_indexBundles);

  // --- Resolved Dependencies Cache ---

  /// Cached dependency bytes resolved during this session.
  /// Maps targetId → bytes.
  final Map<String, Uint8List> _resolvedDependencies = {};

  // --- Source Locator ---

  SourceLocator? _sourceLocator;
  SourceLocator? get sourceLocator => _sourceLocator;

  /// Sets [_sourceLocator] directly, for use in tests only.
  @visibleForTesting
  void setSourceLocatorForTesting(SourceLocator locator) {
    _sourceLocator = locator;
  }

  // --- Services ---

  SessionPersistenceService? _persistenceService;

  // --- Resolver Error State ---

  /// Last resolver error (for UI display). Null until a fetch method fails.
  BsdResolverException? _resolverError;
  BsdResolverException? get resolverError => _resolverError;

  // --- Session Persistence ---

  /// Whether a previous session is available for reload.
  bool _hasPersistedSession = false;
  bool get hasPersistedSession => _hasPersistedSession;

  /// The persisted session (if loaded).
  PersistedSession? _persistedSession;
  PersistedSession? get persistedSession => _persistedSession;

  final Directory? _appDataRoot;

  // --- Per-Slot State ---

  List<SlotState> _slots = const [SlotState(), SlotState()];

  /// Last RawPackBundle per slot, retained for _saveSession() to read M1 paths.
  /// Keyed by slot index. Cleared when slot is cleared.
  final Map<int, RawPackBundle> _slotBundles = {};

  /// Returns the state of the slot at [index].
  SlotState slotState(int index) => _slots[index];

  /// All slot states (read-only view).
  List<SlotState> get slots => List.unmodifiable(_slots);

  /// All loaded IndexBundles from slots, keyed by slot identifier.
  Map<String, IndexBundle> get slotIndexBundles {
    final result = <String, IndexBundle>{};
    for (var i = 0; i < _slots.length; i++) {
      final bundle = _slots[i].indexBundle;
      if (bundle != null) {
        result['slot_$i'] = bundle;
      }
    }
    return result;
  }

  /// Whether any slot has a loaded IndexBundle.
  bool get hasAnyLoaded => _slots.any((s) => s.status == SlotStatus.loaded);

  // --- Update Check State ---

  UpdateCheckStatus _updateCheckStatus = UpdateCheckStatus.unknown;

  /// Current status of the background update check.
  UpdateCheckStatus get updateCheckStatus => _updateCheckStatus;

  /// Convenience: true only when the check completed and found updates.
  bool get updateAvailable =>
      _updateCheckStatus == UpdateCheckStatus.updatesAvailable;

  /// Timestamp of the most recent completed update check (transient, not
  /// persisted). Null until the first check completes (success or failure).
  DateTime? _lastUpdateCheckAt;
  DateTime? get lastUpdateCheckAt => _lastUpdateCheckAt;

  /// Timestamp of the most recent successful repo tree fetch (transient).
  /// Sourced from [RepoTreeResult.fetchedAt] after [loadRepoCatalogTree].
  DateTime? _lastSyncAt;
  DateTime? get lastSyncAt => _lastSyncAt;

  // --- Update Diff State ---

  /// Repo paths that changed in the last successful update check.
  ///
  /// Sorted, unique, unmodifiable. Empty until the first check finds diffs.
  /// Computed by [_performUpdateCheck] via comparison of [TrackedFile.blobSha]
  /// against the fresh repo tree.
  List<String> _changedRepoPaths = const [];

  /// Sorted, unique list of repo paths that changed (set by [checkForUpdates]).
  List<String> get changedRepoPaths => List.unmodifiable(_changedRepoPaths);

  /// True if the game system (.gst) is among [changedRepoPaths].
  bool _updateAffectsGameSystem = false;

  /// True when the last update check determined that the game system changed.
  bool get updateAffectsGameSystem => _updateAffectsGameSystem;

  /// Slot indices (ascending) affected by the pending update.
  ///
  /// A slot is affected if its primary [SlotState.catalogPath] is in
  /// [changedRepoPaths], or if [updateAffectsGameSystem] is true (in which
  /// case all non-empty slots need a rebuild).
  List<int> _affectedSlotsForUpdate = const [];

  /// Slot indices (ascending) that need to be updated via [updateNow].
  List<int> get affectedSlotsForUpdate => List.unmodifiable(_affectedSlotsForUpdate);

  /// True while [updateNow] is actively running.
  bool _isUpdating = false;

  /// True while [updateNow] is actively running.
  bool get isUpdating => _isUpdating;

  // --- Boot Perf State ---

  /// Wall-clock origin for boot timing: set at [initPersistenceAndRestore]
  /// entry. Null on fresh installs where no session is restored.
  DateTime? _t0;

  /// Time at which slot labels became visible (Phase 1 complete).
  DateTime? _tLabelsVisible;

  /// Time at which the first slot reached [SlotStatus.loaded] (Phase 2
  /// partial-complete). Set once; subsequent loads do not overwrite.
  DateTime? _tSlot0Loaded;

  /// Optional factory for creating [AcquireService] instances.
  ///
  /// Defaults to the production implementation. Inject a custom factory in
  /// tests to simulate [AcquireFailure] without running the full pipeline.
  final AcquireService Function(Directory? appDataRoot)? _acquireServiceFactory;

  ImportSessionController({
    Directory? appDataRoot,
    SessionPersistenceService? persistenceService,
    AcquireService Function(Directory? appDataRoot)? acquireServiceFactory,
  })  : _appDataRoot = appDataRoot,
        _persistenceService = persistenceService,
        _acquireServiceFactory = acquireServiceFactory;

  /// Sets the persistence service and checks for existing session.
  Future<void> initPersistence(SessionPersistenceService service) async {
    _persistenceService = service;
    await _checkForPersistedSession();
  }

  /// Sets the persistence service and auto-restores the last session on boot.
  ///
  /// Phase 11E two-phase restore:
  /// 1. **Instant labels** — synchronously populates slot display names and
  ///    game system label from persisted metadata (no file I/O).
  /// 2. **Background rebuild** — reads file bytes from M1 paths and runs the
  ///    pipeline. On success, slots transition to [SlotStatus.loaded].
  ///    On failure, slots fall back to [SlotStatus.error] but labels remain
  ///    visible so the user sees what was loaded last time.
  ///
  /// Fails silently if restoration fails.
  Future<void> initPersistenceAndRestore(
    SessionPersistenceService service,
  ) async {
    _t0 = DateTime.now();
    _persistenceService = service;
    await _checkForPersistedSession();
    if (!_hasPersistedSession || _persistedSession == null) return;

    final session = _persistedSession!;

    // Phase 1: Instant labels — populate display state from metadata only.
    _restoreLabelsFromSnapshot(session);

    // Phase 2: Background rebuild — read files + run pipeline.
    try {
      await _rebuildFromSnapshot(session);
    } catch (_) {
      // Fail silently on auto-restore; labels remain visible.
    }
  }

  /// Restores display labels from a persisted session without any file I/O.
  ///
  /// Sets [gameSystemDisplayName] via a lightweight [SelectedFile] (empty
  /// bytes), and populates slot names from [PersistedCatalog.factionDisplayName].
  /// Slots are set to [SlotStatus.fetching] to indicate "restoring…" state.
  void _restoreLabelsFromSnapshot(PersistedSession session) {
    // Set game system display name from persisted label.
    if (session.gameSystemDisplayName != null) {
      _gameSystemFile = SelectedFile(
        fileName: '${session.gameSystemDisplayName}.gst',
        bytes: Uint8List(0), // placeholder — replaced in Phase 2
      );
    }

    // Reconstruct source locator from persisted sourceKey + repoUrl.
    if (session.sourceKey != null &&
        session.repoUrl != null &&
        session.repoUrl!.isNotEmpty) {
      _sourceLocator = SourceLocator(
        sourceKey: session.sourceKey!,
        sourceUrl: session.repoUrl!,
        branch: session.branch,
      );
    }

    // Populate slot labels.
    final updated = List<SlotState>.of(_slots);
    for (var i = 0; i < session.selectedCatalogs.length && i < kMaxSelectedCatalogs; i++) {
      final pc = session.selectedCatalogs[i];
      updated[i] = SlotState(
        status: SlotStatus.fetching,
        catalogPath: pc.primaryCatRepoPath ?? pc.path,
        catalogName: pc.factionDisplayName,
        isBootRestoring: true, // disambiguates from live network download
      );
    }
    _slots = List.unmodifiable(updated);

    _hasPersistedSession = false;
    _tLabelsVisible = DateTime.now();
    notifyListeners();
  }

  /// Reads M1 files and rebuilds indices from a persisted session.
  ///
  /// Called as Phase 2 of [initPersistenceAndRestore]. On success each slot
  /// transitions to [SlotStatus.loaded]. On failure the slot transitions to
  /// [SlotStatus.error] but the display label from Phase 1 remains visible.
  Future<void> _rebuildFromSnapshot(PersistedSession session) async {
    // Read game system bytes.
    final gsFile = File(session.gameSystemPath);
    if (!await gsFile.exists()) {
      _setAllSlotsError('Game system file missing from storage');
      return;
    }
    final gsBytes = await gsFile.readAsBytes();
    _gameSystemFile = SelectedFile(
      fileName: gsFile.uri.pathSegments.last,
      bytes: gsBytes,
      filePath: session.gameSystemPath,
    );

    // Pre-load dependency bytes from persisted paths.
    for (final entry in session.dependencyPaths.entries) {
      final depFile = File(entry.value);
      if (await depFile.exists()) {
        _resolvedDependencies[entry.key] = await depFile.readAsBytes();
      }
    }
    // Also load per-catalog dependency paths.
    for (final pc in session.selectedCatalogs) {
      if (pc.dependencyStoredPaths != null) {
        for (final entry in pc.dependencyStoredPaths!.entries) {
          if (_resolvedDependencies.containsKey(entry.key)) continue;
          final depFile = File(entry.value);
          if (await depFile.exists()) {
            _resolvedDependencies[entry.key] = await depFile.readAsBytes();
          }
        }
      }
    }

    // Rebuild each slot.
    for (var i = 0; i < session.selectedCatalogs.length && i < kMaxSelectedCatalogs; i++) {
      final pc = session.selectedCatalogs[i];
      try {
        final catFile = File(pc.path);
        if (!await catFile.exists()) {
          _setSlot(i, _slots[i].copyWith(
            status: SlotStatus.error,
            errorMessage: 'Catalog file missing from storage',
          ));
          continue;
        }
        final catBytes = await catFile.readAsBytes();

        // Set slot to ready with bytes (clear boot flag), then load.
        _setSlot(i, _slots[i].copyWith(
          status: SlotStatus.ready,
          fetchedBytes: catBytes,
          sourceLocator: _sourceLocator,
          isBootRestoring: false,
        ));
        await loadSlot(i);
      } catch (e) {
        _setSlot(i, _slots[i].copyWith(
          status: SlotStatus.error,
          errorMessage: 'Restore failed: $e',
        ));
      }
    }
  }

  /// Sets all non-empty slots to error state.
  void _setAllSlotsError(String message) {
    final updated = _slots.map((s) {
      if (s.status == SlotStatus.empty) return s;
      return s.copyWith(
        status: SlotStatus.error,
        errorMessage: message,
        isBootRestoring: false,
      );
    }).toList();
    _slots = List.unmodifiable(updated);
    notifyListeners();
  }

  /// Runs the update check and returns when complete.
  ///
  /// Updates [updateCheckStatus] to [UpdateCheckStatus.upToDate],
  /// [UpdateCheckStatus.updatesAvailable], or [UpdateCheckStatus.failed].
  /// Never throws — all errors are converted to [UpdateCheckStatus.failed].
  ///
  /// Prefer [checkForUpdatesAsync] in production; use this in tests.
  Future<void> checkForUpdates() => _performUpdateCheck();

  /// Fires a non-blocking update check. Fails silently on any error.
  ///
  /// Equivalent to calling [checkForUpdates] without awaiting the result.
  /// Updates [updateCheckStatus] asynchronously.
  void checkForUpdatesAsync() {
    checkForUpdates(); // intentionally not awaited
  }

  Future<void> _performUpdateCheck() async {
    // No-op until Phase 2 (Wahapedia import replaces BSD resolver).
  }

  /// Applies pending updates for all affected components.
  ///
  /// No-op if [updateCheckStatus] is not [UpdateCheckStatus.updatesAvailable].
  ///
  /// Behavior:
  /// 1. Re-fetches the repo tree to obtain fresh blob SHAs.
  /// 2. If [updateAffectsGameSystem]: re-downloads the `.gst` and updates the
  ///    stored SHA in [GitHubSyncStateService].
  /// 3. For each slot in [affectedSlotsForUpdate] (ascending):
  ///    - Skips empty slots (no catalog assigned).
  ///    - Re-downloads the primary `.cat` + any preflight deps via
  ///      [loadFactionIntoSlot].
  ///    - On success: updates stored SHA in [GitHubSyncStateService].
  ///    - On failure: slot enters [SlotStatus.error]; update continues to the
  ///      next slot (partial success is allowed).
  /// 4. Clears [changedRepoPaths], [affectedSlotsForUpdate], and sets
  ///    [updateCheckStatus] back to [UpdateCheckStatus.upToDate].
  ///
  /// [isUpdating] is true for the duration; UI should show "Updating…" state.
  Future<void> updateNow() async {
    // No-op until Phase 2 (Wahapedia import replaces BSD resolver).
  }

  Future<void> _checkForPersistedSession() async {
    if (_persistenceService == null) return;

    final session = await _persistenceService!.loadValidSession();
    _persistedSession = session;
    _hasPersistedSession = session != null;
    notifyListeners();
  }

  // --- GitHub Import Methods ---

  /// Fetches the repository tree for catalog browsing.
  ///
  /// Returns a [RepoTreeResult] with .gst and .cat entries sorted
  /// lexicographically by path. Returns null on failure.
  ///
  /// Does NOT change [ImportStatus]; tree browsing is view-local state.
  /// Sets [resolverError] on failure so the view can display it inline.
  /// Idempotent: re-calling with the same locator makes a new fetch but
  /// does not accumulate side effects.
  Future<RepoTreeResult?> loadRepoCatalogTree(
    SourceLocator sourceLocator,
  ) async {
    // No-op until Phase 2 (Wahapedia import replaces BSD resolver).
    return null;
  }

  // --- Faction Picker Helpers ---

  /// Returns true when a catalog stem (filename without `.cat`) is a library
  /// file.  The only criterion is whether the word "library" appears anywhere
  /// in the stem (case-insensitive).  No hardcoded prefix list is needed.
  static bool _isLibraryFile(String stem) =>
      stem.toLowerCase().contains('library');

  /// Normalised key used to pair a library catalog with its primary.
  ///
  /// Algorithm (deterministic, no hardcoded prefix list):
  /// 1. Lowercase the stem.
  /// 2. Remove every occurrence of the word "library".
  /// 3. Collapse runs of spaces to a single space.
  /// 4. Trim leading/trailing whitespace and hyphen/space fragments.
  /// 5. Strip one leading category segment (e.g. `"xenos - "`) if present —
  ///    this pairs `"Xenos - Tyranids"` with the key produced by
  ///    `"Library - Tyranids"` (which becomes `"tyranids"` after step 4).
  ///
  /// Examples:
  /// - `"Tyranids"`                        → `"tyranids"`
  /// - `"Library - Tyranids"`              → `"tyranids"`
  /// - `"Xenos - Tyranids"`               → `"tyranids"`
  /// - `"Chaos - Chaos Knights"`          → `"chaos knights"`
  /// - `"Chaos - Chaos Knights - Library"` → `"chaos knights"`
  /// - `"Library - Unaligned - Giants"`   → `"giants"`
  /// - `"Unaligned - Giants"`             → `"giants"`
  static String _pairKey(String stem) {
    var key = stem.toLowerCase().replaceAll('library', '');
    key = key.replaceAll(RegExp(r' {2,}'), ' ').trim();
    key = key.replaceAll(RegExp(r'^[\s\-]+|[\s\-]+$'), '').trim();
    // Strip one leading category-style segment (everything before the first
    // " - ") so that "Xenos - Tyranids" and "Tyranids" (post-library-removal
    // of "Library - Tyranids") produce the same key.
    final sep = key.indexOf(' - ');
    if (sep != -1) {
      key = key.substring(sep + 3).trim();
    }
    return key;
  }

  /// Removes the word "Library" from [stem], preserving original casing of
  /// the remainder and cleaning up leftover punctuation/spaces.
  ///
  /// Used to build a human-readable display name for orphan library files
  /// (library `.cat` files that have no paired primary).
  ///
  /// Example: `"Library - Astartes Heresy Legends"` → `"Astartes Heresy Legends"`
  static String _stripLibraryLabel(String stem) {
    var result = stem.replaceAll(RegExp(r'library', caseSensitive: false), '');
    result = result.replaceAll(RegExp(r' {2,}'), ' ').trim();
    result = result.replaceAll(RegExp(r'^[\s\-]+|[\s\-]+$'), '').trim();
    return result;
  }

  /// Builds a sorted list of [FactionOption]s from [tree].
  ///
  /// **Group-by algorithm** — deterministic, filename-pair based:
  /// 1. Classify each `.cat` stem as library (`_isLibraryFile`) or primary.
  /// 2. Index library stems by `_pairKey`.
  /// 3. Emit one [FactionOption] per primary key:
  ///    - [FactionOption.displayName] = lex-smallest primary stem (exact, no
  ///      prefix stripping — filenames are never shown in the UI).
  ///    - [FactionOption.primaryPath] = path of that stem.
  ///    - [FactionOption.libraryPaths] = paths of all library stems whose
  ///      `_pairKey` matches, sorted.
  /// 4. Orphan libraries (no paired primary): emit one [FactionOption] per
  ///    unpaired library key, with display name = stem stripped of "Library".
  /// 5. Sort ascending by display name (case-insensitive), stable tie-break
  ///    by path.
  List<FactionOption> availableFactions(RepoTreeResult tree) {
    final stemToPath = <String, String>{};
    final primaryStems = <String>[];
    final libraryStems = <String>[];

    for (final entry in tree.catalogFiles) {
      final base = entry.path.split('/').last;
      final stem =
          base.endsWith('.cat') ? base.substring(0, base.length - 4) : base;
      stemToPath[stem] = entry.path;
      if (_isLibraryFile(stem)) {
        libraryStems.add(stem);
      } else {
        primaryStems.add(stem);
      }
    }

    // Index library stems by pair key.
    final libsByKey = <String, List<String>>{};
    for (final lib in libraryStems) {
      libsByKey.putIfAbsent(_pairKey(lib), () => []).add(lib);
    }

    // Group primaries by pair key; collapse to one entry (lex-smallest stem).
    final primaryByKey = <String, List<String>>{};
    for (final p in primaryStems) {
      primaryByKey.putIfAbsent(_pairKey(p), () => []).add(p);
    }

    final options = <FactionOption>[];

    // Step 3: one row per primary group.
    for (final kv in primaryByKey.entries) {
      final primaries = kv.value..sort();
      final canonical = primaries.first; // lex-smallest for determinism
      final libs = (libsByKey[kv.key] ?? [])..sort();
      options.add(FactionOption(
        displayName: canonical,
        primaryPath: stemToPath[canonical]!,
        libraryPaths: libs.map((s) => stemToPath[s]!).toList(),
      ));
    }

    // Step 4: orphan libraries — library stems whose pairKey has no primary.
    final pairedKeys = primaryByKey.keys.toSet();
    for (final kv in libsByKey.entries) {
      if (pairedKeys.contains(kv.key)) continue; // already paired
      final libs = kv.value..sort();
      final canonical = libs.first;
      options.add(FactionOption(
        displayName: _stripLibraryLabel(canonical),
        primaryPath: stemToPath[canonical]!,
      ));
    }

    options.sort((a, b) {
      final cmp =
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      return cmp != 0 ? cmp : a.primaryPath.compareTo(b.primaryPath);
    });
    return options;
  }

  /// Downloads a faction's primary catalog and dependencies, then runs the
  /// pipeline immediately (one-tap import).
  ///
  /// Flow:
  /// 1. Marks slot [SlotStatus.fetching] with [faction.displayName] as the name.
  /// 2. Downloads primary `.cat` bytes.
  /// 3. Pre-flight scans for `catalogueLinks` and fetches missing dep bytes.
  /// 4. Marks slot [SlotStatus.ready].
  /// 5. Immediately calls [loadSlot] (if [gameSystemFile] is set).
  ///
  /// If [gameSystemFile] is not yet set, the slot stays at [SlotStatus.ready]
  /// so the user can set it and then tap "Load".
  Future<void> loadFactionIntoSlot(
    int slot,
    FactionOption faction,
    SourceLocator locator,
  ) async {
    // Not implemented — data source replaced in Phase 2 (Wahapedia import).
    _setSlot(
      slot,
      SlotState(
        status: SlotStatus.error,
        catalogPath: faction.primaryPath,
        catalogName: faction.displayName,
        errorMessage: 'Import not yet implemented. Update in progress.',
      ),
    );
  }

  /// Fetches a .gst file from GitHub and sets it as the game system.
  ///
  /// Returns true on success. On failure, sets [resolverError] and
  /// transitions to [ImportStatus.failed].
  Future<bool> fetchAndSetGameSystem(
    SourceLocator locator,
    String gstPath,
  ) async {
    // Not implemented — data source replaced in Phase 2 (Wahapedia import).
    _resolverError = const BsdResolverException('Import not yet implemented.');
    notifyListeners();
    return false;
  }

  // --- File Selection Methods ---

  void setSourceLocator(SourceLocator locator) {
    _sourceLocator = locator;
    notifyListeners();
  }

  /// Clear all state and start fresh.
  void clear() {
    _gameSystemFile = null;
    _sourceLocator = null;
    _reset();
    notifyListeners();
  }

  // --- Per-Slot Methods ---

  /// Runs the M2-M9 pipeline for slot [slot].
  ///
  /// Slot must be in [SlotStatus.ready]. Requires [gameSystemFile] to be set.
  /// On success transitions to [SlotStatus.loaded] with an IndexBundle.
  Future<void> loadSlot(int slot) async {
    assert(slot >= 0 && slot < kMaxSelectedCatalogs, 'Invalid slot index');
    final s = _slots[slot];
    if (s.status != SlotStatus.ready) return;
    if (_gameSystemFile == null) {
      _setSlot(
        slot,
        s.copyWith(
          status: SlotStatus.error,
          errorMessage: 'Game system file not set.',
        ),
      );
      return;
    }

    _setSlot(slot, s.copyWith(status: SlotStatus.building));

    try {
      final acquireService = _acquireServiceFactory != null
          ? _acquireServiceFactory!(_appDataRoot)
          : AcquireService(storage: AcquireStorage(appDataRoot: _appDataRoot));

      final rawBundle = await acquireService.buildBundle(
        gameSystemBytes: _gameSystemFile!.bytes,
        gameSystemExternalFileName: _gameSystemFile!.fileName,
        primaryCatalogBytes: s.fetchedBytes!,
        primaryCatalogExternalFileName: s.catalogName!,
        requestDependencyBytes: _requestDependencyBytes,
        source: s.sourceLocator ?? _defaultSourceLocator(),
      );

      // Stash bundle so _saveSession() can read M1 storage paths.
      _slotBundles[slot] = rawBundle;

      final indexBundle = await _runPipelineForBundle(rawBundle);
      _indexBundles['slot_$slot'] = indexBundle;

      _setSlot(
        slot,
        _slots[slot].copyWith(
          status: SlotStatus.loaded,
          indexBundle: indexBundle,
        ),
      );
      await _saveSession();
    } on AcquireFailure catch (e) {
      if (e.missingTargetIds.isNotEmpty) {
        final sorted = List<String>.of(e.missingTargetIds)..sort();
        _setSlot(
          slot,
          _slots[slot].copyWith(
            status: SlotStatus.error,
            errorMessage:
                '${sorted.length} missing dependenc${sorted.length == 1 ? 'y' : 'ies'}',
            missingTargetIds: List.unmodifiable(sorted),
          ),
        );
        // Attempt auto-resolution via BsdResolver
        await _autoResolveSlotDeps(slot, sorted);
      } else {
        _setSlot(
          slot,
          _slots[slot].copyWith(
            status: SlotStatus.error,
            errorMessage: e.message,
          ),
        );
      }
    } catch (e) {
      _setSlot(
        slot,
        _slots[slot].copyWith(
          status: SlotStatus.error,
          errorMessage: e.toString(),
        ),
      );
    }
  }

  Future<void> _autoResolveSlotDeps(
    int slot,
    List<String> missingIds,
  ) async {
    // No-op — BSD resolver removed. Slot stays in error; user can retry.
  }

  /// Retries loading a slot that failed with bytes still available.
  ///
  /// If the slot is in [SlotStatus.error] and has [SlotState.fetchedBytes],
  /// transitions it back to [SlotStatus.ready] and re-runs [loadSlot].
  /// Does nothing if the slot has no bytes or is not in the error state.
  Future<void> retrySlot(int slot) async {
    assert(slot >= 0 && slot < kMaxSelectedCatalogs, 'Invalid slot index');
    final s = _slots[slot];
    if (s.status != SlotStatus.error || s.fetchedBytes == null) return;
    _setSlot(
      slot,
      s.copyWith(
        status: SlotStatus.ready,
        errorMessage: null,
        missingTargetIds: const [],
      ),
    );
    await loadSlot(slot);
  }

  /// Clears a slot back to [SlotStatus.empty].
  void clearSlot(int slot) {
    assert(slot >= 0 && slot < kMaxSelectedCatalogs, 'Invalid slot index');
    _indexBundles.remove('slot_$slot');
    _slotBundles.remove(slot);
    _setSlot(slot, const SlotState());
  }

  void _setSlot(int slot, SlotState state) {
    final updated = List<SlotState>.of(_slots);
    updated[slot] = state;
    _slots = List.unmodifiable(updated);

    // Boot perf: capture first-slot-loaded timestamp and emit timing log.
    if (state.status == SlotStatus.loaded &&
        _tSlot0Loaded == null &&
        _t0 != null) {
      _tSlot0Loaded = DateTime.now();
      _emitBootPerfLog();
    }

    notifyListeners();
  }

  /// Emits a single [debugPrint] line with cumulative boot timing.
  ///
  /// Only called once per boot, immediately after the first slot loads.
  /// Timing covers: controller init → labels visible → first slot loaded.
  void _emitBootPerfLog() {
    final t0 = _t0;
    final tLv = _tLabelsVisible;
    final tS0 = _tSlot0Loaded;
    if (t0 == null || tS0 == null) return;

    final totalMs = tS0.difference(t0).inMilliseconds;
    final labelsMs = tLv != null ? tLv.difference(t0).inMilliseconds : -1;
    final buildMs = tLv != null ? tS0.difference(tLv).inMilliseconds : -1;

    debugPrint(
      '[BOOT PERF] t0→labels: ${labelsMs}ms | '
      'labels→first-loaded: ${buildMs}ms | '
      'total: ${totalMs}ms',
    );
  }

  /// Demotes slot build state when the game system changes.
  ///
  /// Loaded/building/error slots with fetched bytes → ready.
  /// Slots without fetched bytes are unaffected.
  void _demoteSlotBuildState() {
    final updated = _slots.map((s) {
      if (s.fetchedBytes != null &&
          (s.status == SlotStatus.loaded ||
              s.status == SlotStatus.building ||
              s.status == SlotStatus.error)) {
        return SlotState(
          status: SlotStatus.ready,
          catalogPath: s.catalogPath,
          catalogName: s.catalogName,
          sourceLocator: s.sourceLocator,
          fetchedBytes: s.fetchedBytes,
        );
      }
      return s;
    }).toList();
    _slots = List.unmodifiable(updated);
  }

  void _reset() {
    _status = ImportStatus.idle;
    _statusMessage = null;
    _errorMessage = null;
    _indexBundles.clear();
    _resolvedDependencies.clear();
    _resolverError = null;
    _demoteSlotBuildState();
  }

  // --- Private Methods ---

  Future<List<int>?> _requestDependencyBytes(String targetId) async {
    // Check session cache first
    final cached = _resolvedDependencies[targetId];
    if (cached != null) {
      return cached;
    }

    // Not in cache, will be requested during resolution phase
    return null;
  }

  /// Runs the M2-M9 pipeline on a raw bundle and returns the IndexBundle.
  ///
  /// Does not update global status; used by per-slot loading.
  Future<IndexBundle> _runPipelineForBundle(RawPackBundle rawBundle) async {
    final parseService = ParseService();
    final parsedBundle = await parseService.parseBundle(rawBundle: rawBundle);

    final wrapService = WrapService();
    final wrappedBundle =
        await wrapService.wrapBundle(parsedBundle: parsedBundle);

    final linkService = LinkService();
    final linkedBundle =
        await linkService.linkBundle(wrappedBundle: wrappedBundle);

    final bindService = BindService();
    final boundBundle =
        await bindService.bindBundle(linkedBundle: linkedBundle);

    final indexService = IndexService();
    return indexService.buildIndex(boundBundle);
  }

  SourceLocator _defaultSourceLocator() {
    return const SourceLocator(
      sourceKey: 'local_import',
      sourceUrl: '',
    );
  }

  // --- Session Persistence Methods ---

  /// Saves the current session for later reload.
  ///
  /// Called automatically on successful build. Uses M1 storage paths from
  /// stashed [RawPackBundle]s (per-slot flow) or [SelectedFile.filePath]
  /// (legacy flow) for file location. Phase 11E fields enable instant label
  /// restore on cold boot without loading file bytes.
  Future<void> _saveSession() async {
    if (_persistenceService == null) return;

    // Determine game system M1 path: prefer stashed bundle, fall back to
    // SelectedFile.filePath (legacy/reload path).
    String? gsPath = _gameSystemFile?.filePath;
    if (_slotBundles.isNotEmpty) {
      gsPath ??= _slotBundles.values.first.gameSystemMetadata.storedPath;
    }
    if (gsPath == null) return;

    // Build list of persisted catalogs from per-slot bundles.
    final persistedCatalogs = <PersistedCatalog>[];
    final allDepPaths = <String, String>{};

    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      if (slot.status != SlotStatus.loaded) continue;

      final bundle = _slotBundles[i];
      if (bundle != null) {
        // Per-slot flow: M1 paths from RawPackBundle metadata.
        final depPaths = <String, String>{};
        for (var j = 0; j < bundle.dependencyCatalogMetadatas.length; j++) {
          final depMeta = bundle.dependencyCatalogMetadatas[j];
          final depPreflight = bundle.dependencyCatalogPreflights[j];
          depPaths[depPreflight.rootId] = depMeta.storedPath;
        }
        allDepPaths.addAll(depPaths);

        persistedCatalogs.add(PersistedCatalog(
          path: bundle.primaryCatalogMetadata.storedPath,
          rootId: bundle.primaryCatalogPreflight.rootId,
          factionDisplayName: slot.catalogName,
          primaryCatRepoPath: slot.catalogPath,
          dependencyStoredPaths: depPaths.isNotEmpty ? depPaths : null,
        ));
      } else if (slot.catalogPath != null) {
        // Reload flow: use whatever path we already have.
        persistedCatalogs.add(PersistedCatalog(
          path: slot.catalogPath!,
          factionDisplayName: slot.catalogName,
          primaryCatRepoPath: slot.catalogPath,
        ));
      }
    }

    if (persistedCatalogs.isEmpty) return;

    final session = PersistedSession(
      gameSystemPath: gsPath,
      gameSystemDisplayName: gameSystemDisplayName,
      selectedCatalogs: persistedCatalogs,
      repoUrl: _sourceLocator?.sourceUrl,
      branch: _sourceLocator?.branch,
      sourceKey: _sourceLocator?.sourceKey,
      dependencyPaths: allDepPaths,
      savedAt: DateTime.now(),
    );

    await _persistenceService!.saveSession(session);
  }

  /// Clears any persisted session.
  Future<void> clearPersistedSession() async {
    if (_persistenceService != null) {
      await _persistenceService!.clearSession();
    }
    _hasPersistedSession = false;
    _persistedSession = null;
    notifyListeners();
  }
}
