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

  @override
  void initState() {
    super.initState();
    _loadReadings();
  }

  //======================================================
  // TIMESTAMP
  //======================================================

  DateTime? _readingTimestamp(Map<String, dynamic> reading) {
    final recordedAt = reading['recorded_at'];

    if (recordedAt != null) {
      final parsed = DateTime.tryParse(recordedAt.toString());
      if (parsed != null) return parsed.toLocal();
    }

    final createdAt = reading['created_at'];

    if (createdAt != null) {
      final parsed = DateTime.tryParse(createdAt.toString());
      if (parsed != null) return parsed.toLocal();
    }

    return null;
  }

  String _formatTime(DateTime? date) {
    if (date == null) return 'Unknown time';

    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final second = date.second.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute:$second $period';
  }

  //======================================================
  // SAFE NUMBER CONVERSION
  //======================================================

  double? _toDouble(dynamic value) {
    if (value == null) return null;

    final result = double.tryParse(value.toString());

    if (result == null || !result.isFinite) {
      return null;
    }

    return result;
  }

  //======================================================
  // LOAD SENSOR READINGS
  //======================================================

  Future<void> _loadReadings() async {
    setState(() {
      loading = true;
      error = null;
    });

    try {
      final data = await _supabaseService.fetchSensorReadings(
        widget.record.processId,
      );

      final sortedData = List<Map<String, dynamic>>.from(data);

      sortedData.sort((a, b) {
        final dateA = _readingTimestamp(a);
        final dateB = _readingTimestamp(b);

        if (dateA == null && dateB == null) return 0;
        if (dateA == null) return 1;
        if (dateB == null) return -1;

        return dateA.compareTo(dateB);
      });

      if (!mounted) return;

      setState(() {
        readings = sortedData;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  //======================================================
  // CREATE GRAPH SPOTS
  // X = ELAPSED MINUTES FROM PROCESS START
  //======================================================

  List<FlSpot> _createSpots(String field) {
    final spots = <FlSpot>[];

    final processStart = widget.record.startTime;

    for (final reading in readings) {
      final timestamp = _readingTimestamp(reading);
      final value = _toDouble(reading[field]);

      if (timestamp == null || value == null) {
        continue;
      }

      final elapsedSeconds =
          timestamp.difference(processStart).inMilliseconds / 1000.0;

      // Ignore readings before process start.
      if (elapsedSeconds < 0) {
        continue;
      }

      // Ignore readings after process end.
      if (timestamp.isAfter(widget.record.endTime)) {
        continue;
      }

      final elapsedMinutes = elapsedSeconds / 60.0;

      spots.add(FlSpot(elapsedMinutes, value));
    }

    spots.sort((a, b) => a.x.compareTo(b.x));

    return spots;
  }

  List<FlSpot> _temperatureSpots() {
    return _createSpots('temperature');
  }

  List<FlSpot> _weightSpots() {
    return _createSpots('weight');
  }

  //======================================================
  // GRAPH
  //======================================================

  Widget _buildGraph({
    required String title,
    required List<FlSpot> spots,
    required String unit,
  }) {
    if (spots.isEmpty) {
      return Container(
        height: 300,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text('No sensor data available.'),
      );
    }

    final yValues = spots.map((spot) => spot.y).toList();

    final minValue = yValues.reduce((a, b) => a < b ? a : b);
    final maxValue = yValues.reduce((a, b) => a > b ? a : b);

    final yPadding = maxValue == minValue
        ? (maxValue.abs() * 0.05).clamp(1.0, double.infinity).toDouble()
        : (maxValue - minValue) * 0.10;

    final maxX = spots.last.x <= 0 ? 1.0 : spots.last.x;

    final chartMinY = minValue - yPadding;
    final chartMaxY = maxValue + yPadding;

    return Container(
      height: 320,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 15),

          Expanded(
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: maxX,
                minY: chartMinY,
                maxY: chartMaxY,

                gridData: const FlGridData(show: true),

                titlesData: const FlTitlesData(
                  topTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                ),

                borderData: FlBorderData(show: true),

                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    barWidth: 3,
                    dotData: const FlDotData(show: false),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Elapsed Time (minutes) • $unit',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
        ],
      ),
    );
  }

  //======================================================
  // SENSOR READING LIST
  //======================================================

  Widget _buildReadingList() {
    if (readings.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: Text('No sensor readings found.')),
        ),
      );
    }

    return Column(
      children: readings.reversed.map((reading) {
        final timestamp = _readingTimestamp(reading);
        final temperature = _toDouble(reading['temperature']);
        final weight = _toDouble(reading['weight']);
        final humidity = _toDouble(reading['humidity']);

        return Card(
          child: ListTile(
            leading: const Icon(Icons.access_time),

            title: Text(_formatTime(timestamp)),

            subtitle: Text(
              'Temperature: ${temperature?.toStringAsFixed(1) ?? '--'} °C\n'
              'Weight: ${weight?.toStringAsFixed(2) ?? '--'} kg'
              '${humidity != null ? '\nHumidity: ${humidity.toStringAsFixed(1)}%' : ''}',
            ),
          ),
        );
      }).toList(),
    );
  }

  //======================================================
  // BUILD
  //======================================================

  @override
  Widget build(BuildContext context) {
    final record = widget.record;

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
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 45,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Failed to load graph data',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _loadReadings,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  Text(
                    'Process #${record.processId}',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 5),

                  Text(
                    '${record.status} • '
                    '${_formatTime(record.startTime)} - '
                    '${_formatTime(record.endTime)}',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),

                  const SizedBox(height: 20),

                  _buildGraph(
                    title: 'Temperature History',
                    spots: _temperatureSpots(),
                    unit: 'Temperature (°C)',
                  ),

                  const SizedBox(height: 20),

                  _buildGraph(
                    title: 'Weight History',
                    spots: _weightSpots(),
                    unit: 'Weight (kg)',
                  ),

                  const SizedBox(height: 20),

                  const Text(
                    'Sensor Readings',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 10),

                  _buildReadingList(),
                ],
              ),
            ),
    );
  }
}
