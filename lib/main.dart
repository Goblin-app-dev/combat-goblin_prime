import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'modules/wahapedia/wahapedia_service.dart';
import 'ui/app_shell.dart';
import 'ui/import/import_session_controller.dart';
import 'ui/import/import_session_provider.dart';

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
        _importController.refreshWahapediaData().catchError(
          (Object e) {
            // Network unavailable or fetch failed — user sees CTA in Downloads.
            debugPrint('[CombatGoblin] Background seed failed: $e');
          },
          test: (e) => e is Exception,
        );
      }
    }).catchError(
      (Object e) {
        debugPrint('[CombatGoblin] Cache read failed during seed check: $e');
      },
      test: (e) => e is Exception,
    );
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
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
          useMaterial3: true,
        ),
        home: const AppShell(),
      ),
    );
  }
}
