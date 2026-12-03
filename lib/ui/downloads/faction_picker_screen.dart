import 'package:flutter/material.dart';

import 'package:combat_goblin_prime/ui/import/import_session_controller.dart';
import 'package:combat_goblin_prime/ui/import/import_session_provider.dart';

/// Screen for selecting a faction to load into a catalog slot.
///
/// Shows a searchable list of [FactionOption]s from the Wahapedia cache.
///
/// **Highlight-and-replace model**: the currently loaded faction (if any) is
/// highlighted with a check mark. Tapping a different faction immediately
/// replaces the slot. "Clear" is available as a separate action in the AppBar.
class FactionPickerScreen extends StatefulWidget {
  /// Index of the slot this picker is acting on.
  final int slotIndex;

  /// Factions available in the Wahapedia cache.
  final List<FactionOption> factions;

  /// Faction ID of the currently loaded faction (for highlight). Null if empty.
  final String? currentFactionPath;

  const FactionPickerScreen({
    super.key,
    required this.slotIndex,
    required this.factions,
    this.currentFactionPath,
  });

  @override
  State<FactionPickerScreen> createState() => _FactionPickerScreenState();
}

class _FactionPickerScreenState extends State<FactionPickerScreen> {
  final _filterController = TextEditingController();
  String _filter = '';

  /// True while loadFactionIntoSlot is running (prevents double-tap).
  bool _loading = false;

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  List<FactionOption> get _filtered {
    if (_filter.isEmpty) return widget.factions;
    final q = _filter.toLowerCase();
    return widget.factions
        .where((f) => f.displayName.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _pick(FactionOption faction) async {
    if (_loading) return;
    setState(() => _loading = true);
    final controller = ImportSessionProvider.of(context);
    await controller.loadWahapediaFaction(widget.slotIndex, faction.factionId);
    if (mounted) Navigator.of(context).pop();
  }

  void _clearSlot() {
    ImportSessionProvider.of(context).clearSlot(widget.slotIndex);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final displayed = _filtered;

    return Scaffold(
      appBar: AppBar(
        title: Text('Slot ${widget.slotIndex + 1} — Pick Faction'),
        actions: [
          TextButton(
            onPressed: _loading ? null : _clearSlot,
            child: const Text('Clear Slot'),
          ),
        ],
      ),
      body: Column(
        children: [
          // Search / filter field
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _filterController,
              autofocus: false,
              decoration: const InputDecoration(
                hintText: 'Filter factions...',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _filter = v),
            ),
          ),

          // Loading progress bar
          if (_loading) const LinearProgressIndicator(),

          // Faction list
          Expanded(
            child: displayed.isEmpty
                ? const Center(child: Text('No factions found.'))
                : ListView.builder(
                    itemCount: displayed.length,
                    itemBuilder: (context, index) {
                      final faction = displayed[index];
                      final isCurrent =
                          faction.factionId == widget.currentFactionPath;
                      return ListTile(
                        leading: isCurrent
                            ? const Icon(
                                Icons.check_circle,
                                color: Colors.green,
                              )
                            : const Icon(Icons.circle_outlined),
                        title: Text(faction.displayName),
                        selected: isCurrent,
                        enabled: !_loading,
                        onTap: () => _pick(faction),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
