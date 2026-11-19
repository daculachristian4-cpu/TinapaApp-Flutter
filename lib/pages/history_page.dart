import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/machine_state.dart';
import '../services/supabase_service.dart';
import '../models/process_record.dart';
import 'process_graph_page.dart';
import 'overall_data_graph_page.dart';

class HistoryPage extends StatelessWidget {
  final MachineState machine;

  HistoryPage({super.key, required this.machine});

  final SupabaseService _supabaseService = SupabaseService();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Process History',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Records of previous tinapa processing.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),

          const SizedBox(height: 20),

          Row(
            children: [
              Expanded(
                child: _summaryCard(
                  context,
                  'Total Processes',
                  '${machine.history.length}',
                  Icons.analytics,
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: _summaryCard(
                  context,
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

          //======================================================
          // OVERALL GRAPH + CSV
          //======================================================
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: machine.history.isEmpty
                      ? null
                      : () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => OverallDataGraphPage(
                                records: List<ProcessRecord>.from(
                                  machine.history,
                                ),
                              ),
                            ),
                          );
                        },
                  icon: const Icon(Icons.show_chart),
                  label: const Text('Overall Data Graph'),
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: OutlinedButton.icon(
                  onPressed: machine.history.isEmpty
                      ? null
                      : () => _exportCsv(context),
                  icon: const Icon(Icons.download),
                  label: const Text('Export CSV'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          //======================================================
          // EMPTY HISTORY
          //======================================================
          if (machine.history.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: theme.cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.2),
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.history,
                    size: 50,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),

                  const SizedBox(height: 12),

                  Text(
                    'No processing history yet.',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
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
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.15),
                  ),
                ),
                child: Theme(
                  data: theme.copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    backgroundColor: theme.cardColor,
                    collapsedBackgroundColor: theme.cardColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    collapsedShape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),

                    leading: const Icon(Icons.folder, color: Color(0xFF0F766E)),

                    title: Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),

