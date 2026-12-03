import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:combat_goblin_prime/modules/m1_acquire/models/source_locator.dart';
import 'package:combat_goblin_prime/modules/m9_index/m9_index.dart';
import 'package:combat_goblin_prime/modules/wahapedia/wahapedia_service.dart';
import 'package:combat_goblin_prime/services/session_persistence_service.dart';

export 'package:combat_goblin_prime/modules/m1_acquire/models/source_locator.dart'
    show SourceLocator;
export 'package:combat_goblin_prime/services/session_persistence_service.dart'
    show PersistedSession, SessionPersistenceService;

/// Build status for import workflow.
enum ImportStatus {
  /// Initial state, waiting for file selection.
  idle,

  /// Preparing pack storage (scanning files).
  preparing,

  /// Running pipeline.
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

  /// Root ID extracted from the file.
  final String? rootId;

  const SelectedFile({
    required this.fileName,
    required this.bytes,
    this.filePath,
    this.rootId,
  });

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
class FactionOption {
  /// User-facing display name.
  final String displayName;

  /// Wahapedia faction ID.
  final String factionId;

  const FactionOption({
    required this.displayName,
    required this.factionId,
  });
}

/// Status of an individual catalog slot.
enum SlotStatus {
  /// No faction assigned.
  empty,

  /// Downloading / restoring.
  fetching,

  /// Bytes in memory, awaiting pipeline.
  ready,

  /// Building IndexBundle.
  building,

  /// IndexBundle built and available for search.
  loaded,

  /// Import failed.
  error,
}

/// Immutable state for a single catalog slot.
class SlotState {
  final SlotStatus status;

  /// Wahapedia factionId (e.g. `'000001234'`).
  final String? catalogPath;

  /// Display name (faction name).
  final String? catalogName;

  /// Retained for backward compatibility with SourceLocator-based flow.
  final SourceLocator? sourceLocator;

  /// Retained for compat; unused in the Wahapedia path.
  final Uint8List? fetchedBytes;

  final String? errorMessage;

  /// Unused in Wahapedia path; kept for compat.
  final List<String> missingTargetIds;

  /// Built index, available after [SlotStatus.loaded].
  final IndexBundle? indexBundle;

  /// True during boot restore to show "Restoring…" in the UI.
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

  bool get isSearchable => indexBundle != null;
  bool get hasMissingDeps => missingTargetIds.isNotEmpty;
}

/// Result of the non-blocking update check.
enum UpdateCheckStatus {
  unknown,
  upToDate,
  updatesAvailable,
  failed,
}

/// Maximum number of user-selected factions loaded simultaneously.
const int kMaxSelectedCatalogs = 2;

/// Controller for import session state.
///
/// Manages:
/// - Per-slot Wahapedia faction loading and status ([SlotState])
/// - Wahapedia data refresh and cache management
/// - Build status progression
/// - Cached [IndexBundle]s (per slot)
/// - Session persistence (faction IDs, not BSD file paths)
///
/// ## Per-Slot Model
///
/// The controller manages [kMaxSelectedCatalogs] independent faction slots.
/// Each slot is loaded via [loadWahapediaFaction] with a Wahapedia faction ID.
///
/// Uses ChangeNotifier for minimal state management without external deps.
///
/// ## Public API
///
/// - [loadWahapediaFaction] — load one faction into a slot from local cache
/// - [refreshWahapediaData] — re-fetch all CSVs from GitHub
/// - [cachedFactionNames] — faction IDs → display names from cache
/// - [slotIndexBundles] — all loaded IndexBundles keyed by `slot_N`
class ImportSessionController extends ChangeNotifier {
  // --- Build State ---

  ImportStatus _status = ImportStatus.idle;
  ImportStatus get status => _status;

  String? _statusMessage;
  String? get statusMessage => _statusMessage;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  // --- Cached Bundles ---

  final Map<String, IndexBundle> _indexBundles = {};
  Map<String, IndexBundle> get indexBundles => Map.unmodifiable(_indexBundles);

  // --- Source Locator (compat) ---

  SourceLocator? _sourceLocator;
  SourceLocator? get sourceLocator => _sourceLocator;

  @visibleForTesting
  void setSourceLocatorForTesting(SourceLocator locator) {
    _sourceLocator = locator;
  }

