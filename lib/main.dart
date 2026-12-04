import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'modules/wahapedia/wahapedia_service.dart';
import 'ui/app_shell.dart';
import 'ui/import/import_session_controller.dart';
import 'ui/import/import_session_provider.dart';

// Linux Mint sage green anchor; brass tertiary as split-complementary accent.
// Surfaces use olive-tinted near-blacks to match the grimdark 40K aesthetic
// (same logic as Dawn of War / Space Marine 2 dark UI).
const _seedGreen = Color(0xFF87A556);
const _brassAccent = Color(0xFFC4973B);

ThemeData _buildDarkTheme() {
  final base = ColorScheme.fromSeed(
    seedColor: _seedGreen,
    brightness: Brightness.dark,
  );
  final cs = base.copyWith(
    surface: const Color(0xFF1C2018),
    surfaceContainerLowest: const Color(0xFF12140F),
    surfaceContainerLow: const Color(0xFF1C2018),
    surfaceContainer: const Color(0xFF262C22),
    surfaceContainerHigh: const Color(0xFF303728),
    surfaceContainerHighest: const Color(0xFF3A4034),
    tertiary: _brassAccent,
    onTertiary: const Color(0xFF12140F),
    tertiaryContainer: const Color(0xFF3D2E0A),
    onTertiaryContainer: const Color(0xFFF5CF85),
  );
  return ThemeData(colorScheme: cs, useMaterial3: true);
}

ThemeData _buildLightTheme() {
  final base = ColorScheme.fromSeed(seedColor: _seedGreen);
  final cs = base.copyWith(
    tertiary: _brassAccent,
    onTertiary: Colors.white,
    tertiaryContainer: const Color(0xFFFFF0CC),
    onTertiaryContainer: const Color(0xFF3D2E0A),
  );
  return ThemeData(colorScheme: cs, useMaterial3: true);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final supportDir = await getApplicationSupportDirectory();
  final appDataRoot = Directory(p.join(supportDir.path, 'combat_goblin'));
  await appDataRoot.create(recursive: true);
  runApp(CombatGoblinApp(appDataRoot: appDataRoot));
}

class CombatGoblinApp extends StatefulWidget {
  const CombatGoblinApp({super.key, required this.appDataRoot});

  final Directory appDataRoot;

  @override
  State<CombatGoblinApp> createState() => _CombatGoblinAppState();
}

class _CombatGoblinAppState extends State<CombatGoblinApp> {
  late final WahapediaService _wahapediaService;
  late final ImportSessionController _importController;

  @override
  void initState() {
    super.initState();
    _wahapediaService = WahapediaService(
      storageRoot: widget.appDataRoot.path,
    );
    _importController = ImportSessionController(
      appDataRoot: widget.appDataRoot,
      wahapediaService: _wahapediaService,
    );
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final persistDir = Directory(p.join(widget.appDataRoot.path, 'session'));
    final persistService =
        SessionPersistenceService(storageRoot: persistDir.path);
    // Restore last session on boot (fails silently).
    await _importController.initPersistenceAndRestore(persistService);
    // First-launch: seed faction data in the background if cache is empty.
    _seedIfEmpty();
  }

  /// Downloads Wahapedia data on first launch (best-effort, never throws).
  ///
  /// Runs in the background so it does not block the UI. The Downloads
  /// screen shows a CTA card while the cache is empty and updates
  /// automatically once the fetch completes via controller notifyListeners.
  void _seedIfEmpty() {
    _importController.cachedFactionNames().then((names) {
      if (names.isEmpty) {
        _importController.refreshWahapediaData().catchError((Object e) {
          // Network unavailable or fetch failed — user sees CTA in Downloads.
          debugPrint('[CombatGoblin] Background seed failed: $e');
        });
      }
    }).catchError((Object e) {
      debugPrint('[CombatGoblin] Cache read failed during seed check: $e');
    });
  }

  @override
  void dispose() {
    _importController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ImportSessionProvider(
      controller: _importController,
      child: MaterialApp(
        title: 'Combat Goblin',
        theme: _buildLightTheme(),
        darkTheme: _buildDarkTheme(),
        themeMode: ThemeMode.system,
        home: const AppShell(),
      ),
    );
  }
}
