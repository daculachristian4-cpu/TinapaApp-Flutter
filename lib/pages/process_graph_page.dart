import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import '../models/process_record.dart';
import '../services/supabase_service.dart';

class ProcessGraphPage extends StatefulWidget {
  final ProcessRecord record;

  const ProcessGraphPage({super.key, required this.record});

  @override
  State<ProcessGraphPage> createState() => _ProcessGraphPageState();
}

class _ProcessGraphPageState extends State<ProcessGraphPage> {
  final SupabaseService _supabaseService = SupabaseService();

  List<Map<String, dynamic>> readings = [];

  bool loading = true;
  String? error;

  static const Color temperatureColor = Color(0xFFF97316);

  static const Color weightColor = Color(0xFF0F766E);

  @override
  void initState() {
    super.initState();
    _loadReadings();
  }

  //======================================================
  // SENSOR TIMESTAMP
  //======================================================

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
      final parsed = DateTime.tryParse(createdAt.toString());

      if (parsed != null) {
        return parsed.toLocal();
      }
    }

    return null;
  }

  //======================================================
  // TIME FORMAT
  //======================================================

  String _formatTime(DateTime? date) {
    if (date == null) {
      return 'Unknown time';
    }

    final localDate = date.toLocal();

    final hour = localDate.hour % 12 == 0 ? 12 : localDate.hour % 12;

    final minute = localDate.minute.toString().padLeft(2, '0');

    final second = localDate.second.toString().padLeft(2, '0');

    final period = localDate.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute:$second $period';
  }

  //======================================================
  // DATE FORMAT
  //======================================================

  String _formatDate(DateTime date) {
    final localDate = date.toLocal();

    return '${localDate.day.toString().padLeft(2, '0')}/'
        '${localDate.month.toString().padLeft(2, '0')}/'
        '${localDate.year}';
  }

  //======================================================
  // SAFE NUMBER CONVERSION
  //======================================================

  double? _toDouble(dynamic value) {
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

  //======================================================
  // VALID CHAMBER TEMPERATURE
  //======================================================

  double? _temperatureValue(dynamic value) {
    final temperature = _toDouble(value);

    if (temperature == null || temperature < 0 || temperature > 1023.75) {
      return null;
    }

    return temperature;
  }

  //======================================================
  // VALID FISH WEIGHT IN GRAMS
  //======================================================

  double? _weightGramsValue(dynamic value) {
    final weightKg = _toDouble(value);

    if (weightKg == null || weightKg < 0) {
      return null;
    }

    // Supabase stores kilograms.
    // Graph displays grams.

    final weightGrams = weightKg * 1000.0;

    if (!weightGrams.isFinite) {
      return null;
    }

    return weightGrams;
  }

  //======================================================
  // LOAD SENSOR READINGS
  //======================================================

  Future<void> _loadReadings() async {
    if (!mounted) {
      return;
    }

    setState(() {
      loading = true;
      error = null;
    });

    try {
      if (widget.record.processId <= 0) {
        throw Exception('This process has no saved database ID.');
      }

      final data = await _supabaseService.fetchSensorReadingsForProcessRange(
        processId: widget.record.processId,
        startTime: widget.record.startTime,
        endTime: widget.record.endTime,
      );

      final validReadings = <Map<String, dynamic>>[];

      final processStart = widget.record.startTime;

      final processEnd = widget.record.endTime.add(const Duration(seconds: 2));

      //==================================================
      // FILTER INVALID SENSOR READINGS
      //==================================================

      for (final reading in data) {
        final timestamp = _readingTimestamp(reading);

        if (timestamp == null) {
          continue;
        }

        if (timestamp.isBefore(processStart) || timestamp.isAfter(processEnd)) {
          continue;
        }

        final temperature = _temperatureValue(reading['temperature']);

        final weight = _weightGramsValue(reading['weight']);

        // Keep the record if at least one
        // valid sensor measurement exists.

        if (temperature == null && weight == null) {
          continue;
        }

        validReadings.add(reading);
      }

      //==================================================
      // SORT BY ACTUAL SENSOR TIMESTAMP
      //==================================================

      validReadings.sort((a, b) {
        final dateA = _readingTimestamp(a);
        final dateB = _readingTimestamp(b);

        if (dateA == null && dateB == null) {
          return 0;
        }

        if (dateA == null) {
          return 1;
        }

        if (dateB == null) {
          return -1;
        }

        return dateA.compareTo(dateB);
      });

      if (!mounted) {
        return;
      }

      setState(() {
        readings = validReadings;
        loading = false;
      });

      debugPrint(
        'PROCESS GRAPH LOADED: '
        'Process=${widget.record.processId}, '
        'Readings=${readings.length}',
      );
    } catch (e) {
      if (!mounted) {
        return;
      }

      setState(() {
        error = e.toString();
        loading = false;
      });

      debugPrint('PROCESS GRAPH LOAD ERROR: $e');
    }
  }

  //======================================================
  // CREATE GRAPH SPOTS
  // X = ELAPSED MINUTES FROM PROCESS START
  //======================================================

  List<FlSpot> _createSpots(String field) {
    final spots = <FlSpot>[];

    final processStart = widget.record.startTime;

    final processEnd = widget.record.endTime.add(const Duration(seconds: 2));

    for (final reading in readings) {
      final timestamp = _readingTimestamp(reading);

      if (timestamp == null) {
        continue;
      }

      if (timestamp.isBefore(processStart) || timestamp.isAfter(processEnd)) {
        continue;
      }

      double? value;

      if (field == 'temperature') {
        value = _temperatureValue(reading['temperature']);
      } else if (field == 'weight') {
        value = _weightGramsValue(reading['weight']);
      }

      if (value == null) {
        continue;
      }

      final elapsedSeconds =
          timestamp.difference(processStart).inMilliseconds / 1000.0;

      if (elapsedSeconds < 0) {
        continue;
      }

      final elapsedMinutes = elapsedSeconds / 60.0;

      spots.add(FlSpot(elapsedMinutes, value));
    }

    spots.sort((a, b) => a.x.compareTo(b.x));

    return spots;
  }

  //======================================================
  // TEMPERATURE GRAPH DATA
  //======================================================

  List<FlSpot> _temperatureSpots() {
    return _createSpots('temperature');
  }

  //======================================================
  // WEIGHT GRAPH DATA
  //======================================================

  List<FlSpot> _weightSpots() {
    return _createSpots('weight');
  }

  //======================================================
  // PROCESS STATUS COLOR
  //======================================================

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

  //======================================================
  // SUMMARY DETAIL ROW
  //======================================================

  Widget _detailRow(String label, String value) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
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
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  //======================================================
  // PROCESS SUMMARY
  //======================================================

  Widget _buildProcessSummary() {
    final theme = Theme.of(context);

    final record = widget.record;

    final statusColor = _statusColor(record);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Process #${record.processId}',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      _formatDate(record.date),
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  record.statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),

          const Divider(height: 24),

          _detailRow('Start Time', _formatTime(record.startTime)),

          _detailRow('End Time', _formatTime(record.endTime)),

          _detailRow('Processing Mode', record.mode),

          _detailRow('Total Process Duration', record.durationText),

          _detailRow('Configured Drying Duration', record.dryingDurationText),

          _detailRow('Target Temperature', record.formattedTargetTemperature),

          _detailRow('Final Temperature', record.formattedFinalTemperature),

          const Divider(height: 20),

          _detailRow('Initial Fish Weight', record.formattedInitialWeight),

          _detailRow('Final Fish Weight', record.formattedFinalWeight),

          _detailRow('Weight Loss', record.formattedWeightLoss),

          _detailRow(
            'Weight Loss Percentage',
            record.formattedWeightLossPercentage,
          ),

          _detailRow('Loaded Sensor Records', '${readings.length}'),
        ],
      ),
    );
  }

  //======================================================
  // GRAPH STATISTIC ITEM
  //======================================================

  Widget _statItem(String label, String value, Color color) {
    final theme = Theme.of(context);

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  //======================================================
  // GRAPH EMPTY STATE
  //======================================================

  Widget _emptyGraph({
    required String title,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      height: 230,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color),

              const SizedBox(width: 8),

              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          Expanded(
            child: Center(
              child: Text(
                'No valid sensor data available.',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ),
    );
  }

  //======================================================
  // BUILD SENSOR GRAPH
  //======================================================

  Widget _buildGraph({
    required String title,
    required List<FlSpot> spots,
    required String unit,
    required Color color,
    required IconData icon,
  }) {
    final theme = Theme.of(context);

    final isDark = theme.brightness == Brightness.dark;

    if (spots.isEmpty) {
      return _emptyGraph(title: title, icon: icon, color: color);
    }

    //====================================================
    // MINIMUM, MAXIMUM AND AVERAGE
    //====================================================

    final yValues = spots.map((spot) => spot.y).toList();

    final minValue = yValues.reduce((a, b) => a < b ? a : b);

    final maxValue = yValues.reduce((a, b) => a > b ? a : b);

    final averageValue =
        yValues.fold<double>(0.0, (sum, value) => sum + value) / yValues.length;

    //====================================================
    // SAFE Y-AXIS RANGE
    //====================================================

    final difference = maxValue - minValue;

    final yPadding = difference == 0
        ? math.max(maxValue.abs() * 0.05, 1.0)
        : difference * 0.10;

    final chartMinY = math.max(0.0, minValue - yPadding);

    final chartMaxY = maxValue + yPadding;

    final yInterval = math.max((chartMaxY - chartMinY) / 4.0, 0.01);

    //====================================================
    // SHARED ELAPSED TIME RANGE
    //====================================================

    final recordedDuration = widget.record.actualDurationSeconds / 60.0;

    final maxX = math.max(1.0, math.max(recordedDuration, spots.last.x));

    final xInterval = math.max(maxX / 4.0, 0.25);

    final axisColor = theme.colorScheme.onSurfaceVariant;

    return Container(
      width: double.infinity,
      height: 380,

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: theme.cardColor,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.05),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          //================================================
          // GRAPH TITLE
          //================================================

          Row(
            children: [
              Icon(icon, color: color),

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
          ),

          const SizedBox(height: 14),

          //================================================
          // GRAPH STATISTICS
          //================================================
          Row(
            children: [
              _statItem(
                'Minimum',
                '${minValue.toStringAsFixed(2)} $unit',
                color,
              ),

              _statItem(
                'Maximum',
                '${maxValue.toStringAsFixed(2)} $unit',
                color,
              ),

              _statItem(
                'Average',
                '${averageValue.toStringAsFixed(2)} $unit',
                color,
              ),
            ],
          ),

          const SizedBox(height: 20),

          //================================================
          // ACTUAL LINE CHART
          //================================================
          Expanded(
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: maxX,

                minY: chartMinY,
                maxY: chartMaxY,

                //========================================
                // GRID LINES
                //========================================
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: true,

                  horizontalInterval: yInterval,

                  verticalInterval: xInterval,

                  getDrawingHorizontalLine: (value) {
                    return FlLine(
                      color: theme.dividerColor.withValues(alpha: 0.25),
                      strokeWidth: 1,
                    );
                  },

                  getDrawingVerticalLine: (value) {
                    return FlLine(
                      color: theme.dividerColor.withValues(alpha: 0.15),
                      strokeWidth: 1,
                    );
                  },
                ),

                //========================================
                // GRAPH AXIS TITLES
                //========================================
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),

                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),

                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: xInterval,

                      getTitlesWidget: (value, meta) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            value.toStringAsFixed(1),
                            style: TextStyle(fontSize: 10, color: axisColor),
                          ),
                        );
                      },
                    ),
                  ),

                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 58,
                      interval: yInterval,

                      getTitlesWidget: (value, meta) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Text(
                            value.toStringAsFixed(2),
                            style: TextStyle(fontSize: 10, color: axisColor),
                            textAlign: TextAlign.right,
                          ),
                        );
                      },
                    ),
                  ),
                ),

                //========================================
                // GRAPH BORDER
                //========================================
                borderData: FlBorderData(
                  show: true,
                  border: Border(
                    left: BorderSide(color: theme.dividerColor),

                    bottom: BorderSide(color: theme.dividerColor),
                  ),
                ),

                //========================================
                // GRAPH TOUCH TOOLTIP
                //========================================
                lineTouchData: LineTouchData(
                  enabled: true,

                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (touchedSpots) {
                      return touchedSpots.map((spot) {
                        final elapsedSeconds = (spot.x * 60).round();

                        final minutes = elapsedSeconds ~/ 60;

                        final seconds = elapsedSeconds % 60;

                        final elapsed =
                            '${minutes.toString().padLeft(2, '0')}:'
                            '${seconds.toString().padLeft(2, '0')}';

                        return LineTooltipItem(
                          '${spot.y.toStringAsFixed(2)} $unit\n'
                          'Elapsed: $elapsed',

                          const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        );
                      }).toList();
                    },
                  ),
                ),

                //========================================
                // SENSOR LINE
                //========================================
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,

                    color: color,

                    // Use actual linear segments.
                    // Avoid artificial curved overshoot.
                    isCurved: false,

                    barWidth: 2.5,

                    isStrokeCapRound: true,

                    dotData: FlDotData(show: spots.length <= 20),

                    belowBarData: BarAreaData(
                      show: true,

                      color: color.withValues(alpha: 0.08),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          //================================================
          // GRAPH AXIS DESCRIPTION
          //================================================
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

  //======================================================
  // SENSOR READING CARD
  //======================================================

  Widget _buildReadingCard(Map<String, dynamic> reading) {
    final theme = Theme.of(context);

    final timestamp = _readingTimestamp(reading);

    final temperature = _temperatureValue(reading['temperature']);

    final weight = _weightGramsValue(reading['weight']);

    final temperatureText = temperature == null
        ? '--'
        : '${temperature.toStringAsFixed(2)}°C';

    final weightText = weight == null ? '--' : '${weight.toStringAsFixed(2)} g';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),

      child: Padding(
        padding: const EdgeInsets.all(14),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            //==============================================
            // SENSOR TIMESTAMP
            //==============================================

            Row(
              children: [
                Icon(
                  Icons.access_time,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),

                const SizedBox(width: 8),

                Expanded(
                  child: Text(
                    _formatTime(timestamp),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),

                if (timestamp != null)
                  Text(
                    _formatDate(timestamp),
                    style: TextStyle(
                      fontSize: 10,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),

            const Divider(height: 20),

            //==============================================
            // TEMPERATURE AND FISH WEIGHT
            //==============================================
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.thermostat,
                        color: temperatureColor,
                        size: 25,
                      ),

                      const SizedBox(width: 7),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [
                            Text(
                              'Temperature',
                              style: TextStyle(
                                fontSize: 10,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),

                            const SizedBox(height: 4),

                            Text(
                              temperatureText,

                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: temperatureColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: Row(
                    children: [
                      const Icon(Icons.scale, color: weightColor, size: 25),

                      const SizedBox(width: 7),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [
                            Text(
                              'Fish Weight',
                              style: TextStyle(
                                fontSize: 10,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),

                            const SizedBox(height: 4),

                            Text(
                              weightText,

                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: weightColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  //======================================================
  // EMPTY SENSOR READINGS
  //======================================================

  Widget _emptyReadings() {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(20),

        child: Center(child: Text('No sensor readings found.')),
      ),
    );
  }

  //======================================================
  // ERROR SCREEN
  //======================================================

  Widget _buildError() {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 45),

            const SizedBox(height: 12),

            const Text(
              'Failed to load graph data',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 8),

            Text(
              error ?? 'Unknown error',

              textAlign: TextAlign.center,

              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),

            const SizedBox(height: 16),

            ElevatedButton.icon(
              onPressed: _loadReadings,

              icon: const Icon(Icons.refresh),

              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  //======================================================
  // BUILD PROCESS GRAPH PAGE
  //======================================================

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Process Graph'),

        actions: [
          IconButton(
            onPressed: loading ? null : _loadReadings,

            icon: const Icon(Icons.refresh),

            tooltip: 'Refresh readings',
          ),
        ],
      ),

      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? _buildError()
          : RefreshIndicator(
              onRefresh: _loadReadings,

              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),

                slivers: [
                  //==================================
                  // PROCESS SUMMARY AND GRAPHS
                  //==================================

                  SliverPadding(
                    padding: const EdgeInsets.all(16),

                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          _buildProcessSummary(),

                          const SizedBox(height: 20),

                          //==========================
                          // TEMPERATURE HISTORY
                          //==========================
                          _buildGraph(
                            title: 'Temperature History',

                            spots: _temperatureSpots(),

                            unit: '°C',

                            color: temperatureColor,

                            icon: Icons.thermostat,
                          ),

                          const SizedBox(height: 20),

                          //==========================
                          // FISH WEIGHT HISTORY
                          //==========================
                          _buildGraph(
                            title: 'Fish Weight History',

                            spots: _weightSpots(),

                            unit: 'g',

                            color: weightColor,

                            icon: Icons.scale,
                          ),

                          const SizedBox(height: 24),

                          //==========================
                          // SENSOR RECORDS HEADER
                          //==========================
                          Text(
                            'Sensor Readings',

                            style: TextStyle(
                              fontSize: 20,

                              fontWeight: FontWeight.bold,

                              color: theme.colorScheme.onSurface,
                            ),
                          ),

                          const SizedBox(height: 4),

                          Text(
                            '${readings.length} loaded records'
                            ' • Latest first',

                            style: TextStyle(
                              fontSize: 12,

                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  //==================================
                  // SENSOR READINGS
                  //==================================
                  if (readings.isEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),

                      sliver: SliverToBoxAdapter(child: _emptyReadings()),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),

                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          // Display newest
                          // sensor readings first.

                          final reading = readings[readings.length - 1 - index];

                          return _buildReadingCard(reading);
                        }, childCount: readings.length),
                      ),
                    ),

                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ),
    );
  }
}