  // --- Services ---

  SessionPersistenceService? _persistenceService;
  WahapediaService? _wahapediaService;

  // --- Session Persistence ---

  bool _hasPersistedSession = false;
  bool get hasPersistedSession => _hasPersistedSession;

  PersistedSession? _persistedSession;
  PersistedSession? get persistedSession => _persistedSession;

  final Directory? _appDataRoot;

  // --- Per-Slot State ---

  List<SlotState> _slots = const [SlotState(), SlotState()];

  SlotState slotState(int index) => _slots[index];
  List<SlotState> get slots => List.unmodifiable(_slots);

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

  bool get hasAnyLoaded => _slots.any((s) => s.status == SlotStatus.loaded);

  // --- Update Check State ---

  UpdateCheckStatus _updateCheckStatus = UpdateCheckStatus.unknown;
  UpdateCheckStatus get updateCheckStatus => _updateCheckStatus;
  bool get updateAvailable =>
      _updateCheckStatus == UpdateCheckStatus.updatesAvailable;

  DateTime? _lastUpdateCheckAt;
  DateTime? get lastUpdateCheckAt => _lastUpdateCheckAt;

  DateTime? _lastSyncAt;
  DateTime? get lastSyncAt => _lastSyncAt;

  List<String> _changedRepoPaths = const [];
  List<String> get changedRepoPaths => List.unmodifiable(_changedRepoPaths);

  bool _updateAffectsGameSystem = false;
  bool get updateAffectsGameSystem => _updateAffectsGameSystem;

  List<int> _affectedSlotsForUpdate = const [];
  List<int> get affectedSlotsForUpdate => List.unmodifiable(_affectedSlotsForUpdate);

  bool _isUpdating = false;
  bool get isUpdating => _isUpdating;

  // --- Boot Perf State ---

  DateTime? _t0;
  DateTime? _tLabelsVisible;
  DateTime? _tSlot0Loaded;

  // --- Constructor ---

  ImportSessionController({
    Directory? appDataRoot,
    SessionPersistenceService? persistenceService,
    WahapediaService? wahapediaService,
  })  : _appDataRoot = appDataRoot,
        _persistenceService = persistenceService,
        _wahapediaService = wahapediaService;

  // --- Init ---

  /// Initialises the Wahapedia service if it was not injected at construction.
  ///
  /// Call this once the app data root is available (e.g. after path_provider resolves).
  void initWahapediaService(String storageRoot) {
    _wahapediaService ??= WahapediaService(storageRoot: storageRoot);
  }

  Future<void> initPersistence(SessionPersistenceService service) async {
    _persistenceService = service;
    await _checkForPersistedSession();
  }

  /// Sets the persistence service and auto-restores the last session on boot.
  ///
  /// Two-phase restore:
  /// 1. **Instant labels** — populates slot display names from persisted metadata.
  /// 2. **Background rebuild** — reloads IndexBundles from Wahapedia cache.
  Future<void> initPersistenceAndRestore(
    SessionPersistenceService service,
  ) async {
    _t0 = DateTime.now();
    _persistenceService = service;
    await _checkForPersistedSession();
    if (!_hasPersistedSession || _persistedSession == null) return;

    final session = _persistedSession!;
    _restoreLabelsFromSnapshot(session);
    try {
      await _rebuildFromSnapshot(session);
    } catch (_) {
      // Fail silently; labels remain visible.
    }
  }

  void _restoreLabelsFromSnapshot(PersistedSession session) {
    if (session.gameSystemDisplayName != null) {
      _gameSystemFile = SelectedFile(
        fileName: '${session.gameSystemDisplayName}.gst',
        bytes: Uint8List(0),
      );
    }

    final updated = List<SlotState>.of(_slots);
    for (var i = 0; i < session.selectedCatalogs.length && i < kMaxSelectedCatalogs; i++) {
      final pc = session.selectedCatalogs[i];
      updated[i] = SlotState(
        status: SlotStatus.fetching,
        catalogPath: pc.primaryCatRepoPath ?? pc.path,
        catalogName: pc.factionDisplayName,
        isBootRestoring: true,
      );
    }
    _slots = List.unmodifiable(updated);

    _hasPersistedSession = false;
    _tLabelsVisible = DateTime.now();
    notifyListeners();
  }