                    subtitle: Text(
                      '${records.length} process${records.length == 1 ? '' : 'es'}',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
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
                ),
              );
            }),
        ],
      ),
    );
  }

  //============================================================
  // EXPORT COMPLETE CSV
  //============================================================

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

          // Actual Smoking Records
          'Smoking Start Time',
          'Smoking End Time',
          'Actual Smoking Duration (Seconds)',

          // Sensor Records
          'Sensor Timestamp',
          'Sensor Temperature',
          'Sensor Weight',
        ],
      ];

      for (final record in machine.history) {
        final weightLoss = maxWeightLoss(
          record.initialWeight,
          record.finalWeight,
        );

        List<Map<String, dynamic>> sensorReadings = [];

        try {
          sensorReadings = await _supabaseService
              .fetchSensorReadingsForProcessRange(
                processId: record.processId,
                startTime: record.startTime,
                endTime: record.endTime,
              );
        } catch (e) {
          debugPrint(
            'CSV SENSOR FETCH ERROR '
            'Process ${record.processId}: $e',
          );
        }

        final smokingStart = record.smokingStartTime;
        final smokingEnd = record.smokingEndTime;

        final smokingDuration = record.actualSmokingDurationSeconds;

        //======================================================
        // PROCESS WITH SENSOR DATA
        //======================================================

        if (sensorReadings.isNotEmpty) {
          for (final sensor in sensorReadings) {
            final sensorTimestamp = DateTime.tryParse(
              sensor['recorded_at']?.toString() ??
                  sensor['created_at']?.toString() ??
                  '',
            );

            final temperature = _sensorDouble(sensor['temperature']);

            final weight = _sensorDouble(sensor['weight']);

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

              // Smoking
              smokingStart == null ? '' : _formatDateTimeForCsv(smokingStart),

              smokingEnd == null ? '' : _formatDateTimeForCsv(smokingEnd),

              smokingDuration?.toString() ?? '',

              // Sensors
              sensorTimestamp == null
                  ? ''
                  : _formatDateTimeForCsv(sensorTimestamp),

              temperature == null ? '' : temperature.toStringAsFixed(1),

              weight == null ? '' : weight.toStringAsFixed(2),
            ]);
          }
        }
        //======================================================
        // PROCESS WITHOUT SENSOR DATA
        //======================================================
        else {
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

            // Smoking
            smokingStart == null ? '' : _formatDateTimeForCsv(smokingStart),

            smokingEnd == null ? '' : _formatDateTimeForCsv(smokingEnd),

            smokingDuration?.toString() ?? '',

            // Sensors
            '',
            '',
            '',
          ]);
        }
      }

      //======================================================
      // GENERATE CSV
      //======================================================

      final csvData = rows
          .map(
            (row) => row
                .map((value) => '"${value.toString().replaceAll('"', '""')}"')
                .join(','),
          )
          .join('\n');

      final directory = await getTemporaryDirectory();

      final fileName =
          'tinapa_overall_data_'
          '${DateTime.now().millisecondsSinceEpoch}.csv';

      final file = File('${directory.path}/$fileName');

      await file.writeAsString(csvData, flush: true);

      if (!context.mounted) return;

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'TINAPA Overall Process and Sensor Data',
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to export CSV: $e')));
    }
  }

  //============================================================
  // WEIGHT LOSS
  //============================================================

  double maxWeightLoss(double initialWeight, double finalWeight) {
    final loss = initialWeight - finalWeight;

    return loss < 0 ? 0 : loss;
  }

  //============================================================
  // SENSOR VALUE CONVERSION
  //============================================================

  double? _sensorDouble(dynamic value) {
    if (value == null) return null;

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value.toString());
  }

  //============================================================
  // SUMMARY CARD
  //============================================================

  Widget _summaryCard(
    BuildContext context,
    String title,
    String value,
    IconData icon,
  ) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.2 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.primary),

          const SizedBox(height: 8),

          Text(
            title,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            value,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // GROUP HISTORY BY DATE
  //============================================================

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
    return '${date.year}-'
        '${date.month.toString().padLeft(2, '0')}-'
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

  //============================================================
  // HISTORY CARD
  //============================================================

  Widget _historyCard(BuildContext context, ProcessRecord record) {
    final theme = Theme.of(context);

    final completed = record.status == 'COMPLETED';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.2 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          //====================================================
          // DATE AND STATUS
          //====================================================

          Row(
            children: [
              Expanded(
                child: Text(
                  _formatDate(record.date),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: theme.colorScheme.onSurface,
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
                      ? (theme.brightness == Brightness.dark
                            ? Colors.green.shade900
                            : Colors.green.shade100)
                      : (theme.brightness == Brightness.dark
                            ? Colors.red.shade900
                            : Colors.red.shade100),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  record.status,
                  style: TextStyle(
                    color: completed
                        ? (theme.brightness == Brightness.dark
                              ? Colors.green.shade200
                              : Colors.green.shade800)
                        : (theme.brightness == Brightness.dark
                              ? Colors.red.shade200
                              : Colors.red.shade800),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          Divider(height: 20, color: theme.dividerColor),

          //====================================================
          // GENERAL PROCESS DETAILS
          //====================================================
          _historyRow(context, 'Start', _formatClock(record.startTime)),

          _historyRow(context, 'End', _formatClock(record.endTime)),

          _historyRow(context, 'Duration', record.durationText),

          _historyRow(
            context,
            'Target Temperature',
            '${record.targetTemperature.toStringAsFixed(0)}°C',
          ),

          _historyRow(
            context,
            'Final Temperature',
            '${record.finalTemperature.toStringAsFixed(1)}°C',
          ),

          _historyRow(
            context,
            'Initial Weight',
            '${record.initialWeight.toStringAsFixed(2)} kg',
          ),

          _historyRow(
            context,
            'Final Weight',
            '${record.finalWeight.toStringAsFixed(2)} kg',
          ),

          _historyRow(context, 'Mode', record.mode),

          //====================================================
          // SMOKING RECORDS
          //====================================================
          const SizedBox(height: 10),

          Row(
            children: [
              Icon(
                Icons.smoking_rooms,
                size: 18,
                color: theme.colorScheme.primary,
              ),

              const SizedBox(width: 7),

              Text(
                'Smoking Details',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          _historyRow(
            context,
            'Smoking Start',
            record.smokingStartTime == null
                ? '--'
                : _formatClock(record.smokingStartTime!),
          ),

          _historyRow(
            context,
            'Smoking End',
            record.smokingEndTime == null
                ? '--'
                : _formatClock(record.smokingEndTime!),
          ),

          _historyRow(
            context,
            'Actual Smoking Duration',
            record.smokingDurationText,
          ),

          const SizedBox(height: 14),

          //====================================================
          // GRAPH AND DELETE BUTTONS
          //====================================================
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
                        final dialogTheme = Theme.of(dialogContext);

                        return AlertDialog(
                          backgroundColor:
                              dialogTheme.dialogTheme.backgroundColor,
                          title: Text(
                            'Delete Process?',
                            style: TextStyle(
                              color: dialogTheme.colorScheme.onSurface,
                            ),
                          ),
                          content: Text(
                            'Are you sure you want to delete this process? '
                            'This will also delete its sensor data.',
                            style: TextStyle(
                              color: dialogTheme.colorScheme.onSurfaceVariant,
                            ),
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

  //============================================================
  // HISTORY ROW
  //============================================================

  Widget _historyRow(BuildContext context, String title, String value) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),

          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // DATE FORMAT
  //============================================================

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  //============================================================
  // TIME FORMAT
  //============================================================

  String _formatClock(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;

    final minute = time.minute.toString().padLeft(2, '0');

    final period = time.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

  //============================================================
  // FULL DATE AND TIME FORMAT FOR CSV
  //============================================================

  String _formatDateTimeForCsv(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;

    final minute = time.minute.toString().padLeft(2, '0');

    final second = time.second.toString().padLeft(2, '0');

    final microsecond = time.microsecond.toString().padLeft(6, '0');

    final period = time.hour >= 12 ? 'PM' : 'AM';

    return '${time.day.toString().padLeft(2, '0')}/'
        '${time.month.toString().padLeft(2, '0')}/'
        '${time.year} '
        '$hour:$minute:$second.$microsecond $period';
  }
}
