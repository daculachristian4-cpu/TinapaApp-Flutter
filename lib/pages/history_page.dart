import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/machine_state.dart';
import '../models/process_record.dart';
import 'process_graph_page.dart';

class HistoryPage extends StatelessWidget {
  final MachineState machine;

  const HistoryPage({super.key, required this.machine});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Process History',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 5),

          Text(
            'Records of previous tinapa processing.',
            style: TextStyle(color: Colors.grey.shade600),
          ),

          const SizedBox(height: 20),

          Row(
            children: [
              Expanded(
                child: _summaryCard(
                  'Total Processes',
                  '${machine.history.length}',
                  Icons.analytics,
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: _summaryCard(
                  'Last Weight',
                  machine.history.isEmpty
                      ? '--'
                      : '${machine.history.first.finalWeight.toStringAsFixed(2)} kg',
                  Icons.scale,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: machine.history.isEmpty
                  ? null
                  : () => _exportCsv(context),
              icon: const Icon(Icons.download),
              label: const Text('Export CSV'),
            ),
          ),

          const SizedBox(height: 8),

          if (machine.history.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Icon(Icons.history, size: 50, color: Colors.grey.shade400),

                  const SizedBox(height: 12),

                  Text(
                    'No processing history yet.',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ],
              ),
            )
          else
            ..._groupHistoryByDate().entries.map((entry) {
              final title = _folderTitle(entry.key);
              final records = entry.value;

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ExpansionTile(
                  backgroundColor: Colors.white,
                  collapsedBackgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  collapsedShape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),

                  leading: const Icon(Icons.folder, color: Color(0xFF0F766E)),

                  title: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),

                  subtitle: Text(
                    '${records.length} process${records.length == 1 ? '' : 'es'}',
                  ),

                  children: [
                    ...records.map(
                      (record) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: _historyCard(context, record),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _exportCsv(BuildContext context) async {
    try {
      final rows = <List<dynamic>>[
        [
          'Process ID',
          'Date',
          'Start Time',
          'End Time',
          'Duration',
          'Target Temperature',
          'Final Temperature',
          'Initial Weight',
          'Final Weight',
          'Weight Loss',
          'Mode',
          'Status',
        ],
      ];

      for (final record in machine.history) {
        final weightLoss = record.initialWeight - record.finalWeight;

        rows.add([
          record.processId,
          _formatDate(record.date),
          _formatClock(record.startTime),
          _formatClock(record.endTime),
          record.durationText,
          record.targetTemperature.toStringAsFixed(1),
          record.finalTemperature.toStringAsFixed(1),
          record.initialWeight.toStringAsFixed(2),
          record.finalWeight.toStringAsFixed(2),
          weightLoss.toStringAsFixed(2),
          record.mode,
          record.status,
        ]);
      }

      final csvData = rows
          .map(
            (row) => row
                .map((value) => '"${value.toString().replaceAll('"', '""')}"')
                .join(','),
          )
          .join('\n');

      final directory = await getTemporaryDirectory();

      final fileName =
          'tinapa_process_history_${DateTime.now().millisecondsSinceEpoch}.csv';

      final file = File('${directory.path}/$fileName');

      await file.writeAsString(csvData);

      if (!context.mounted) return;

      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: 'TINAPA Process History'),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to export CSV: $e')));
    }
  }

  Widget _summaryCard(String title, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xFF0F766E)),

          const SizedBox(height: 8),

          Text(
            title,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
          ),

          const SizedBox(height: 4),

          Text(
            value,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Map<String, List<ProcessRecord>> _groupHistoryByDate() {
    final grouped = <String, List<ProcessRecord>>{};

    for (final record in machine.history) {
      final key = _dateKey(record.date);

      grouped.putIfAbsent(key, () => []);
      grouped[key]!.add(record);
    }

    return grouped;
  }

  String _dateKey(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  String _folderTitle(String dateKey) {
    final date = DateTime.parse(dateKey);

    final now = DateTime.now();

    final today = DateTime(now.year, now.month, now.day);

    final yesterday = today.subtract(const Duration(days: 1));

    final recordDate = DateTime(date.year, date.month, date.day);

    if (recordDate == today) {
      return 'Today';
    }

    if (recordDate == yesterday) {
      return 'Yesterday';
    }

    return _formatDate(date);
  }

  Widget _historyCard(BuildContext context, ProcessRecord record) {
    final completed = record.status == 'COMPLETED';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _formatDate(record.date),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: completed
                      ? Colors.green.shade100
                      : Colors.red.shade100,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  record.status,
                  style: TextStyle(
                    color: completed
                        ? Colors.green.shade800
                        : Colors.red.shade800,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const Divider(height: 20),

          _historyRow('Start', _formatClock(record.startTime)),

          _historyRow('End', _formatClock(record.endTime)),

          _historyRow('Duration', record.durationText),

          _historyRow(
            'Target Temperature',
            '${record.targetTemperature.toStringAsFixed(0)}°C',
          ),

          _historyRow(
            'Final Temperature',
            '${record.finalTemperature.toStringAsFixed(1)}°C',
          ),

          _historyRow(
            'Initial Weight',
            '${record.initialWeight.toStringAsFixed(2)} kg',
          ),

          _historyRow(
            'Final Weight',
            '${record.finalWeight.toStringAsFixed(2)} kg',
          ),

          _historyRow('Mode', record.mode),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProcessGraphPage(record: record),
                      ),
                    );
                  },
                  icon: const Icon(Icons.show_chart),
                  label: const Text('View Graph'),
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) {
                        return AlertDialog(
                          title: const Text('Delete Process?'),
                          content: const Text(
                            'Are you sure you want to delete this process? '
                            'This will also delete its sensor data.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () {
                                Navigator.pop(dialogContext, false);
                              },
                              child: const Text('Cancel'),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.red,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () {
                                Navigator.pop(dialogContext, true);
                              },
                              child: const Text('Delete'),
                            ),
                          ],
                        );
                      },
                    );

                    if (confirmed != true) return;

                    try {
                      await machine.deleteHistoryRecord(record.processId);

                      if (!context.mounted) return;

                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Process deleted successfully.'),
                        ),
                      );
                    } catch (e) {
                      if (!context.mounted) return;

                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Failed to delete process: $e')),
                      );
                    }
                  },
                  icon: const Icon(Icons.delete),
                  label: const Text('Delete'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _historyRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ),

          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String _formatClock(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;

    final minute = time.minute.toString().padLeft(2, '0');

    final period = time.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }
}