  Future<void> _rebuildFromSnapshot(PersistedSession session) async {
    // Wahapedia sessions store 'wahapedia' as the gameSystemPath marker.
    if (session.gameSystemPath == 'wahapedia' && _wahapediaService != null) {
      await _rebuildWahapediaSnapshot(session);
      return;
    }
    // Legacy BSD session format — no longer supported.
    _setAllSlotsError(
      'Legacy session format. Please re-select a faction from the data screen.',
    );
  }

  Future<void> _rebuildWahapediaSnapshot(PersistedSession session) async {
    if (_wahapediaService == null) return;
    final bundles = await _wahapediaService!.loadFromCache();
    final byPackId = <String, IndexBundle>{for (final b in bundles) b.packId: b};

    for (var i = 0; i < session.selectedCatalogs.length && i < kMaxSelectedCatalogs; i++) {
      final pc = session.selectedCatalogs[i];
      // pc.path stores the factionId; packId is 'wahapedia_{factionId}'.
      final bundle = byPackId['wahapedia_${pc.path}'];
      if (bundle == null) {
        _setSlot(i, _slots[i].copyWith(
          status: SlotStatus.error,
          errorMessage: 'Faction not in cache. Tap "Refresh Data" to download.',
          isBootRestoring: false,
        ));
        continue;
      }
      _indexBundles['slot_$i'] = bundle;
      _setSlot(i, _slots[i].copyWith(
        status: SlotStatus.loaded,
        indexBundle: bundle,
        isBootRestoring: false,
      ));
    }
  }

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

  // --- Update Check ---

  Future<void> checkForUpdates() => _performUpdateCheck();

  void checkForUpdatesAsync() {
    checkForUpdates(); // intentionally not awaited
  }

  Future<void> _performUpdateCheck() async {
    // No-op until Phase 2 (Wahapedia data refresh replaces BSD check).
  }

  Future<void> updateNow() async {
    // No-op until Phase 2.
  }

  Future<void> _checkForPersistedSession() async {
    if (_persistenceService == null) return;
    final session = await _persistenceService!.loadValidSession();
    _persistedSession = session;
    _hasPersistedSession = session != null;
    notifyListeners();
  }

  // --- Wahapedia Import Methods ---

  /// Loads a Wahapedia faction from the local cache into [slot].
  ///
  /// Sets the slot to [SlotStatus.error] if the faction is absent from cache.
  /// Call [refreshWahapediaData] first to populate the cache.
  Future<void> loadWahapediaFaction(int slot, String factionId) async {
    assert(slot >= 0 && slot < kMaxSelectedCatalogs, 'Invalid slot index');
    if (_wahapediaService == null) {
      _setSlot(slot, SlotState(
        status: SlotStatus.error,
        catalogPath: factionId,
        errorMessage: 'Data service not ready.',
      ));
      return;
    }

    _setSlot(slot, SlotState(
      catalogPath: factionId,
      status: SlotStatus.building,
    ));

    try {
      final bundles = await _wahapediaService!.loadFromCache();
      final packId = 'wahapedia_$factionId';
      final bundle = bundles.cast<IndexBundle?>().firstWhere(
        (b) => b!.packId == packId,
        orElse: () => null,
      );

      if (bundle == null) {
        _setSlot(slot, SlotState(
          status: SlotStatus.error,
          catalogPath: factionId,
          errorMessage: 'Faction not in cache. Tap "Refresh Data" to download.',
        ));
        return;
      }

      final names = await _wahapediaService!.cachedFactionNames();
      final displayName = names[factionId] ?? factionId;

      _indexBundles['slot_$slot'] = bundle;
      _setSlot(slot, SlotState(
        status: SlotStatus.loaded,
        catalogPath: factionId,
        catalogName: displayName,
        indexBundle: bundle,
      ));
      await _saveSession();
    } catch (e) {
      _setSlot(slot, SlotState(
        status: SlotStatus.error,
        catalogPath: factionId,
        errorMessage: 'Failed to load faction: $e',
      ));
    }
  }

  /// Re-fetches all Wahapedia CSV data from GitHub and rebuilds the cache.
  ///
  /// Throws [WahapediaFetchException] on network failure.
  Future<void> refreshWahapediaData() async {
    if (_wahapediaService == null) return;
    await _wahapediaService!.fetchAndCache();
    notifyListeners();
  }

