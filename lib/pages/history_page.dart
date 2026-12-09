import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/machine_state.dart';
import '../services/supabase_service.dart';
import '../models/process_record.dart';
import 'process_graph_page.dart';
import 'overall_data_graph_page.dart';
import 'machine_operation_history.dart';

class HistoryPage extends StatelessWidget {
  final MachineState machine;

  HistoryPage({super.key, required this.machine});

  final SupabaseService _supabaseService = SupabaseService();

  //============================================================
  // BUILD HISTORY PAGE
  //============================================================

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: machine,
      builder: (context, child) {
        return _buildContent(context);
      },
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          //====================================================
          // PAGE TITLE
          //====================================================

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

          if (machine.historyBackupWarning != null ||
              machine.history.any((record) => record.processId < 0))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                machine.historyBackupWarning ?? 'Local unsynced summaries are recovery copies. Export them before uninstalling. Sensor graphs may be incomplete.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          const SizedBox(height: 20),

          //====================================================
          // HISTORY SUMMARY
          //====================================================
          const MachineOperationHistory(),
          const SizedBox(height: 24),

          Text('Official Trial Records', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text(
            'Separate official process records. '
            'These are not additional research machine trials.',
          ),
          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _summaryCard(
                  context,
                  'Official Records',
                  '${machine.history.length}',
                  Icons.analytics,
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: _summaryCard(
                  context,
                  'Last Official Weight',
                  machine.history.isEmpty
                      ? '--'
                      : machine.history.first.formattedFinalWeight,
                  Icons.scale,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          //====================================================
          // OVERALL GRAPH AND CSV EXPORT
          //====================================================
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

                  label: const Text('Official Graph'),
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: OutlinedButton.icon(
                  onPressed: machine.history.isEmpty
                      ? null
                      : () => _exportCsv(context),

                  icon: const Icon(Icons.download),

                  label: const Text('Official CSV'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          //====================================================
          // EMPTY HISTORY
          //====================================================
          const SizedBox(height: 16),

          const SizedBox(height: 16),
          if (machine.history.isEmpty)
            _emptyHistory(context)
          //====================================================
          // GROUPED PROCESS HISTORY
          //====================================================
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
                    key: PageStorageKey<String>('history_${entry.key}'),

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
                      '${records.length} '
                      'process'
                      '${records.length == 1 ? '' : 'es'}',

                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),

                    children: records.map((record) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),

                        child: _historyCard(context, record),
                      );
                    }).toList(),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  //============================================================
  // EMPTY HISTORY CONTAINER
  //============================================================

  Widget _emptyHistory(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(30),

      decoration: BoxDecoration(
        color: theme.cardColor,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.2)),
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
    );
  }

  //============================================================
  // EXPORT COMPLETE CSV
  //============================================================

  Future<void> _exportCsv(BuildContext context) async {
    if (machine.history.isEmpty) {
      return;
    }

    // Capture a snapshot to avoid changes
    // to history during asynchronous export.

    final records = List<ProcessRecord>.from(machine.history);

    try {
      //========================================================
      // CSV COLUMN HEADERS
      //========================================================

      final rows = <List<dynamic>>[
        [
          'Process ID',
          'Date',
          'Start Time',
          'End Time',

          'Total Process Duration (MM:SS)',
          'Total Process Duration (Seconds)',

          'Configured Drying Duration (MM:SS)',
          'Configured Drying Duration (Seconds)',

          'Target Temperature (C)',
          'Final Temperature (C)',

          'Initial Weight (g)',
          'Final Weight (g)',
          'Weight Loss (g)',
          'Weight Loss Percentage',

          'Mode',
          'Status',

          // Sensor readings.
          'Sensor Timestamp',
          'Sensor Temperature (C)',
          'Sensor Weight (g)',
        ],
      ];

      //========================================================
      // GENERATE PROCESS AND SENSOR ROWS
      //========================================================

      for (final record in records) {
        List<Map<String, dynamic>> sensorReadings = [];

        //======================================================
        // FETCH SENSOR DATA FOR THIS PROCESS
        //======================================================

        if (record.processId > 0) {
          sensorReadings = await _supabaseService
              .fetchSensorReadingsForProcessRange(
                processId: record.processId,

                startTime: record.startTime,

                endTime: record.endTime,
              );
        }

        //======================================================
        // COMMON PROCESS DATA
        //======================================================

        final processValues = <dynamic>[
          record.processId > 0 ? record.processId : '',

          _formatDate(record.date),

          _formatClock(record.startTime),

          _formatClock(record.endTime),

          record.durationText,

          record.actualDurationSeconds,

          record.dryingDurationText,

          record.isManual ? '' : record.dryingDurationSeconds,

          record.targetTemperature.toStringAsFixed(2),

          record.finalTemperature.toStringAsFixed(2),

          record.initialWeightGrams.toStringAsFixed(2),

          record.finalWeightGrams.toStringAsFixed(2),

          record.weightLossGrams.toStringAsFixed(2),

          record.weightLossPercentage.toStringAsFixed(2),

          record.mode,

          record.processId < 0 ? '${record.status} (UNSYNCED)' : record.status,
        ];

        //======================================================
        // PROCESS WITH SENSOR DATA
        //======================================================

        if (sensorReadings.isNotEmpty) {
          for (final sensor in sensorReadings) {
            final timestampValue =
                sensor['recorded_at'] ?? sensor['created_at'];

            final sensorTimestamp = DateTime.tryParse(
              timestampValue?.toString() ?? '',
            )?.toLocal();

            final temperature = _sensorDouble(sensor['temperature']);

            final weightKg = _sensorDouble(sensor['weight']);

            // Supabase stores weight in kilograms.
            // Convert it to grams for CSV export.

            final weightGrams = weightKg != null && weightKg >= 0
                ? weightKg * 1000.0
                : null;

            final validTemperature =
                temperature != null &&
                temperature >= 0 &&
                temperature <= 1023.75;

            rows.add([
              ...processValues,

              sensorTimestamp == null
                  ? ''
                  : _formatDateTimeForCsv(sensorTimestamp),

              validTemperature ? temperature.toStringAsFixed(2) : '',

              weightGrams == null ? '' : weightGrams.toStringAsFixed(2),
            ]);
          }
        }
        //======================================================
        // PROCESS WITHOUT SENSOR DATA
        //======================================================
        else {
          rows.add([...processValues, '', '', '']);
        }
      }

      //========================================================
      // GENERATE CSV CONTENT
      //========================================================

      final csvData = rows
          .map((row) {
            return row
                .map((value) {
                  final text = value?.toString() ?? '';

                  final escaped = text.replaceAll('"', '""');

                  return '"$escaped"';
                })
                .join(',');
          })
          .join('\r\n');

      //========================================================
      // CREATE TEMPORARY CSV FILE
      //========================================================

      final directory = await getTemporaryDirectory();

      final fileName =
          'tinapa_overall_data_'
          '${DateTime.now().millisecondsSinceEpoch}'
          '.csv';

      final file = File('${directory.path}/$fileName');

      await file.writeAsString(csvData, flush: true);

      if (!context.mounted) {
        return;
      }

      //========================================================
      // SHARE CSV FILE
      //========================================================

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],

          text: 'TINAPA Overall Process and Sensor Data',
        ),
      );

      debugPrint('CSV EXPORT SUCCESS: ${file.path}');
    } catch (e) {
      debugPrint('CSV EXPORT ERROR: $e');

      if (!context.mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to export CSV: $e')));
    }
  }

  //============================================================
  // SENSOR VALUE CONVERSION
  //============================================================

  double? _sensorDouble(dynamic value) {
    if (value == null) {
      return null;
    }

    final result = value is num
        ? value.toDouble()
        : double.tryParse(value.toString());

    if (result == null || !result.isFinite) {
      return null;
    }

    return result;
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

            maxLines: 1,

            overflow: TextOverflow.ellipsis,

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

    final records = List<ProcessRecord>.from(machine.history);

    // Latest processes are displayed first.

    records.sort((a, b) => b.startTime.compareTo(a.startTime));

    for (final record in records) {
      final key = _dateKey(record.date.toLocal());

      grouped.putIfAbsent(key, () => []);

      grouped[key]!.add(record);
    }

    return grouped;
  }

  //============================================================
  // DATE GROUPING KEY
  //============================================================

  String _dateKey(DateTime date) {
    final localDate = date.toLocal();

    return '${localDate.year}-'
        '${localDate.month.toString().padLeft(2, '0')}-'
        '${localDate.day.toString().padLeft(2, '0')}';
  }

  //============================================================
  // DATE FOLDER TITLE
  //============================================================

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
  // PROCESS STATUS COLOR
  //============================================================

  Color _statusColor(ProcessRecord record) {
    if (record.isCompleted) {
      return Colors.green;
    }

    if (record.isStopped) {
      return Colors.orange;
    }

    if (record.isFault) {
      return Colors.red;
    }

    if (record.isRunning) {
      return Colors.blue;
    }

    return Colors.grey;
  }

  //============================================================
  // HISTORY CARD
  //============================================================

  Widget _historyCard(BuildContext context, ProcessRecord record) {
    final theme = Theme.of(context);

    final dark = theme.brightness == Brightness.dark;

    final statusColor = _statusColor(record);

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
            color: Colors.black.withValues(alpha: dark ? 0.2 : 0.05),

            blurRadius: 10,

            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          //====================================================
          // DATE AND PROCESS STATUS
          //====================================================

          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Text(
                      _formatDate(record.date),

                      style: TextStyle(
                        fontWeight: FontWeight.bold,

                        fontSize: 16,

                        color: theme.colorScheme.onSurface,
                      ),
                    ),

                    const SizedBox(height: 3),

                    Text(
                      record.processId > 0
                          ? 'Process #${record.processId}'
                          : 'Local recovery Ã¢â‚¬â€ not synced',

                      style: TextStyle(
                        fontSize: 11,

                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),

                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: dark ? 0.25 : 0.12),

                  borderRadius: BorderRadius.circular(20),
                ),

                child: Text(
                  record.statusText,

                  style: TextStyle(
                    color: dark
                        ? Color.lerp(statusColor, Colors.white, 0.35)
                        : Color.lerp(statusColor, Colors.black, 0.25),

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
          _sectionTitle(context, 'Process Details', Icons.info_outline),

          const SizedBox(height: 10),

          _historyRow(context, 'Start Time', _formatClock(record.startTime)),

          _historyRow(context, 'End Time', _formatClock(record.endTime)),

          _historyRow(context, 'Total Process Duration', record.durationText),

          _historyRow(context, 'Mode', record.mode),

          const SizedBox(height: 10),

          //====================================================
          // HEATER AND TEMPERATURE DETAILS
          //====================================================
          _sectionTitle(context, 'Drying Details', Icons.timer_outlined),

          const SizedBox(height: 10),

          _historyRow(
            context,
            'Configured Drying Duration',
            record.dryingDurationText,
          ),

          _historyRow(
            context,
            'Target Temperature',
            record.formattedTargetTemperature,
          ),

          _historyRow(
            context,
            'Final Chamber Temperature',
            record.formattedFinalTemperature,
          ),

          const SizedBox(height: 10),

          //====================================================
          // FISH WEIGHT DETAILS
          //====================================================
          _sectionTitle(context, 'Fish Weight Details', Icons.scale),

          const SizedBox(height: 10),

          _historyRow(context, 'Initial Weight', record.formattedInitialWeight),

          _historyRow(context, 'Final Weight', record.formattedFinalWeight),

          _historyRow(context, 'Weight Loss', record.formattedWeightLoss),

          _historyRow(
            context,
            'Weight Loss Percentage',
            record.formattedWeightLossPercentage,
          ),

          const SizedBox(height: 14),

          //====================================================
          // WEIGHT LOSS SUMMARY
          //====================================================
          if (record.initialWeight > 0) _weightLossSummary(context, record),

          const SizedBox(height: 14),

          //====================================================
          // GRAPH AND DELETE BUTTONS
          //====================================================
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: record.processId <= 0
                      ? null
                      : () {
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

                  onPressed: record.isRunning || record.processId <= 0
                      ? null
                      : () => _deleteProcess(context, record),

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
  // SECTION TITLE
  //============================================================

  Widget _sectionTitle(BuildContext context, String title, IconData icon) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),

        const SizedBox(width: 7),

        Expanded(
          child: Text(
            title,

            style: TextStyle(
              fontWeight: FontWeight.bold,

              fontSize: 14,

              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  //============================================================
  // WEIGHT LOSS SUMMARY
  //============================================================

  Widget _weightLossSummary(BuildContext context, ProcessRecord record) {
    final theme = Theme.of(context);

    final primary = theme.colorScheme.primary;

    final progress = (record.weightLossPercentage / 100.0)
        .clamp(0.0, 1.0)
        .toDouble();

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(12),

      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.07),

        borderRadius: BorderRadius.circular(12),

        border: Border.all(color: primary.withValues(alpha: 0.18)),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            children: [
              Icon(Icons.trending_down, size: 20, color: primary),

              const SizedBox(width: 7),

              Expanded(
                child: Text(
                  'Weight Reduction',

                  style: TextStyle(
                    fontWeight: FontWeight.w600,

                    fontSize: 12,

                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),

              Text(
                record.formattedWeightLossPercentage,

                style: TextStyle(
                  fontWeight: FontWeight.bold,

                  fontSize: 14,

                  color: primary,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          ClipRRect(
            borderRadius: BorderRadius.circular(10),

            child: LinearProgressIndicator(
              value: progress,

              minHeight: 7,

              backgroundColor: primary.withValues(alpha: 0.12),

              valueColor: AlwaysStoppedAnimation<Color>(primary),
            ),
          ),

          const SizedBox(height: 8),

          Text(
            '${record.formattedInitialWeight} '
            'to '
            '${record.formattedFinalWeight}',

            style: TextStyle(
              fontSize: 11,

              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // DELETE PROCESS CONFIRMATION
  //============================================================

  Future<void> _deleteProcess(
    BuildContext context,
    ProcessRecord record,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,

      builder: (dialogContext) {
        final dialogTheme = Theme.of(dialogContext);

        return AlertDialog(
          backgroundColor: dialogTheme.dialogTheme.backgroundColor,

          title: Text(
            'Delete Process?',

            style: TextStyle(color: dialogTheme.colorScheme.onSurface),
          ),

          content: Text(
            'Are you sure you want to delete '
            'this process? This will also '
            'delete its sensor data.',

            style: TextStyle(color: dialogTheme.colorScheme.onSurfaceVariant),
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

    if (confirmed != true || !context.mounted) {
      return;
    }

    try {
      await machine.deleteHistoryRecord(record.processId);

      if (!context.mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Process deleted successfully.')),
      );
    } catch (e) {
      if (!context.mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to delete process: $e')));
    }
  }

  //============================================================
  // HISTORY DETAIL ROW
  //============================================================

  Widget _historyRow(BuildContext context, String title, String value) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 7),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Expanded(
            flex: 3,

            child: Text(
              title,

              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,

                fontSize: 12,
              ),
            ),
          ),

          const SizedBox(width: 8),

          Expanded(
            flex: 2,

            child: Text(
              value,

              textAlign: TextAlign.right,

              style: TextStyle(
                fontWeight: FontWeight.w600,

                fontSize: 12,

                color: theme.colorScheme.onSurface,
              ),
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
    final localDate = date.toLocal();

    return '${localDate.day.toString().padLeft(2, '0')}/'
        '${localDate.month.toString().padLeft(2, '0')}/'
        '${localDate.year}';
  }

  //============================================================
  // TIME FORMAT
  //============================================================

  String _formatClock(DateTime time) {
    final localTime = time.toLocal();

    final hour = localTime.hour % 12 == 0 ? 12 : localTime.hour % 12;

    final minute = localTime.minute.toString().padLeft(2, '0');

    final period = localTime.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

  //============================================================
  // FULL DATE AND TIME FORMAT FOR CSV
  //============================================================

  String _formatDateTimeForCsv(DateTime time) {
    final localTime = time.toLocal();

    final hour = localTime.hour % 12 == 0 ? 12 : localTime.hour % 12;

    final minute = localTime.minute.toString().padLeft(2, '0');

    final second = localTime.second.toString().padLeft(2, '0');

    final totalMicroseconds =
        (localTime.millisecond * 1000) + localTime.microsecond;

    final microseconds = totalMicroseconds.toString().padLeft(6, '0');

    final period = localTime.hour >= 12 ? 'PM' : 'AM';

    return '${_formatDate(localTime)} '
        '$hour:$minute:$second.$microseconds '
        '$period';
  }
}
