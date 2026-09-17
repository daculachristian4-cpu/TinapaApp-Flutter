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

  @override
  void initState() {
    super.initState();
    _loadOverallData();
  }

  Future<void> _loadOverallData() async {
    if (widget.records.isEmpty) {
      setState(() {
        _loading = false;
      });
      return;
    }

    try {
      final results = await Future.wait(
        widget.records.map((record) async {
          final readings = await _supabaseService
              .fetchSensorReadingsForProcessRange(
                processId: record.processId,
                startTime: record.startTime,
                endTime: record.endTime,
              );

          return _OverallProcessData(record: record, readings: readings);
        }),
      );

      if (!mounted) return;

      setState(() {
        _processData
          ..clear()
          ..addAll(results);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Overall Data Graph')),
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 50,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                'Failed to load overall data.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _errorMessage = null;
                  });

                  _loadOverallData();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final processesWithData = _processData
        .where((item) => item.readings.isNotEmpty)
        .toList();

    return RefreshIndicator(
      onRefresh: _loadOverallData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
              'All historical processes and sensor readings.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            _summaryCard(theme),
            const SizedBox(height: 20),
            _sectionTitle(theme, 'Processes Included'),
            const SizedBox(height: 10),
            ..._processData.map((item) => _processInfoCard(theme, item)),
            const SizedBox(height: 20),
            if (processesWithData.isEmpty)
              _emptyDataCard(theme)
            else ...[
              _sectionTitle(theme, 'Overall Temperature'),
              const SizedBox(height: 10),
              _chartCard(
                theme,
                _buildTemperatureChart(theme, processesWithData),
              ),
              const SizedBox(height: 20),
              _sectionTitle(theme, 'Overall Weight'),
              const SizedBox(height: 10),
              _chartCard(theme, _buildWeightChart(theme, processesWithData)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _summaryCard(ThemeData theme) {
    final totalReadings = _processData.fold<int>(
      0,
      (total, item) => total + item.readings.length,
    );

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
      child: Row(
        children: [
          Expanded(
            child: _summaryItem(
              theme,
              Icons.analytics,
              'Processes',
              '${_processData.length}',
            ),
          ),
          Expanded(
            child: _summaryItem(
              theme,
              Icons.sensors,
              'Sensor Readings',
              '$totalReadings',
            ),
          ),
        ],
      ),
    );
  }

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
        const SizedBox(height: 3),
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

  Widget _sectionTitle(ThemeData theme, String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: theme.colorScheme.onSurface,
      ),
    );
  }

  Widget _processInfoCard(ThemeData theme, _OverallProcessData item) {
    final record = item.record;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
            child: Text(
              '${record.processId}',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Process #${record.processId}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _formatDateTime(record.startTime),
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${item.readings.length} sensor reading${item.readings.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontSize: 11,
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

  Widget _emptyDataCard(ThemeData theme) {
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
            size: 50,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'No sensor data found for the historical processes.',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _chartCard(ThemeData theme, Widget chart) {
    return Container(
      width: double.infinity,
      height: 330,
      padding: const EdgeInsets.fromLTRB(8, 18, 18, 12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),
      child: chart,
    );
  }

  Widget _buildTemperatureChart(
    ThemeData theme,
    List<_OverallProcessData> data,
  ) {
    final bars = <LineChartBarData>[];

    for (int i = 0; i < data.length; i++) {
      final item = data[i];

      final spots = _createSpots(
        item,
        (reading) => _toDouble(reading['temperature']),
      );

      if (spots.isEmpty) continue;

      bars.add(
        LineChartBarData(
          spots: spots,
          isCurved: true,
          barWidth: 2.5,
          color: _seriesColor(i),
          dotData: const FlDotData(show: false),
        ),
      );
    }

    return LineChart(
      _chartData(theme: theme, bars: bars, data: data, yUnit: '°C'),
    );
  }

  Widget _buildWeightChart(ThemeData theme, List<_OverallProcessData> data) {
    final bars = <LineChartBarData>[];

    for (int i = 0; i < data.length; i++) {
      final item = data[i];

      final spots = _createSpots(
        item,
        (reading) => _toDouble(reading['weight']),
      );

      if (spots.isEmpty) continue;

      bars.add(
        LineChartBarData(
          spots: spots,
          isCurved: true,
          barWidth: 2.5,
          color: _seriesColor(i),
          dotData: const FlDotData(show: false),
        ),
      );
    }

    return LineChart(
      _chartData(theme: theme, bars: bars, data: data, yUnit: 'kg'),
    );
  }

  LineChartData _chartData({
    required ThemeData theme,
    required List<LineChartBarData> bars,
    required List<_OverallProcessData> data,
    required String yUnit,
  }) {
    final allValues = <double>[];

    for (final item in data) {
      for (final reading in item.readings) {
        final value = _toDouble(
          reading[yUnit == '°C' ? 'temperature' : 'weight'],
        );

        if (value != null) {
          allValues.add(value);
        }
      }
    }

    double minY = 0;
    double maxY = 1;

    if (allValues.isNotEmpty) {
      final lowest = allValues.reduce(min);
      final highest = allValues.reduce(max);

      final padding = max((highest - lowest) * 0.10, 1.0);

      minY = lowest - padding;
      maxY = highest + padding;

      if (minY < 0 && yUnit == 'kg') {
        minY = 0;
      }

      if (minY == maxY) {
        maxY = minY + 1;
      }
    }

    double maxX = 1;

    for (final item in data) {
      for (final reading in item.readings) {
        final timestamp = DateTime.tryParse(reading['created_at'].toString());

        if (timestamp == null) continue;

        final minutes = max(
          0.0,
          timestamp.difference(item.record.startTime).inMilliseconds / 60000,
        );

        if (minutes > maxX) {
          maxX = minutes;
        }
      }
    }

    if (maxX <= 0) {
      maxX = 1;
    }

    return LineChartData(
      minX: 0,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) {
          return FlLine(
            color: theme.dividerColor.withValues(alpha: 0.15),
            strokeWidth: 1,
          );
        },
      ),
      borderData: FlBorderData(show: false),
      lineBarsData: bars,
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(
          sideTitles: SideTitles(showTitles: false),
        ),
        leftTitles: AxisTitles(
          axisNameWidget: Text(
            yUnit,
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 45,
            getTitlesWidget: (value, meta) {
              return Text(
                value.toStringAsFixed(yUnit == '°C' ? 0 : 1),
                style: TextStyle(
                  fontSize: 9,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            },
          ),
        ),
        bottomTitles: AxisTitles(
          axisNameWidget: Text(
            'Elapsed Time (min)',
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 32,
            getTitlesWidget: (value, meta) {
              return Text(
                value.toStringAsFixed(0),
                style: TextStyle(
                  fontSize: 9,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            },
          ),
        ),
      ),
      lineTouchData: LineTouchData(enabled: true),
    );
  }

  List<FlSpot> _createSpots(
    _OverallProcessData item,
    double? Function(Map<String, dynamic>) valueGetter,
  ) {
    final spots = <FlSpot>[];

    for (final reading in item.readings) {
      final timestamp = DateTime.tryParse(reading['created_at'].toString());

      final value = valueGetter(reading);

      if (timestamp == null || value == null) {
        continue;
      }

      final minutes = max(
        0.0,
        timestamp.difference(item.record.startTime).inMilliseconds / 60000,
      );

      spots.add(FlSpot(minutes, value));
    }

    return spots;
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value.toString());
  }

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

  String _formatDateTime(DateTime dateTime) {
    final date =
        '${dateTime.day.toString().padLeft(2, '0')}/'
        '${dateTime.month.toString().padLeft(2, '0')}/'
        '${dateTime.year}';

    final hour = dateTime.hour % 12 == 0 ? 12 : dateTime.hour % 12;

    final minute = dateTime.minute.toString().padLeft(2, '0');

    final period = dateTime.hour >= 12 ? 'PM' : 'AM';

    return '$date • $hour:$minute $period';
  }
}

// ============================================================
// OVERALL PROCESS DATA
// ============================================================

class _OverallProcessData {
  final ProcessRecord record;
  final List<Map<String, dynamic>> readings;

  const _OverallProcessData({required this.record, required this.readings});
}
