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

  Future<void> _loadReadings() async {
    try {
      final data = await _supabaseService.fetchSensorReadings(
        widget.record.processId,
      );

      if (!mounted) return;

      setState(() {
        readings = data;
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

  List<FlSpot> _temperatureSpots() {
    return readings.asMap().entries.map((entry) {
      final index = entry.key;
      final temperature = (entry.value['temperature'] as num).toDouble();

      return FlSpot(index.toDouble(), temperature);
    }).toList();
  }

  List<FlSpot> _weightSpots() {
    return readings.asMap().entries.map((entry) {
      final index = entry.key;
      final weight = (entry.value['weight'] as num).toDouble();

      return FlSpot(index.toDouble(), weight);
    }).toList();
  }

  String _formatTime(String value) {
    final date = DateTime.parse(value).toLocal();

    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final second = date.second.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute:$second $period';
  }

  Widget _buildGraph({
    required String title,
    required List<FlSpot> spots,
    required String unit,
  }) {
    if (spots.isEmpty) {
      return Container(
        height: 300,
        alignment: Alignment.center,
        child: const Text('No sensor data available.'),
      );
    }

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
            unit,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Process Graph')),

      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(
              child: Text(
                'Failed to load graph data:\n$error',
                textAlign: TextAlign.center,
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  Text(
                    'Process #${widget.record.processId}',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 5),

                  Text(
                    '${widget.record.status} • '
                    '${_formatTime(widget.record.startTime.toIso8601String())} - '
                    '${_formatTime(widget.record.endTime.toIso8601String())}',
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

                  ...readings.map(
                    (reading) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.access_time),

                        title: Text(
                          _formatTime(reading['created_at'].toString()),
                        ),

                        subtitle: Text(
                          'Temperature: '
                          '${(reading['temperature'] as num).toStringAsFixed(1)}°C\n'
                          'Weight: '
                          '${(reading['weight'] as num).toStringAsFixed(2)} kg',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
