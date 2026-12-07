import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/process_record.dart';
import '../services/supabase_service.dart';

class OverallDataGraphPage extends StatefulWidget {
  final List<ProcessRecord> records;

  const OverallDataGraphPage({super.key, required this.records});

  @override
  State<OverallDataGraphPage> createState() => _OverallDataGraphPageState();
}

class _OverallDataGraphPageState extends State<OverallDataGraphPage> {
  final SupabaseService _supabaseService = SupabaseService();

  bool _loading = true;

  String? _errorMessage;

  final List<_OverallProcessData> _processData = [];

  final Set<int> _hiddenSeries = {};

  @override
  void initState() {
    super.initState();
    _loadOverallData();
  }

  //============================================================
  // LOAD ALL PROCESS SENSOR DATA
  //============================================================

  Future<void> _loadOverallData() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    if (widget.records.isEmpty) {
      setState(() {
        _processData.clear();
        _hiddenSeries.clear();
        _loading = false;
      });

      return;
    }

    try {
      final records = List<ProcessRecord>.from(widget.records);

      records.sort((a, b) => a.startTime.compareTo(b.startTime));

      final results = <_OverallProcessData>[];

      // Load processes in small batches.
      // Avoid sending too many simultaneous requests.

      const batchSize = 4;

      for (int offset = 0; offset < records.length; offset += batchSize) {
        if (!mounted) return;

        final end = min(offset + batchSize, records.length);

        final batch = records.sublist(offset, end);

        final batchResults = await Future.wait(batch.map(_loadProcessData));

        results.addAll(batchResults);
      }

      if (!mounted) return;

      setState(() {
        _processData
          ..clear()
          ..addAll(results);

        _hiddenSeries.clear();

        _loading = false;

        _errorMessage = null;
      });

      debugPrint(
        'OVERALL GRAPH LOADED: '
        '${_processData.length} processes',
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _errorMessage = e.toString();
      });

