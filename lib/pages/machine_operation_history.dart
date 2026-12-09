import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class MachineOperationHistory extends StatefulWidget {
  const MachineOperationHistory({super.key});
  @override
  State<MachineOperationHistory> createState() =>
      _MachineOperationHistoryState();
}

class _MachineOperationHistoryState extends State<MachineOperationHistory> {
  final _client = Supabase.instance.client;
  List<Map<String, dynamic>> _sessions = [];
  Map<String, dynamic>? _selected;
  List<Map<String, dynamic>> _events = [];
  List<Map<String, dynamic>> _overallEvents = [];
  Timer? _timer;
  bool _loading = false, _exporting = false;
  String? _error;
  int _visible = 10;
  int _visibleEvents = 50;
  String? _user;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || _loading || _exporting || _overallEvents.isNotEmpty)
        return;
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent == false ||
          !TickerMode.of(context))
        return;
      unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _openOverall() async {
    if (_loading || _exporting) return;
    final user = _client.auth.currentUser?.id;
    if (user == null || user != _user) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _all('machine_operation_timeline', user);
      if (!mounted || _client.auth.currentUser?.id != user) return;
      setState(() {
        _overallEvents = data;
      });
      if (data.isEmpty)
        setState(() {
          _error = 'No saved operations';
        });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _all(
    String table,
    String user, {
    int? session,
  }) async {
    final rows = <Map<String, dynamic>>[];
    var maxQuery = _client.from(table).select('id').eq('user_id', user);
    if (session != null) maxQuery = maxQuery.eq('session_id', session);
    final newest = await maxQuery
        .order('id', ascending: false)
        .limit(1)
        .maybeSingle();
    if (newest == null) return rows;
    final maxId = (newest['id'] as num).toInt();
    int? last;
    // Stable id keyset pagination (no default API row-limit truncation).
    while (true) {
      if (_client.auth.currentUser?.id != user)
        throw StateError('Account changed');
      var q = _client.from(table).select().eq('user_id', user).lte('id', maxId);
      if (session != null) q = q.eq('session_id', session);
      if (last != null) q = q.gt('id', last);
      final batch = await q.order('id', ascending: true).limit(500);
      if (batch.isEmpty) break;
      rows.addAll(List<Map<String, dynamic>>.from(batch));
      last = (batch.last['id'] as num).toInt();
    }
    return rows;
  }

  Future<void> _refresh() async {
    if (_loading || !mounted) return;
    final user = _client.auth.currentUser?.id;
    setState(() {
      _loading = true;
      _error = null;
      if (_user != user) {
        _sessions = [];
        _selected = null;
        _events = [];
        _overallEvents = [];
      }
      _user = user;
    });
    try {
      if (user == null) throw StateError('Sign in first');
      final sessions = await _all('machine_operation_summary', user);
      final selectedId = _selected?['id'];
      final matches = sessions.where((s) => s['id'] == selectedId);
      final selected = matches.isEmpty ? null : matches.first;
      final events = selected == null
          ? <Map<String, dynamic>>[]
          : await _all(
              'machine_operation_timeline',
              user,
              session: (selected['id'] as num).toInt(),
            );
      if (!mounted || _client.auth.currentUser?.id != user) return;
      setState(() {
        _sessions = sessions.reversed.toList();
        _selected = selected;
        _events = events;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(Map<String, dynamic> session) async {
    if (_loading) return;
    final user = _client.auth.currentUser?.id;
    if (user == null || user != _user) return;
    setState(() {
      _loading = true;
      _error = null;
      _selected = session;
      _events = [];
      _visibleEvents = 50;
    });
    try {
      final data = await _all(
        'machine_operation_timeline',
        user,
        session: (session['id'] as num).toInt(),
      );
      if (mounted && _client.auth.currentUser?.id == user)
        setState(() => _events = data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _date(dynamic v) =>
      DateTime.tryParse(v?.toString() ?? '')
          ?.toLocal()
          .toString()
          .split('.')
          .first ??
      '--';
  String _num(dynamic v) =>
      double.tryParse(v?.toString() ?? '')?.toStringAsFixed(2) ?? '--';
  String _duration(dynamic v) {
    final n = double.tryParse(v?.toString() ?? '');
    if (n == null || !n.isFinite) return '--';
    final sec = n.round();
    return '${sec ~/ 3600}h ${(sec % 3600) ~/ 60}m ${sec % 60}s';
  }

  String _cycleStatus(Map<String, dynamic> s) {
    if (s['ended_at'] != null && s['end_observed'] == true) {
      if (s['coverage_gap'] == true) {
        return 'Cycle Ended - Recording Gap';
      }
      if (s['start_observed'] != true) {
        return 'Cycle Ended - Start Unverified';
      }
      return 'Cycle Completed';
    }
    return 'End Not Observed - ${s['status'] ?? '--'}';
  }

  String _sessionLabel(Map<String, dynamic> s) {
    final hasExternal =
        s['external_initial_weight_grams'] != null &&
        s['external_final_weight_grams'] != null;

    return [
      'Process #${s['id']}',
      _cycleStatus(s),
      '${_date(s['started_at'])} to ${_date(s['ended_at'])}',
      'Machine duration: ${_duration(s['elapsed_seconds'])}',
      'Heating duration: ${_duration(s['heater_on_observed_seconds'])}',
      if (hasExternal) ...[
        'Initial fish weight: ${_num(s['external_initial_weight_grams'])} g',
        'Final fish weight: ${_num(s['external_final_weight_grams'])} g',
        'Weight loss: ${_num(s['external_weight_loss_grams'])} g',
        'Weight loss percentage: ${_num(s['external_weight_loss_percent'])}%',
        'Source: External fish measurements',
      ] else
        'External fish weights: Not available',
      'Recorded events: ${s['event_count'] ?? 0}',
      'Sensor samples: ${s['periodic_sample_count'] ?? 0}',
      if (s['coverage_gap'] == true) 'Note: Recording gap detected',
    ].join('\n');
  }

  String _csv(Object? v) => '"${(v?.toString() ?? '').replaceAll('"', '""')}"';
  Map<String, dynamic> _state(Map<String, dynamic> row) =>
      Map<String, dynamic>.from(row['state'] as Map? ?? {});
  String _changes(Map<String, dynamic> row) =>
      (row['changes'] as List? ?? []).join('; ');

  Future<void> _export({int? sessionId}) async {
    if (_exporting || _loading) return;
    final user = _client.auth.currentUser?.id;
    if (user == null || user != _user) return;
    setState(() => _exporting = true);
    try {
      final sessions = await _all('machine_operation_summary', user);
      final sessionById = {for (final s in sessions) s['id']: s};
      final events = await _all(
        'machine_operation_timeline',
        user,
        session: sessionId,
      );
      if (events.isEmpty) throw StateError('No saved operations');
      final columns = [
        'session_id',
        'session_status',
        'session_start_utc',
        'session_end_utc',
        'total_elapsed_seconds',
        'coverage_gap',
        'start_observed',
        'end_observed',
        'initial_temperature_c',
        'initial_weight_g',
        'last_valid_temperature_c',
        'last_valid_temperature_at',
        'last_valid_weight_g',
        'last_valid_weight_at',
        'raw_snapshot_weight_change_g_NOT_FISH_LOSS',
        'confirmed_initial_weight_g',
        'confirmed_initial_at_utc',
        'confirmed_initial_temp_c',
        'confirmed_final_weight_g',
        'confirmed_final_at_utc',
        'confirmed_final_temp_c',
        'confirmed_weight_loss_g',
        'confirmed_weight_loss_pct',
        'fish_observation_seconds',
        'measurement_status',
        'periodic_sample_count',
        'session_start_local',
        'session_end_local',
        'event_time_local',
        'fan_on_observed_seconds',
        'exhaust_on_observed_seconds',
        'heater_on_observed_seconds',
        'controller_on_observed_seconds',
        'event_id',
        'event_time_utc',
        'event_type',
        'changes',
        'seconds_since_previous',
        'observed_interval_seconds',
        'gap_before',
        'temperature_c',
        'weight_g',
        'weight_status',
        'machine_on',
        'fan_on',
        'exhaust_on',
        'heater_on',
        'controller_on',
        'normal_cooling',
        'safety_cooling',
        'automatic_active',
        'heater_fault',
        'external_initial_weight_g',
        'external_final_weight_g',
        'external_weight_loss_g',
        'external_weight_loss_percent',
        'external_weight_source',
        'external_weight_entered_at_utc',
      ];
      final csv = StringBuffer()..writeln(columns.map(_csv).join(','));
      for (final e in events) {
        final s = sessionById[e['session_id']];
        if (s == null) continue;
        final st = _state(e);
        final values = [
          s['id'],
          s['status'],
          s['started_at'],
          s['ended_at'],
          s['elapsed_seconds'],
          s['coverage_gap'],
          s['start_observed'],
          s['end_observed'],
          s['initial_temperature'],
          s['initial_weight_grams'],
          s['final_temperature'],
          s['final_temperature_at'],
          s['final_weight_grams'],
          s['final_weight_at'],
          s['observed_weight_change_grams'],
          s['confirmed_initial_weight_grams'],
          s['confirmed_initial_weight_at'],
          s['confirmed_initial_temperature'],
          s['confirmed_final_weight_grams'],
          s['confirmed_final_weight_at'],
          s['confirmed_final_temperature'],
          s['confirmed_weight_loss_grams'],
          s['confirmed_weight_loss_percent'],
          s['fish_observation_seconds'],
          s['measurement_status'],
          s['periodic_sample_count'],
          _date(s['started_at']),
          _date(s['ended_at']),
          _date(e['observed_at']),
          s['fan_on_observed_seconds'],
          s['exhaust_on_observed_seconds'],
          s['heater_on_observed_seconds'],
          s['controller_on_observed_seconds'],
          e['id'],
          e['observed_at'],
          e['event_type'],
          _changes(e),
          e['seconds_since_previous'],
          e['observed_interval_seconds'],
          e['gap_before'],
          e['temperature'],
          e['weight_grams'],
          e['weight_status'],
          st['systemRunning'],
          st['fanRunning'],
          st['exhaustRunning'],
          st['heaterRunning'],
          st['c100ControllerPower'],
          st['normalCoolingActive'],
          st['safetyCoolingActive'],
          st['automaticProcessActive'],
          st['heaterFault'],
          s['external_initial_weight_grams'],
          s['external_final_weight_grams'],
          s['external_weight_loss_grams'],
          s['external_weight_loss_percent'],
          s['external_weight_source'],
          s['external_weight_entered_at'],
        ];
        csv.writeln(values.map(_csv).join(','));
      }
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/tinapa_machine_operations_${sessionId ?? 'all'}_${DateTime.now().millisecondsSinceEpoch}.csv',
      );
      await file.writeAsString(csv.toString(), flush: true);
      if (!mounted || _client.auth.currentUser?.id != user) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'TINAPA operation history (observed timestamps)',
        ),
      );
      debugPrint('MACHINE OPERATION CSV READY: ${events.length} events');
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Export failed: $e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _graph(
    String key,
    String label,
    Color color, {
    List<Map<String, dynamic>>? data,
  }) {
    final source = List<Map<String, dynamic>>.from(data ?? _events);
    if (source.isEmpty) return const SizedBox.shrink();
    source.sort(
      (a, b) =>
          DateTime.parse(a['observed_at'].toString())
              .compareTo(DateTime.parse(b['observed_at'].toString())),
    );
    final start = DateTime.tryParse(source.first['observed_at'].toString());
    if (start == null) return const SizedBox.shrink();
    final spots = <FlSpot>[];
    dynamic previousSession;
    for (final e in source) {
      if (previousSession != null &&
          previousSession != e['session_id'] &&
          spots.isNotEmpty)
        spots.add(FlSpot.nullSpot);
      previousSession = e['session_id'];
      final t = DateTime.tryParse(e['observed_at'].toString());
      final v = double.tryParse(e[key]?.toString() ?? '');
      if (e['gap_before'] == true && spots.isNotEmpty)
        spots.add(FlSpot.nullSpot);
      if (t != null && v != null && v.isFinite) {
        spots.add(FlSpot(t.difference(start).inMilliseconds / 1000, v));
      } else if (spots.isNotEmpty) {
        spots.add(FlSpot.nullSpot);
      }
    }
    if (spots.where((p) => p.x.isFinite && p.y.isFinite).length < 2)
      return Text('$label: fewer than two valid measurements');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 8),
        SizedBox(
          height: 140,
          child: LineChart(
            LineChartData(
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  color: color,
                  isCurved: false,
                  dotData: const FlDotData(show: true),
                ),
              ],
            ),
          ),
        ),
        const Text(
          'X: seconds since first event; event and 30-second session samples; breaks indicate missing data or separate sessions.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final last = _sessions.where((s) => s['final_weight_grams'] != null);
    final lastFish = _sessions.where(
      (s) =>
          s['external_final_weight_grams'] != null ||
          s['confirmed_final_weight_grams'] != null,
    );
    final externalPairs = _sessions
        .where(
          (s) =>
              s['external_initial_weight_grams'] != null &&
              s['external_final_weight_grams'] != null,
        )
        .length;
    final ended = _sessions.where((s) => s['ended_at'] != null).length;
    final ready = _sessions
        .where((s) => s['measurement_status'] == 'READY_FOR_REVIEW')
        .length;
    final selected = _selected;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Research Machine Trials',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: _loading ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh saved operations',
                ),
              ],
            ),
            const Text(
              'Research trial results with external fish measurements and original IoT operation records. Recording limitations are indicated separately.',
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.analytics),
                          const SizedBox(height: 8),
                          const Text('Machine Sessions'),
                          Text(
                            '${_sessions.length}',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.scale),
                          const SizedBox(height: 8),
                          const Text('Last Fish Weight'),
                          Text(
                            lastFish.isEmpty
                                ? '--'
                                : '${_num(lastFish.first['external_final_weight_grams'] ?? lastFish.first['confirmed_final_weight_grams'])} g',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Ended machine cycles: $ended'),
            Text('Original logger ready for review: $ready'),
            Text(
              'Sessions with recording gaps: ${_sessions.where((s) => s['coverage_gap'] == true).length}',
            ),
            Text('External fish weight pairs: $externalPairs'),
            Text(
              'Last fish weight: ${lastFish.isEmpty ? '--' : '${_num(lastFish.first['external_final_weight_grams'] ?? lastFish.first['confirmed_final_weight_grams'])} g'}',
            ),
            if (lastFish.isNotEmpty)
              Text(
                lastFish.first['external_final_weight_grams'] != null
                    ? 'Source: researcher-reported external measurement'
                    : 'Source: in-app confirmation',
              ),
            Text(
              'Last raw sensor weight: ${last.isEmpty ? '--' : '${_num(last.first['final_weight_grams'])} g'}',
            ),
            OutlinedButton.icon(
              onPressed: _loading || _exporting || _sessions.isEmpty
                  ? null
                  : () => _export(),
              icon: const Icon(Icons.download),
              label: Text(
                _exporting ? 'Exporting...' : 'Export Research Operation CSV',
              ),
            ),
            OutlinedButton.icon(
              onPressed: _loading || _exporting || _sessions.isEmpty
                  ? null
                  : _openOverall,
              icon: const Icon(Icons.show_chart),
              label: const Text('Overall Operation Data Graph'),
            ),
            if (_overallEvents.isNotEmpty) ...[
              const Divider(),
              Row(
                children: [
                  const Expanded(child: Text('Overall Operation Data Graph')),
                  IconButton(
                    onPressed: () => setState(() => _overallEvents = []),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              _graph(
                'temperature',
                'All session temperatures (C)',
                Colors.orange,
                data: _overallEvents,
              ),
              _graph(
                'weight_grams',
                'All original ESP32 weight readings (g)',
                Colors.green,
                data: _overallEvents,
              ),
            ],
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) Text('Load failed: $_error'),
            if (_sessions.isEmpty && !_loading)
              const Text('No machine sessions saved.'),
            ..._sessions
                .take(_visible)
                .map(
                  (s) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: OutlinedButton(
                      onPressed: _loading ? null : () => _open(s),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.all(16),
                        alignment: Alignment.centerLeft,
                        minimumSize: const Size(double.infinity, 48),
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(_sessionLabel(s)),
                      ),
                    ),
                  ),
                ),
            if (_sessions.length > _visible)
              TextButton(
                onPressed: () => setState(() => _visible += 10),
                child: const Text('Show older sessions'),
              ),
            if (selected != null) ...[
              const Divider(),
              Text(
                'Session #${selected['id']}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (selected['coverage_gap'] == true)
                const Text(
                  'Incomplete observation: actual event times or intervals may be missing.',
                ),
              Text(
                'Original logger measurement status: ${selected['measurement_status'] ?? '--'}',
              ),
              if (selected['external_initial_weight_grams'] != null &&
                  selected['external_final_weight_grams'] != null) ...[
                const Text(
                  'Fish weights (external measurements)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  'Initial fish weight: ${_num(selected['external_initial_weight_grams'])} g',
                ),
                Text(
                  'Final cooked fish weight: ${_num(selected['external_final_weight_grams'])} g',
                ),
                Text(
                  'Weight loss: ${_num(selected['external_weight_loss_grams'])} g (${_num(selected['external_weight_loss_percent'])}%)',
                ),
                const Text(
                  'Source: researcher-reported measurements before chamber loading and after cooking; exact measurement times not supplied. Original sensor data below are retained.',
                ),
              ],
              Text(
                'Original in-app confirmed initial weight: ${_num(selected['confirmed_initial_weight_grams'])} g at ${_date(selected['confirmed_initial_weight_at'])}',
              ),
              Text(
                'Original in-app confirmed final weight: ${_num(selected['confirmed_final_weight_grams'])} g at ${_date(selected['confirmed_final_weight_at'])}',
              ),
              Text(
                'Original in-app confirmed weight change: ${_num(selected['confirmed_weight_loss_grams'])} g (${_num(selected['confirmed_weight_loss_percent'])}%)',
              ),
              Text(
                'Fish measurement interval: ${_duration(selected['fish_observation_seconds'])}',
              ),
              Text(
                'Periodic samples: ${selected['periodic_sample_count'] ?? 0}',
              ),
              Text(
                'Raw machine-start weight (not initial fish weight): ${_num(selected['initial_weight_grams'])} g',
              ),
              OutlinedButton.icon(
                onPressed: _loading || _exporting
                    ? null
                    : () => _export(sessionId: (selected['id'] as num).toInt()),
                icon: const Icon(Icons.download),
                label: const Text('Export This Process CSV'),
              ),
              Text(
                'Last valid weight: ${_num(selected['final_weight_grams'])} g at ${_date(selected['final_weight_at'])}',
              ),
              Text(
                'Fan ON: ${_duration(selected['fan_on_observed_seconds'])} (observed)',
              ),
              Text(
                'Exhaust ON: ${_duration(selected['exhaust_on_observed_seconds'])} (observed)',
              ),
              Text(
                'Heater ON: ${_duration(selected['heater_on_observed_seconds'])} (observed)',
              ),
              Text(
                'C100 ON: ${_duration(selected['controller_on_observed_seconds'])} (observed)',
              ),
              _graph('temperature', 'Temperature (C)', Colors.orange),
              _graph(
                'weight_grams',
                'Original ESP32 weight readings (g)',
                Colors.green,
              ),
              const Divider(),
              const Text(
                'Operation timeline',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              ..._events
                  .take(_visibleEvents)
                  .map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '${_date(e['observed_at'])} | ${e['event_type']}\n${_changes(e)}\n${_num(e['temperature'])} C | ${_num(e['weight_grams'])} g | interval: ${_duration(e['observed_interval_seconds'])}${e['gap_before'] == true ? ' | GAP' : ''}',
                      ),
                    ),
                  ),
              if (_events.length > _visibleEvents)
                TextButton(
                  onPressed: () => setState(() => _visibleEvents += 50),
                  child: const Text('Show more timeline entries'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
