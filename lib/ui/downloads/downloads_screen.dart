import 'package:flutter/material.dart';

import 'package:combat_goblin_prime/ui/downloads/faction_picker_screen.dart';
import 'package:combat_goblin_prime/ui/import/import_session_controller.dart';
import 'package:combat_goblin_prime/ui/import/import_session_provider.dart';

/// Data import screen — lets users download Wahapedia faction data and load
/// factions into search slots.
///
/// Two sections:
/// 1. Slot panels — show current load state; "Select Faction" opens the picker.
/// 2. Cache status — count of available factions; prompts refresh when empty.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  List<FactionOption>? _factions; // null = loading, [] = cache empty
  bool _refreshing = false;
  String? _refreshError;
  ImportSessionController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = ImportSessionProvider.of(context);
    if (_controller != controller) {
      _controller?.removeListener(_onControllerChanged);
      _controller = controller;
      _controller!.addListener(_onControllerChanged);
    }
    if (_factions == null && !_refreshing) {
      _loadFactions();
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onControllerChanged);
    super.dispose();
  }

  /// Called whenever the controller notifies (e.g. after a background seed).
  /// Reloads the faction list if it is empty so the screen updates automatically.
  void _onControllerChanged() {
    if (!_refreshing && (_factions == null || _factions!.isEmpty)) {
      _loadFactions();
    }
  }

  Future<void> _loadFactions() async {
    final controller = ImportSessionProvider.of(context);
    final names = await controller.cachedFactionNames();
    if (!mounted) return;
    final sorted = names.entries
        .map((e) => FactionOption(displayName: e.value, factionId: e.key))
        .toList()
      ..sort((a, b) =>
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    setState(() => _factions = sorted);
  }

  Future<void> _refresh() async {
    setState(() {
      _refreshing = true;
      _refreshError = null;
    });
    final controller = ImportSessionProvider.of(context);
    try {
      await controller.refreshWahapediaData();
      await _loadFactions();
    } catch (e) {
      if (mounted) setState(() => _refreshError = 'Download failed: $e');
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _openPicker(BuildContext context, int slotIndex) {
    final factions = _factions;
    if (factions == null || factions.isEmpty) return;
    final controller = ImportSessionProvider.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FactionPickerScreen(
          slotIndex: slotIndex,
          factions: factions,
          currentFactionPath: controller.slotState(slotIndex).catalogPath,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ImportSessionProvider.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => _build(context, controller),
    );
  }

  Widget _build(BuildContext context, ImportSessionController controller) {
    final canPick = _factions != null && _factions!.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // --- Header ---
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Army Data',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Powered by Wahapedia (wahapedia.ru)',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            if (_refreshing)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                icon: const Icon(Icons.sync),
                tooltip: 'Download latest data from Wahapedia',
                onPressed: _refresh,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),

        if (_refreshError != null) ...[
          const SizedBox(height: 6),
          Text(
            _refreshError!,
            style: TextStyle(fontSize: 12, color: Colors.red.shade700),
          ),
        ],

        const SizedBox(height: 16),

        // --- Slot panels ---
        for (var i = 0; i < kMaxSelectedCatalogs; i++) ...[
          _SlotPanel(
            index: i,
            slotState: controller.slotState(i),
            canPick: canPick,
            onSelectFaction: () => _openPicker(context, i),
            onClear: () => controller.clearSlot(i),
            onRetry: () => controller.retrySlot(i),
          ),
          const SizedBox(height: 10),
        ],

        const SizedBox(height: 6),

        // --- Cache status ---
        _CacheStatusSection(
          factions: _factions,
          refreshing: _refreshing,
          onRefresh: _refresh,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Slot panel
// ---------------------------------------------------------------------------

class _SlotPanel extends StatelessWidget {
  final int index;
  final SlotState slotState;
  final bool canPick;
  final VoidCallback onSelectFaction;
  final VoidCallback onClear;
  final VoidCallback onRetry;

  const _SlotPanel({
    required this.index,
    required this.slotState,
    required this.canPick,
    required this.onSelectFaction,
    required this.onClear,
    required this.onRetry,
  });

  bool get _isBusy =>
      slotState.status == SlotStatus.fetching ||
      slotState.status == SlotStatus.building;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              children: [
                Text(
                  'Slot ${index + 1}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(width: 8),
                _StatusChip(
                  status: slotState.status,
                  isBootRestoring: slotState.isBootRestoring,
                ),
                const Spacer(),
                if (!_isBusy && slotState.status != SlotStatus.empty)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClear,
                    tooltip: 'Clear slot',
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),

            // Status body
            const SizedBox(height: 6),
            _buildBody(),

            // Select faction button
            if (!_isBusy) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.list, size: 16),
                  label: Text(
                    slotState.status == SlotStatus.loaded
                        ? 'Change Faction'
                        : 'Select Faction',
                  ),
                  onPressed: canPick ? onSelectFaction : null,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (slotState.status) {
      case SlotStatus.empty:
        return Text(
          'No faction loaded.',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
        );

      case SlotStatus.fetching:
        return Row(
          children: [
            if (slotState.isBootRestoring)
              Icon(Icons.restore, size: 15, color: Colors.orange.shade700)
            else
              const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            const SizedBox(width: 8),
            Text(
              slotState.isBootRestoring ? 'Restoring…' : 'Downloading…',
              style: TextStyle(
                color:
                    slotState.isBootRestoring ? Colors.orange.shade700 : null,
                fontSize: 13,
              ),
            ),
          ],
        );

      case SlotStatus.ready:
        return Text(
          slotState.catalogName ?? 'Ready',
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
        );

      case SlotStatus.building:
        return const Row(
          children: [
            SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 8),
            Text('Building index…', style: TextStyle(fontSize: 13)),
          ],
        );

      case SlotStatus.loaded:
        return Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 15),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                slotState.catalogName ?? 'Loaded',
                style: const TextStyle(
                    color: Colors.green,
                    fontWeight: FontWeight.w500,
                    fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );

      case SlotStatus.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              slotState.errorMessage ?? 'An error occurred.',
              style: TextStyle(color: Colors.red.shade700, fontSize: 12),
            ),
            if (slotState.catalogPath != null) ...[
              const SizedBox(height: 4),
              GestureDetector(
                onTap: onRetry,
                child: Text(
                  'Tap to retry',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.blue.shade700,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ],
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Cache status section
// ---------------------------------------------------------------------------

class _CacheStatusSection extends StatelessWidget {
  final List<FactionOption>? factions;
  final bool refreshing;
  final VoidCallback onRefresh;

  const _CacheStatusSection({
    required this.factions,
    required this.refreshing,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    if (factions == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (factions!.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
        ),
        child: Column(
          children: [
            const Row(
              children: [
                Icon(Icons.cloud_download_outlined, color: Colors.amber),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No faction data downloaded yet',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Tap the refresh button above to download Warhammer 40,000 '
              '11th edition faction data from Wahapedia.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.download, size: 18),
                label: const Text('Download Data'),
                onPressed: refreshing ? null : onRefresh,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        '${factions!.length} faction${factions!.length == 1 ? '' : 's'} available — '
        'tap "Select Faction" on a slot above to load one.',
        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Status chip
// ---------------------------------------------------------------------------

class _StatusChip extends StatelessWidget {
  final SlotStatus status;
  final bool isBootRestoring;

  const _StatusChip({required this.status, this.isBootRestoring = false});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      SlotStatus.empty => ('Empty', Colors.grey),
      SlotStatus.fetching =>
        isBootRestoring ? ('Restoring', Colors.orange) : ('Fetching', Colors.amber),
      SlotStatus.ready => ('Ready', Colors.blue),
      SlotStatus.building => ('Building', Colors.amber),
      SlotStatus.loaded => ('Loaded', Colors.green),
      SlotStatus.error => ('Error', Colors.red),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
            fontSize: 11, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
