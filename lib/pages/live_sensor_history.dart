import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LiveSensorHistory extends StatefulWidget {
  const LiveSensorHistory({super.key});

  @override
  State<LiveSensorHistory> createState() => _LiveSensorHistoryState();
}

class _LiveSensorHistoryState extends State<LiveSensorHistory> {
  final _client = Supabase.instance.client;

  static const int _pageSize = 30;

  List<Map<String, dynamic>> _rows = [];

  Timer? _timer;
  String? _error;
  String? _loadedUserId;

  bool _loading = false;
  bool _olderPage = false;
  bool _hasMore = false;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();

    unawaited(_load());

    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _olderPage || _loading) return;

      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }

      if (ModalRoute.of(context)?.isCurrent == false ||
          !TickerMode.of(context)) {
        return;
      }

      unawaited(_load());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({int? beforeId}) async {
    if (!mounted || _loading) return;

    final userId = _client.auth.currentUser?.id;

    setState(() {
      _loading = true;
      _error = null;

      if (_loadedUserId != userId) {
        _rows = [];
        _olderPage = false;
        _hasMore = false;
        _loadedUserId = userId;
      }
    });

    try {
      if (userId == null) {
        throw StateError('Please sign in first.');
      }

      var query = _client
          .from('live_sensor_readings')
          .select(
            'id, temperature, weight_grams, '
            'weight_status, recorded_at',
          )
          .eq('user_id', userId);

      if (beforeId != null) {
        query = query.lt('id', beforeId);
      }

      final response = await query
          .order('id', ascending: false)
          .limit(_pageSize);

      final data = List<Map<String, dynamic>>.from(response);

      if (!mounted) return;

      if (_client.auth.currentUser?.id != userId) {
        setState(() {
          _rows = [];
          _hasMore = false;
        });
        return;
      }

      setState(() {
        if (beforeId != null && data.isEmpty) {
          _hasMore = false;
        } else {
          _rows = data;
          _olderPage = beforeId != null;
          _hasMore = data.length == _pageSize;
        }
      });

      debugPrint(
        'SUPABASE LIVE HISTORY SUCCESS: '
        'Readings=${data.length}',
      );
    } catch (e) {
      debugPrint('SUPABASE LIVE HISTORY ERROR: $e');

      if (mounted) {
        setState(() {
          _error = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  double? _number(dynamic value) {
    final n = double.tryParse(value.toString());

    return n != null && n.isFinite ? n : null;
  }

  String _format(dynamic value, int digits) {
    return _number(value)?.toStringAsFixed(digits) ?? '--';
  }

  DateTime? _timestamp(Map<String, dynamic> row) {
    return DateTime.tryParse(row['recorded_at'].toString())?.toLocal();
  }

  String _date(Map<String, dynamic> row) {
    final time = _timestamp(row);

    if (time == null) return '--';

    return time.toString().split('.').first;
  }

  Widget _metric(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 8),
            Text(label),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _graph(String title, String key, Color color) {
    final samples = <MapEntry<DateTime, double>>[];

    for (final row in _rows) {
      final time = _timestamp(row);
      final value = _number(row[key]);

      if (time != null && value != null) {
        samples.add(MapEntry(time, value));
      }
    }

    samples.sort((a, b) => a.key.compareTo(b.key));

    if (samples.length < 2) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text('$title: Not enough readings yet.'),
      );
    }

    final start = samples.first.key;

    final spots = samples.map((sample) {
      return FlSpot(
        sample.key.difference(start).inMilliseconds / 1000.0,
        sample.value,
      );
    }).toList();

    final span = spots.last.x;

    final values = samples.map((s) => s.value).toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 8),
        Text(
          'Min: ${values.first.toStringAsFixed(2)}  '
          'Max: ${values.last.toStringAsFixed(2)}',
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 150,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: span > 0 ? span : 1.0,
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  color: color,
                  barWidth: 2.5,
                  isCurved: false,
                  dotData: const FlDotData(show: true),
                  belowBarData: BarAreaData(
                    show: true,
                    color: color.withValues(alpha: 0.08),
                  ),
                ),
              ],
            ),
          ),
        ),
        Text(
          'Time span: ${span.toStringAsFixed(0)} seconds',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _readingRow(Map<String, dynamic> row) {
    final stable = row['weight_status'] == 'STABLE';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_date(row), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_format(row['temperature'], 2)} °C',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Expanded(
                child: Text(
                  '${_format(row['weight_grams'], 2)} g',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                row['weight_status']?.toString() ?? '--',
                style: TextStyle(
                  color: stable ? Colors.green : Colors.orange,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const Divider(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final latest = _rows.isNotEmpty ? _rows.first : null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sensors),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Live Sensor History',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh latest readings',
                  onPressed: _loading ? null : () => _load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),

            Text(
              _olderPage
                  ? 'Older saved readings'
                  : 'Latest readings - refreshes every 5s',
            ),

            const SizedBox(height: 6),

            const Text(
              'Diagnostic readings from Supabase. '
              'Separate from official processing trials.',
            ),

            if (_loading && _rows.isEmpty) const LinearProgressIndicator(),

            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                'Loading failed: $_error',
                style: const TextStyle(color: Colors.red),
              ),
            ],

            if (!_loading && _rows.isEmpty && _error == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No saved sensor readings.'),
              ),

            if (latest != null) ...[
              const SizedBox(height: 16),

              Row(
                children: [
                  _metric(
                    'Temperature',
                    '${_format(latest['temperature'], 2)} °C',
                    Icons.thermostat,
                    Colors.orange,
                  ),
                  const SizedBox(width: 10),
                  _metric(
                    'Fish Weight',
                    '${_format(latest['weight_grams'], 2)} g',
                    Icons.scale,
                    Colors.green,
                  ),
                ],
              ),

              const SizedBox(height: 8),
              Text('Recorded: ${_date(latest)}'),

              _graph('Temperature Graph (°C)', 'temperature', Colors.orange),

              _graph('Weight Graph (g)', 'weight_grams', Colors.green),

              const SizedBox(height: 20),

              Text(
                'Saved Readings (${_rows.length})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 8),

              ..._rows.take(_showAll ? _rows.length : 5).map(_readingRow),

              if (_rows.length > 5)
                TextButton(
                  onPressed: () {
                    setState(() {
                      _showAll = !_showAll;
                    });
                  },
                  child: Text(
                    _showAll
                        ? 'Show fewer readings'
                        : 'Show all ${_rows.length} readings',
                  ),
                ),

              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Latest'),
                  ),

                  OutlinedButton.icon(
                    onPressed: _loading || !_hasMore
                        ? null
                        : () => _load(
                            beforeId: (_rows.last['id'] as num).toInt(),
                          ),
                    icon: const Icon(Icons.history),
                    label: const Text('Older Readings'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
