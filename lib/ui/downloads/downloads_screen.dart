import 'package:flutter/material.dart';

import 'package:combat_goblin_prime/ui/import/import_session_controller.dart';
import 'package:combat_goblin_prime/ui/import/import_session_provider.dart';

/// Data import screen — placeholder pending Wahapedia CSV import (Phase 2).
///
/// Shows current slot state and a "coming soon" banner where the data source
/// picker will live. Slot clear/retry remain functional.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = ImportSessionProvider.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Data source section — to be replaced with Wahapedia CSV picker.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.deepPurple.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Colors.deepPurple.withValues(alpha: 0.3),
                ),
              ),
              child: const Row(
                children: [
                  Icon(Icons.download_outlined, color: Colors.deepPurple),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Data Import',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Colors.deepPurple,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Wahapedia faction data import coming in Phase 2.',
                          style: TextStyle(fontSize: 12, color: Colors.deepPurple),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Slot panels.
            for (var i = 0; i < kMaxSelectedCatalogs; i++) ...[
              _SlotPanel(
                index: i,
                slotState: controller.slotState(i),
                onClear: () => controller.clearSlot(i),
                onRetry: () => controller.retrySlot(i),
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Sub-widgets
// ---------------------------------------------------------------------------

class _SlotPanel extends StatelessWidget {
  final int index;
  final SlotState slotState;
  final VoidCallback onClear;
  final VoidCallback? onRetry;

  const _SlotPanel({
    required this.index,
    required this.slotState,
    required this.onClear,
    this.onRetry,
  });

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
                if (slotState.status != SlotStatus.empty &&
                    slotState.status != SlotStatus.fetching &&
                    slotState.status != SlotStatus.building)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClear,
                    tooltip: 'Clear slot',
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),

            // Body — status-dependent
            if (slotState.status == SlotStatus.empty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'No data loaded.',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ),

            if (slotState.status == SlotStatus.fetching)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: slotState.isBootRestoring
                    ? Row(
                        children: [
                          Icon(Icons.restore,
                              size: 16, color: Colors.orange.shade700),
                          const SizedBox(width: 8),
                          Text(
                            'Restoring from snapshot…',
                            style: TextStyle(color: Colors.orange.shade700),
                          ),
                        ],
                      )
                    : const Row(
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 8),
                          Text('Downloading…'),
                        ],
                      ),
              ),

            if (slotState.status == SlotStatus.ready)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  slotState.catalogName ?? 'Ready',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),

            if (slotState.status == SlotStatus.building)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('Building index…'),
                  ],
                ),
              ),

            if (slotState.status == SlotStatus.loaded)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: Colors.green, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        slotState.catalogName ?? 'Loaded',
                        style: const TextStyle(color: Colors.green),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),

            if (slotState.status == SlotStatus.error) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  slotState.errorMessage ?? 'An error occurred.',
                  style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                ),
              ),
              if (slotState.hasMissingDeps) ...[
                const SizedBox(height: 4),
                Text(
                  'Missing dependencies (${slotState.missingTargetIds.length}):',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.red.shade800,
                  ),
                ),
                ...slotState.missingTargetIds.map(
                  (id) => Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      id,
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: Colors.red.shade600,
                      ),
                    ),
                  ),
                ),
              ],
              if (onRetry != null && slotState.fetchedBytes != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                    child: const Text('Retry'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final SlotStatus status;
  final bool isBootRestoring;

  const _StatusChip({required this.status, this.isBootRestoring = false});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      SlotStatus.empty => ('Empty', Colors.grey),
      SlotStatus.fetching => isBootRestoring
          ? ('Restoring', Colors.orange)
          : ('Fetching', Colors.amber),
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