  /// Returns faction names currently available in the Wahapedia cache.
  ///
  /// Returns an empty map if no cache exists.
  Future<Map<String, String>> cachedFactionNames() async {
    if (_wahapediaService == null) return const {};
    return _wahapediaService!.cachedFactionNames();
  }

  // --- File Selection Methods ---

  void setSourceLocator(SourceLocator locator) {
    _sourceLocator = locator;
    notifyListeners();
  }

  void clear() {
    _gameSystemFile = null;
    _sourceLocator = null;
    _reset();
    notifyListeners();
  }

  // --- Per-Slot Methods ---

  /// Loads the faction assigned to [slot] from the Wahapedia cache.
  ///
  /// Slot must be in [SlotStatus.ready] with a [SlotState.catalogPath] set
  /// (the factionId). For direct faction loading use [loadWahapediaFaction].
  Future<void> loadSlot(int slot) async {
    assert(slot >= 0 && slot < kMaxSelectedCatalogs, 'Invalid slot index');
    final s = _slots[slot];
    if (s.status != SlotStatus.ready) return;
    final factionId = s.catalogPath;
    if (factionId == null) {
      _setSlot(slot, s.copyWith(
        status: SlotStatus.error,
        errorMessage: 'No faction selected.',
      ));
      return;
    }
    await loadWahapediaFaction(slot, factionId);
  }

  /// Retries loading a slot that failed.
  Future<void> retrySlot(int slot) async {
    assert(slot >= 0 && slot < kMaxSelectedCatalogs, 'Invalid slot index');
    final s = _slots[slot];
    if (s.status != SlotStatus.error) return;
    final factionId = s.catalogPath;
    if (factionId == null) return;
    await loadWahapediaFaction(slot, factionId);
  }

  void clearSlot(int slot) {
    assert(slot >= 0 && slot < kMaxSelectedCatalogs, 'Invalid slot index');
    _indexBundles.remove('slot_$slot');
    _setSlot(slot, const SlotState());
  }

  void _setSlot(int slot, SlotState state) {
    final updated = List<SlotState>.of(_slots);
    updated[slot] = state;
    _slots = List.unmodifiable(updated);

    if (state.status == SlotStatus.loaded &&
        _tSlot0Loaded == null &&
        _t0 != null) {
      _tSlot0Loaded = DateTime.now();
      _emitBootPerfLog();
    }

    notifyListeners();
  }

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
    _demoteSlotBuildState();
  }

  // --- Session Persistence Methods ---

  /// Saves loaded faction IDs to persistence for boot-restore.
  Future<void> _saveSession() async {
    if (_persistenceService == null) return;

    final persistedCatalogs = <PersistedCatalog>[];
    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      if (slot.status != SlotStatus.loaded || slot.indexBundle == null) continue;
      // packId is 'wahapedia_{factionId}'; strip prefix to store factionId.
      final packId = slot.indexBundle!.packId;
      final factionId = packId.startsWith('wahapedia_')
          ? packId.substring('wahapedia_'.length)
          : packId;
      persistedCatalogs.add(PersistedCatalog(
        path: factionId,
        factionDisplayName: slot.catalogName,
      ));
    }
    if (persistedCatalogs.isEmpty) return;

    final session = PersistedSession(
      gameSystemPath: 'wahapedia',
      gameSystemDisplayName: 'Warhammer 40,000 11th Ed',
      selectedCatalogs: persistedCatalogs,
      dependencyPaths: const {},
      savedAt: DateTime.now(),
    );
    await _persistenceService!.saveSession(session);
  }

  Future<void> clearPersistedSession() async {
    if (_persistenceService != null) {
      await _persistenceService!.clearSession();
    }
    _hasPersistedSession = false;
    _persistedSession = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _wahapediaService?.dispose();
    super.dispose();
  }

  // --- Private helpers ---

  // Retained for compat; not used in Wahapedia path.
  SelectedFile? _gameSystemFile;
  SelectedFile? get gameSystemFile => _gameSystemFile;

  String? get gameSystemDisplayName {
    final name = _gameSystemFile?.fileName;
    if (name == null) return null;
    return name.endsWith('.gst') ? name.substring(0, name.length - 4) : name;
  }
}