      debugPrint('OVERALL GRAPH ERROR: $e');
    }
  }

  //============================================================
  // LOAD INDIVIDUAL PROCESS DATA
  //============================================================

  Future<_OverallProcessData> _loadProcessData(ProcessRecord record) async {
    if (record.processId <= 0) {
      return _OverallProcessData(record: record, readings: const []);
    }

    final readings = await _supabaseService.fetchSensorReadingsForProcessRange(
      processId: record.processId,
      startTime: record.startTime,
      endTime: record.endTime,
    );

    final validReadings = <Map<String, dynamic>>[];

    final processEnd = record.endTime.add(const Duration(seconds: 2));

    for (final reading in readings) {
      final timestamp = _readingTimestamp(reading);

      if (timestamp == null) {
        continue;
      }

      if (timestamp.isBefore(record.startTime) ||
          timestamp.isAfter(processEnd)) {
        continue;
      }

      final temperature = _temperatureValue(reading['temperature']);

      final weight = _weightGramsValue(reading['weight']);

      // Retain records with at least one valid sensor.

      if (temperature == null && weight == null) {
        continue;
      }

      validReadings.add(reading);
    }

    validReadings.sort((a, b) {
      final timeA = _readingTimestamp(a);
      final timeB = _readingTimestamp(b);

      if (timeA == null && timeB == null) {
        return 0;
      }

      if (timeA == null) return 1;
      if (timeB == null) return -1;

      return timeA.compareTo(timeB);
    });

    return _OverallProcessData(record: record, readings: validReadings);
  }

  //============================================================
  // GET SENSOR TIMESTAMP
  //============================================================

  DateTime? _readingTimestamp(Map<String, dynamic> reading) {
    final recordedAt = reading['recorded_at'];

    if (recordedAt != null) {
      final parsed = DateTime.tryParse(recordedAt.toString());

      if (parsed != null) {
        return parsed.toLocal();
      }
    }

    final createdAt = reading['created_at'];

    if (createdAt != null) {
      return DateTime.tryParse(createdAt.toString())?.toLocal();
    }

    return null;
  }

  //============================================================
  // SAFE NUMBER CONVERSION
  //============================================================

  double? _toDouble(dynamic value) {
    if (value == null) return null;

    final result = value is num
        ? value.toDouble()
        : double.tryParse(value.toString());

    if (result == null || !result.isFinite) {
      return null;
    }

    return result;
  }

  //============================================================
  // VALID TEMPERATURE
  //============================================================

  double? _temperatureValue(dynamic value) {
    final temperature = _toDouble(value);

    if (temperature == null || temperature < 0 || temperature > 1023.75) {
      return null;
    }

    // Already calibrated by the ESP32 Slave.

    return temperature;
  }

  //============================================================
  // VALID WEIGHT IN GRAMS
  //============================================================

  double? _weightGramsValue(dynamic value) {
    final weightKg = _toDouble(value);

    if (weightKg == null || weightKg < 0) {
      return null;
    }

    // Database stores kilograms.
    // Convert to grams for display only.

    final grams = weightKg * 1000.0;

    if (!grams.isFinite) {
      return null;
    }

    return grams;
  }

  //============================================================
  // PROCESS SERIES COLORS
  //============================================================

  Color _seriesColor(int index) {
    const colors = [
      Colors.teal,
      Colors.blue,
      Colors.orange,
      Colors.purple,
      Colors.green,
      Colors.red,
      Colors.indigo,
      Colors.amber,
      Colors.cyan,
      Colors.pink,
    ];

    return colors[index % colors.length];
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
  // SELECT OR HIDE PROCESS SERIES
  //============================================================

  void _toggleSeries(int index) {
    setState(() {
      if (_hiddenSeries.contains(index)) {
        _hiddenSeries.remove(index);
      } else {
        _hiddenSeries.add(index);
      }
    });
  }

  void _showAllSeries() {
    setState(() {
      _hiddenSeries.clear();
    });
  }

  void _hideAllSeries() {
    setState(() {
      _hiddenSeries
        ..clear()
        ..addAll(List<int>.generate(_processData.length, (index) => index));
    });
  }

  //============================================================
  // CREATE SENSOR GRAPH SPOTS
  // X = ELAPSED MINUTES FROM PROCESS START
  //============================================================

  List<FlSpot> _createSpots(
    _OverallProcessData item,
    double? Function(Map<String, dynamic>) valueGetter,
  ) {
    final spots = <FlSpot>[];

    final processEnd = item.record.endTime.add(const Duration(seconds: 2));

    for (final reading in item.readings) {
      final timestamp = _readingTimestamp(reading);

      final value = valueGetter(reading);

      if (timestamp == null || value == null) {
        continue;
      }

      if (timestamp.isBefore(item.record.startTime) ||
          timestamp.isAfter(processEnd)) {
        continue;
      }

      final elapsedMilliseconds = timestamp
          .difference(item.record.startTime)
          .inMilliseconds;

      if (elapsedMilliseconds < 0) {
        continue;
      }

      final elapsedMinutes = elapsedMilliseconds / 60000.0;

      spots.add(FlSpot(elapsedMinutes, value));
    }

    spots.sort((a, b) => a.x.compareTo(b.x));

    return spots;
  }

  //============================================================
  // CREATE CHART SERIES
  //============================================================

  List<_ChartSeries> _createChartSeries({required bool temperatureGraph}) {
    final series = <_ChartSeries>[];

    for (int i = 0; i < _processData.length; i++) {
      if (_hiddenSeries.contains(i)) {
        continue;
      }

      final item = _processData[i];

      final spots = _createSpots(item, (reading) {
        if (temperatureGraph) {
          return _temperatureValue(reading['temperature']);
        }

        return _weightGramsValue(reading['weight']);
      });

      if (spots.isEmpty) {
        continue;
      }

      series.add(
        _ChartSeries(record: item.record, color: _seriesColor(i), spots: spots),
      );
    }

    return series;
  }

  //============================================================
  // BUILD MAIN PAGE
  //============================================================

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Overall Data Graph'),

        actions: [
          IconButton(
            onPressed: _loading ? null : _loadOverallData,

            icon: const Icon(Icons.refresh),

            tooltip: 'Refresh overall data',
          ),
        ],
      ),

      body: _buildBody(theme),
    );
  }

  //============================================================
  // BUILD PAGE BODY
  //============================================================

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return _buildError(theme);
    }

    final temperatureSeries = _createChartSeries(temperatureGraph: true);

    final weightSeries = _createChartSeries(temperatureGraph: false);

    return RefreshIndicator(
      onRefresh: _loadOverallData,

      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),

        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            //==================================================
            // HEADER
            //==================================================

            Text(
              'Overall Data',

              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurface,
              ),
            ),

            const SizedBox(height: 5),

            Text(
              'Compare historical tinapa processing '
              'and sensor readings.',

              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),

            const SizedBox(height: 20),

            //==================================================
            // OVERALL SUMMARY
            //==================================================
            _summaryCard(theme),

            const SizedBox(height: 20),

            if (_processData.isEmpty)
              _emptyDataCard(theme, message: 'No historical processes found.')
            else ...[
              //================================================
              // PROCESS SELECTION
              //================================================

              _sectionTitle(
                theme,
                'Processes Included',
                Icons.analytics_outlined,
              ),

              const SizedBox(height: 6),

              Text(
                'Select the processes you want to compare.',

                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),

              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showAllSeries,

                      icon: const Icon(Icons.visibility, size: 18),

                      label: const Text('Show All'),
                    ),
                  ),

                  const SizedBox(width: 10),

                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _hideAllSeries,

                      icon: const Icon(Icons.visibility_off, size: 18),

                      label: const Text('Hide All'),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              ...List.generate(
                _processData.length,
                (index) => _processInfoCard(theme, _processData[index], index),
              ),

              const SizedBox(height: 20),

              //================================================
              // GRAPH LEGEND
              //================================================
              _sectionTitle(theme, 'Graph Legend', Icons.palette_outlined),

              const SizedBox(height: 10),

              _buildLegend(theme),

              const SizedBox(height: 20),

              //================================================
              // TEMPERATURE COMPARISON GRAPH
              //================================================
              _sectionTitle(theme, 'Overall Temperature', Icons.thermostat),

              const SizedBox(height: 10),

              _buildSensorChart(
                theme: theme,
                series: temperatureSeries,
                unit: '°C',
                emptyMessage:
                    'No valid temperature readings '
                    'for the selected processes.',
              ),

              const SizedBox(height: 24),

              //================================================
              // WEIGHT COMPARISON GRAPH
              //================================================
              _sectionTitle(theme, 'Overall Fish Weight', Icons.scale),

              const SizedBox(height: 10),

              _buildSensorChart(
                theme: theme,
                series: weightSeries,
                unit: 'g',
                emptyMessage:
                    'No valid weight readings '
                    'for the selected processes.',
              ),

              const SizedBox(height: 20),

              //================================================
              // GRAPH EXPLANATION
              //================================================
              _graphInformation(theme),
            ],

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  //============================================================
  // OVERALL SUMMARY CARD
  //============================================================

  Widget _summaryCard(ThemeData theme) {
    final totalReadings = _processData.fold<int>(
      0,
      (total, item) => total + item.readings.length,
    );

    final completedProcesses = _processData
        .where((item) => item.record.isCompleted)
        .length;

    final selectedProcesses = _processData.length - _hiddenSeries.length;

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(18),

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
        children: [
          Row(
            children: [
              Expanded(
                child: _summaryItem(
                  theme,
                  Icons.analytics,
                  'Total Processes',
                  '${_processData.length}',
                ),
              ),

              Expanded(
                child: _summaryItem(
                  theme,
                  Icons.sensors,
                  'Loaded Readings',
                  '$totalReadings',
                ),
              ),
            ],
          ),

          const Divider(height: 28),

          Row(
            children: [
              Expanded(
                child: _summaryItem(
                  theme,
                  Icons.check_circle_outline,
                  'Completed',
                  '$completedProcesses',
                ),
              ),

              Expanded(
                child: _summaryItem(
                  theme,
                  Icons.visibility,
                  'Selected',
                  '$selectedProcesses',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  //============================================================
  // SUMMARY ITEM
  //============================================================

  Widget _summaryItem(
    ThemeData theme,
    IconData icon,
    String title,
    String value,
  ) {
    return Column(
      children: [
        Icon(icon, color: theme.colorScheme.primary),

        const SizedBox(height: 7),

        Text(
          title,

          textAlign: TextAlign.center,

          style: TextStyle(
            fontSize: 11,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),

        const SizedBox(height: 4),

        Text(
          value,

          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurface,
          ),
        ),
      ],
    );
  }

  //============================================================
  // SECTION TITLE
  //============================================================

  Widget _sectionTitle(ThemeData theme, String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary, size: 22),

        const SizedBox(width: 8),

        Expanded(
          child: Text(
            title,

            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  //============================================================
  // PROCESS INFORMATION ROW
  //============================================================

  Widget _processDetailRow(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Expanded(
            flex: 3,

            child: Text(
              label,

              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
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
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // PROCESS INFORMATION CARD
  //============================================================

  Widget _processInfoCard(
    ThemeData theme,
    _OverallProcessData item,
    int index,
  ) {
    final record = item.record;

    final color = _seriesColor(index);

    final statusColor = _statusColor(record);

    final selected = !_hiddenSeries.contains(index);

    final processTitle = record.processId > 0
        ? 'Process #${record.processId}'
        : 'Local Process ${index + 1}';

    return Container(
      width: double.infinity,

      margin: const EdgeInsets.only(bottom: 12),

      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: theme.cardColor,

        borderRadius: BorderRadius.circular(14),

        border: Border.all(
          color: selected
              ? color.withValues(alpha: 0.45)
              : theme.dividerColor.withValues(alpha: 0.15),
        ),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          //====================================================
          // PROCESS HEADER
          //====================================================

          Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.15),

                child: Icon(Icons.show_chart, color: color),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Text(
                      processTitle,

                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),

                    const SizedBox(height: 3),

                    Text(
                      _formatDateTime(record.startTime),

                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),

              Checkbox(
                value: selected,

                activeColor: color,

                onChanged: (_) {
                  _toggleSeries(index);
                },
              ),
            ],
          ),

          const SizedBox(height: 10),

          //====================================================
          // PROCESS MODE AND STATUS
          //====================================================
          Row(
            children: [
              Expanded(
                child: Text(
                  '${record.mode} Mode',

                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),

                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),

                  borderRadius: BorderRadius.circular(20),
                ),

                child: Text(
                  record.statusText,

                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),

          const Divider(height: 24),

          //====================================================
          // PROCESS DURATION
          //====================================================
          _processDetailRow(
            theme,
            'Total Process Duration',
            record.durationText,
          ),

          _processDetailRow(
            theme,
            'Configured Drying Duration',
            record.dryingDurationText,
          ),

          //====================================================
          // TEMPERATURE DATA
          //====================================================
          _processDetailRow(
            theme,
            'Target Temperature',
            record.formattedTargetTemperature,
          ),

          _processDetailRow(
            theme,
            'Final Temperature',
            record.formattedFinalTemperature,
          ),

          //====================================================
          // FISH WEIGHT DATA
          //====================================================
          _processDetailRow(
            theme,
            'Initial Fish Weight',
            record.formattedInitialWeight,
          ),

          _processDetailRow(
            theme,
            'Final Fish Weight',
            record.formattedFinalWeight,
          ),

          _processDetailRow(theme, 'Weight Loss', record.formattedWeightLoss),

          _processDetailRow(
            theme,
            'Weight Loss Percentage',
            record.formattedWeightLossPercentage,
          ),

          const Divider(height: 18),

          //====================================================
          // LOADED SENSOR DATA COUNT
          //====================================================
          Row(
            children: [
              Icon(Icons.sensors, size: 16, color: color),

              const SizedBox(width: 6),

              Expanded(
                child: Text(
                  '${item.readings.length} loaded '
                  'sensor reading'
                  '${item.readings.length == 1 ? '' : 's'}',

                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),

              if (item.readings.isEmpty)
                Text(
                  'No data',

                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,

                    fontSize: 10,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  //============================================================
  // GRAPH COLOR LEGEND
  //============================================================

  Widget _buildLegend(ThemeData theme) {
    final visibleIndexes = <int>[];

    for (int i = 0; i < _processData.length; i++) {
      if (!_hiddenSeries.contains(i) && _processData[i].readings.isNotEmpty) {
        visibleIndexes.add(i);
      }
    }

    if (visibleIndexes.isEmpty) {
      return _emptyDataCard(
        theme,
        message: 'No selected processes with sensor data.',
      );
    }

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: theme.cardColor,

        borderRadius: BorderRadius.circular(12),

        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),

      child: Wrap(
        spacing: 16,

        runSpacing: 12,

        children: visibleIndexes.map((index) {
          final record = _processData[index].record;

          final color = _seriesColor(index);

          return Row(
            mainAxisSize: MainAxisSize.min,

            children: [
              Container(
                width: 18,

                height: 4,

                decoration: BoxDecoration(
                  color: color,

                  borderRadius: BorderRadius.circular(10),
                ),
              ),

              const SizedBox(width: 6),

              Text(
                'Process #${record.processId}',

                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  //============================================================
  // CHART STATISTICS ITEM
  //============================================================

  Widget _chartStatistic(ThemeData theme, String title, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(
            title,

            style: TextStyle(
              fontSize: 10,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            value,

            maxLines: 1,

            overflow: TextOverflow.ellipsis,

            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // BUILD TEMPERATURE OR WEIGHT CHART
  //============================================================

  Widget _buildSensorChart({
    required ThemeData theme,

    required List<_ChartSeries> series,

    required String unit,

    required String emptyMessage,
  }) {
    if (series.isEmpty) {
      return _emptyDataCard(theme, message: emptyMessage);
    }

    final allSpots = series.expand((item) => item.spots).toList();

    final allValues = allSpots.map((spot) => spot.y).toList();

    final minimum = allValues.reduce(min);

    final maximum = allValues.reduce(max);

    final average =
        allValues.fold<double>(0.0, (sum, value) => sum + value) /
        allValues.length;

    return Container(
      width: double.infinity,

      height: 390,

      padding: const EdgeInsets.fromLTRB(12, 16, 18, 12),

      decoration: BoxDecoration(
        color: theme.cardColor,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          //====================================================
          // SENSOR STATISTICS
          //====================================================

          Row(
            children: [
              _chartStatistic(
                theme,
                'Minimum',
                '${minimum.toStringAsFixed(2)} $unit',
              ),

              _chartStatistic(
                theme,
                'Maximum',
                '${maximum.toStringAsFixed(2)} $unit',
              ),

              _chartStatistic(
                theme,
                'Average',
                '${average.toStringAsFixed(2)} $unit',
              ),
            ],
          ),

          const SizedBox(height: 8),

          Text(
            '${series.length} process series'
            ' • ${allSpots.length} data points',

            style: TextStyle(
              fontSize: 10,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 20),

          //====================================================
          // LINE CHART
          //====================================================
          Expanded(
            child: LineChart(
              _chartData(theme: theme, series: series, yUnit: unit),
            ),
          ),

          const SizedBox(height: 8),

          Center(
            child: Text(
              'Elapsed Time (minutes) • $unit',

              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // CREATE LINE CHART DATA
  //============================================================

  LineChartData _chartData({
    required ThemeData theme,

    required List<_ChartSeries> series,

    required String yUnit,
  }) {
    final allValues = <double>[];

    final allTimes = <double>[];

    final bars = <LineChartBarData>[];

    for (final item in series) {
      for (final spot in item.spots) {
        allValues.add(spot.y);
        allTimes.add(spot.x);
      }

      bars.add(
        LineChartBarData(
          spots: item.spots,

          // Straight segments prevent artificial overshoot.
          isCurved: false,

          barWidth: 2.5,

          color: item.color,

          isStrokeCapRound: true,

          dotData: FlDotData(show: item.spots.length <= 15),
        ),
      );
    }

    //==========================================================
    // Y-AXIS RANGE
    //==========================================================

    double minY = 0.0;

    double maxY = 1.0;

    if (allValues.isNotEmpty) {
      final lowest = allValues.reduce(min);

      final highest = allValues.reduce(max);

      final difference = highest - lowest;

      final padding = difference == 0
          ? max(highest.abs() * 0.05, 1.0)
          : max(difference * 0.10, 0.01);

      minY = max(0.0, lowest - padding);

      maxY = highest + padding;

      if (maxY <= minY) {
        maxY = minY + 1.0;
      }
    }

    final yInterval = max((maxY - minY) / 4.0, 0.01);

    //==========================================================
    // SHARED X-AXIS RANGE
    //==========================================================

    double maxX = 1.0;

    for (int i = 0; i < _processData.length; i++) {
      if (_hiddenSeries.contains(i)) {
        continue;
      }

      final durationMinutes =
          _processData[i].record.actualDurationSeconds / 60.0;

      maxX = max(maxX, durationMinutes);

      // Include any valid reading later than the stored
      // process duration, including the 2-second allowance.

      for (final reading in _processData[i].readings) {
        final timestamp = _readingTimestamp(reading);

        if (timestamp == null) continue;

        final minutes =
            timestamp
                .difference(_processData[i].record.startTime)
                .inMilliseconds /
            60000.0;

        maxX = max(maxX, minutes);
      }
    }

    if (allTimes.isNotEmpty) {
      maxX = max(maxX, allTimes.reduce(max));
    }

    final xInterval = max(maxX / 4.0, 0.25);

    final axisColor = theme.colorScheme.onSurfaceVariant;

    //==========================================================
    // RETURN CHART CONFIGURATION
    //==========================================================

    return LineChartData(
      minX: 0,

      maxX: maxX,

      minY: minY,

      maxY: maxY,

      //========================================================
      // GRID
      //========================================================
      gridData: FlGridData(
        show: true,

        drawVerticalLine: true,

        horizontalInterval: yInterval,

        verticalInterval: xInterval,

        getDrawingHorizontalLine: (_) {
          return FlLine(
            color: theme.dividerColor.withValues(alpha: 0.18),

            strokeWidth: 1,
          );
        },

        getDrawingVerticalLine: (_) {
          return FlLine(
            color: theme.dividerColor.withValues(alpha: 0.10),

            strokeWidth: 1,
          );
        },
      ),

      //========================================================
      // CHART BORDER
      //========================================================
      borderData: FlBorderData(
        show: true,

        border: Border(
          left: BorderSide(color: theme.dividerColor),

          bottom: BorderSide(color: theme.dividerColor),
        ),
      ),

      //========================================================
      // CHART SERIES
      //========================================================
      lineBarsData: bars,

      //========================================================
      // AXIS TITLES
      //========================================================
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),

        rightTitles: const AxisTitles(
          sideTitles: SideTitles(showTitles: false),
        ),

        //======================================================
        // Y-AXIS
        //======================================================
        leftTitles: AxisTitles(
          axisNameWidget: Text(
            yUnit,

            style: TextStyle(fontSize: 11, color: axisColor),
          ),

          axisNameSize: 18,

          sideTitles: SideTitles(
            showTitles: true,

            reservedSize: 58,

            interval: yInterval,

            getTitlesWidget: (value, meta) {
              return Padding(
                padding: const EdgeInsets.only(right: 5),

                child: Text(
                  value.toStringAsFixed(2),

                  textAlign: TextAlign.right,

                  style: TextStyle(fontSize: 9, color: axisColor),
                ),
              );
            },
          ),
        ),

        //======================================================
        // X-AXIS
        //======================================================
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,

            reservedSize: 30,

            interval: xInterval,

            getTitlesWidget: (value, meta) {
              return Padding(
                padding: const EdgeInsets.only(top: 8),

                child: Text(
                  value.toStringAsFixed(1),

                  style: TextStyle(fontSize: 9, color: axisColor),
                ),
              );
            },
          ),
        ),
      ),

      //========================================================
      // CHART TOUCH TOOLTIP
      //========================================================
      lineTouchData: LineTouchData(
        enabled: true,

        touchTooltipData: LineTouchTooltipData(
          fitInsideHorizontally: true,

          fitInsideVertically: true,

          getTooltipItems: (touchedSpots) {
            return touchedSpots.map((spot) {
              final seriesIndex = spot.barIndex;

              if (seriesIndex < 0 || seriesIndex >= series.length) {
                return null;
              }

              final item = series[seriesIndex];

              final elapsedSeconds = (spot.x * 60.0).round();

              final minutes = elapsedSeconds ~/ 60;

              final seconds = elapsedSeconds % 60;

              final elapsed =
                  '${minutes.toString().padLeft(2, '0')}:'
                  '${seconds.toString().padLeft(2, '0')}';

              return LineTooltipItem(
                'Process #${item.record.processId}\n'
                '${spot.y.toStringAsFixed(2)} $yUnit\n'
                'Elapsed: $elapsed',

                const TextStyle(
                  color: Colors.white,

                  fontWeight: FontWeight.bold,

                  fontSize: 11,
                ),
              );
            }).toList();
          },
        ),
      ),
    );
  }

  //============================================================
  // GRAPH INFORMATION
  //============================================================

  Widget _graphInformation(ThemeData theme) {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: theme.cardColor,

        borderRadius: BorderRadius.circular(14),

        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Icon(Icons.info_outline, color: theme.colorScheme.primary, size: 22),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  'About the Graphs',

                  style: TextStyle(
                    fontWeight: FontWeight.bold,

                    color: theme.colorScheme.onSurface,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  'Each colored line represents a separate '
                  'tinapa processing session. All processes '
                  'start at zero elapsed minutes so their '
                  'temperature and fish weight changes can '
                  'be compared directly.\n\n'
                  'Temperature is displayed in Celsius '
                  'and fish weight in grams. Only valid '
                  'loaded sensor readings are included.\n\n'
                  'The average is calculated from the loaded '
                  'sensor measurements. Connecting lines '
                  'represent changes between recorded '
                  'measurements, not continuous sensor data.',

                  style: TextStyle(
                    fontSize: 12,

                    height: 1.5,

                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // EMPTY DATA CARD
  //============================================================

  Widget _emptyDataCard(ThemeData theme, {required String message}) {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(30),

      decoration: BoxDecoration(
        color: theme.cardColor,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),

      child: Column(
        children: [
          Icon(
            Icons.show_chart,

            size: 45,

            color: theme.colorScheme.onSurfaceVariant,
          ),

          const SizedBox(height: 12),

          Text(
            message,

            textAlign: TextAlign.center,

            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  //============================================================
  // ERROR SCREEN
  //============================================================

  Widget _buildError(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            Icon(Icons.error_outline, size: 50, color: theme.colorScheme.error),

            const SizedBox(height: 12),

            Text(
              'Failed to load overall data.',

              textAlign: TextAlign.center,

              style: TextStyle(
                fontSize: 18,

                fontWeight: FontWeight.bold,

                color: theme.colorScheme.onSurface,
              ),
            ),

            const SizedBox(height: 8),

            Text(
              _errorMessage ?? 'Unknown error',

              textAlign: TextAlign.center,

              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),

            const SizedBox(height: 16),

            ElevatedButton.icon(
              onPressed: _loadOverallData,

              icon: const Icon(Icons.refresh),

              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  //============================================================
  // FORMAT DATE AND TIME
  //============================================================

  String _formatDateTime(DateTime dateTime) {
    final localTime = dateTime.toLocal();

    final date =
        '${localTime.day.toString().padLeft(2, '0')}/'
        '${localTime.month.toString().padLeft(2, '0')}/'
        '${localTime.year}';

    final hour = localTime.hour % 12 == 0 ? 12 : localTime.hour % 12;

    final minute = localTime.minute.toString().padLeft(2, '0');

    final period = localTime.hour >= 12 ? 'PM' : 'AM';

    return '$date • $hour:$minute $period';
  }
}

//==============================================================
// OVERALL PROCESS DATA MODEL
//==============================================================

class _OverallProcessData {
  final ProcessRecord record;

  final List<Map<String, dynamic>> readings;

  const _OverallProcessData({required this.record, required this.readings});
}

//==============================================================
// CHART SERIES MODEL
//==============================================================

class _ChartSeries {
  final ProcessRecord record;

  final Color color;

  final List<FlSpot> spots;

  const _ChartSeries({
    required this.record,
    required this.color,
    required this.spots,
  });
}
