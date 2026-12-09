import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseService {
  final SupabaseClient _client = Supabase.instance.client;

  //============================================================
  // PROCESS CONFIGURATION
  //============================================================

  static const int defaultDryingDuration = 900;
  static const int minimumDryingDuration = 1;
  static const int maximumDryingDuration = 18000;

  //============================================================
  // CURRENT USER
  //============================================================

  String get _currentUserId {
    final user = _client.auth.currentUser;

    if (user == null) {
      throw Exception('No logged-in user.');
    }

    return user.id;
  }

  //============================================================
  // TIMESTAMP HELPER
  //============================================================

  String _toUtcString(DateTime dateTime) {
    return dateTime.toUtc().toIso8601String();
  }

  //============================================================
  // PROCESS ID VALIDATION
  //============================================================

  void _validateProcessId(int processId) {
    if (processId <= 0) {
      throw Exception('Invalid process ID.');
    }
  }

  //============================================================
  // TEMPERATURE VALIDATION
  //============================================================

  bool _validTemperature(double temperature) {
    return temperature.isFinite && temperature >= 0 && temperature <= 1023.75;
  }

  //============================================================
  // WEIGHT VALIDATION
  //============================================================

  bool _validWeight(double weight) {
    return weight.isFinite && weight >= 0;
  }

  //============================================================
  // CREATE PROCESS
  //============================================================

  Future<void> saveLiveDiagnostic({
    required double temperature,
    required double weightGrams,
    required String weightStatus,
  }) async {
    await _client.from('live_sensor_readings').insert({
      'user_id': _currentUserId,
      'temperature': temperature,
      'weight_grams': weightGrams,
      'weight_status': weightStatus,
    });

    debugPrint(
      'SUPABASE LIVE SAVED: '
      'Temperature=$temperature C, '
      'Weight=$weightGrams g',
    );
  }

  Future<int> createProcess({
    required DateTime startTime,
    required double targetTemperature,
    required double initialWeight,
    required int duration,
    required String mode,
    int dryingDurationSeconds = defaultDryingDuration,
  }) async {
    try {
      final userId = _currentUserId;

      //========================================================
      // VALIDATE PROCESS MODE
      //========================================================

      if (mode != 'Automatic' && mode != 'Manual') {
        throw Exception('Invalid process mode.');
      }

      //========================================================
      // VALIDATE PROCESS CONFIGURATION
      //========================================================

      if (!targetTemperature.isFinite ||
          targetTemperature <= 0 ||
          targetTemperature >= 110 ||
          !initialWeight.isFinite ||
          initialWeight <= 0 ||
          duration < 0) {
        throw Exception('Invalid process configuration.');
      }

      //========================================================
      // VALIDATE AUTOMATIC DRYING DURATION
      //========================================================

      if (mode == 'Automatic' &&
          (dryingDurationSeconds < minimumDryingDuration ||
              dryingDurationSeconds > maximumDryingDuration)) {
        throw Exception('Invalid automatic drying duration.');
      }

      // Manual mode does not use the automatic drying timer.

      final savedDryingDuration = mode == 'Automatic'
          ? dryingDurationSeconds
          : 0;

      final utcStartTime = _toUtcString(startTime);

      //========================================================
      // INSERT PROCESS RECORD
      //========================================================

      final response = await _client
          .from('processes')
          .insert({
            'user_id': userId,
            'start_time': utcStartTime,
            'target_temperature': targetTemperature,
            'initial_weight': initialWeight,
            'duration': duration,
            'drying_duration_seconds': savedDryingDuration,
            'mode': mode,
            'status': 'RUNNING',
          })
          .select('id')
          .single();

      final createdId = (response['id'] as num).toInt();

      debugPrint(
        'SUPABASE CREATE PROCESS SUCCESS: '
        'User=$userId, '
        'ID=$createdId, '
        'StartUTC=$utcStartTime, '
        'Mode=$mode, '
        'Drying=$savedDryingDuration seconds, '
        'InitialWeight=$initialWeight kg',
      );

      return createdId;
    } catch (e) {
      debugPrint('SUPABASE CREATE PROCESS ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FETCH PROCESS HISTORY
  //============================================================

  Future<List<Map<String, dynamic>>> _fetchGraphPages(
    Future<List<Map<String, dynamic>>> Function(int, int) load,
  ) async {
    const pageSize = 500;
    final rows = <Map<String, dynamic>>[];
    var offset = 0;

    while (true) {
      final batch = await load(offset, offset + pageSize - 1);

      if (batch.isEmpty) break;

      rows.addAll(batch);
      offset += batch.length;
    }

    return rows;
  }

  Future<List<Map<String, dynamic>>> fetchProcessHistory() async {
    try {
      final userId = _currentUserId;

      final response = await _fetchGraphPages((from, to) async {
        return await _client
            .from('processes')
            .select(
              'id, '
              'user_id, '
              'start_time, '
              'stop_time, '
              'target_temperature, '
              'initial_weight, '
              'final_temperature, '
              'final_weight, '
              'weight_loss, '
              'duration, '
              'drying_duration_seconds, '
              'mode, '
              'status',
            )
            .eq('user_id', userId)
            .neq('status', 'RUNNING')
            .order('start_time', ascending: false)
            .order('id', ascending: true)
            .range(from, to);
      });

      debugPrint(
        'SUPABASE HISTORY SUCCESS: '
        'User=$userId, '
        'Records=${response.length}',
      );

      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      debugPrint('SUPABASE HISTORY ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FETCH ACTIVE PROCESS
  //============================================================

  // Available for future process-session recovery.
  // MachineState must explicitly call this function
  // before reconnecting a process to an existing database ID.

  Future<Map<String, dynamic>?> fetchActiveProcess() async {
    try {
      final userId = _currentUserId;

      final response = await _client
          .from('processes')
          .select(
            'id, '
            'user_id, '
            'start_time, '
            'target_temperature, '
            'initial_weight, '
            'duration, '
            'drying_duration_seconds, '
            'mode, '
            'status',
          )
          .eq('user_id', userId)
          .eq('status', 'RUNNING')
          .order('start_time', ascending: false)
          .limit(1)
          .maybeSingle();

      if (response == null) {
        return null;
      }

      return Map<String, dynamic>.from(response);
    } catch (e) {
      debugPrint('SUPABASE ACTIVE PROCESS ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // ADD SENSOR READING
  //============================================================

  // Temperature: degrees Celsius.
  // Weight: kilograms.
  //
  // MachineState converts the ESP32 grams into kilograms.
  // Missing sensor values are stored as null.

  Future<void> addSensorReading({
    required int processId,
    required double? temperature,
    required double? weight,
    DateTime? recordedAt,
  }) async {
    try {
      final userId = _currentUserId;

      _validateProcessId(processId);

      if (temperature == null && weight == null) {
        throw Exception('At least one sensor reading is required.');
      }

      //========================================================
      // VALIDATE SENSOR DATA
      //========================================================

      if (temperature != null && !_validTemperature(temperature)) {
        throw Exception('Invalid chamber temperature.');
      }

      if (weight != null && !weight.isFinite) {
        throw Exception('Invalid fish weight.');
      }

      final timestamp = _toUtcString(recordedAt ?? DateTime.now());

      //========================================================
      // SAVE MAX6675 AND HX711 DATA ONLY
      //========================================================

      await _client.from('sensor_readings').insert({
        'user_id': userId,
        'process_id': processId,
        'temperature': temperature,
        'weight': weight,
        'recorded_at': timestamp,
      });

      debugPrint(
        'SUPABASE SENSOR SAVED: '
        'User=$userId, '
        'Process=$processId, '
        'Temperature=${temperature?.toStringAsFixed(2) ?? 'null'} C, '
        'Weight=${weight?.toStringAsFixed(3) ?? 'null'} kg, '
        'RecordedAt=$timestamp',
      );
    } catch (e) {
      debugPrint('SUPABASE SENSOR ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FETCH SENSOR READINGS
  //============================================================

  // Retained for Process Graph and History Page.
  // Only temperature and weight are retrieved.

  Future<List<Map<String, dynamic>>> fetchSensorReadings(int processId) async {
    try {
      final userId = _currentUserId;

      _validateProcessId(processId);

      final response = await _fetchGraphPages((from, to) async {
        return await _client
            .from('sensor_readings')
            .select(
              'temperature, '
              'weight, '
              'recorded_at, '
              'created_at',
            )
            .eq('user_id', userId)
            .eq('process_id', processId)
            .order('recorded_at', ascending: true)
            .order('id', ascending: true)
            .range(from, to);
      });

      debugPrint(
        'SUPABASE SENSOR HISTORY SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'Readings=${response.length}',
      );

      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      debugPrint('SUPABASE SENSOR HISTORY ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FETCH SENSOR READINGS FOR ONE PROCESS RUN
  //============================================================

  Future<List<Map<String, dynamic>>> fetchSensorReadingsForProcessRange({
    required int processId,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    try {
      final userId = _currentUserId;

      _validateProcessId(processId);

      if (endTime.isBefore(startTime)) {
        throw Exception('Invalid process time range.');
      }

      final utcStartTime = startTime.toUtc();

      // Retain the existing two-second allowance
      // for sensor recording timestamps.

      final utcEndTime = endTime.toUtc().add(const Duration(seconds: 2));

      final response = await _fetchGraphPages((from, to) async {
        return await _client
            .from('sensor_readings')
            .select(
              'process_id, '
              'temperature, '
              'weight, '
              'recorded_at, '
              'created_at',
            )
            .eq('user_id', userId)
            .eq('process_id', processId)
            .gte('recorded_at', _toUtcString(utcStartTime))
            .lte('recorded_at', _toUtcString(utcEndTime))
            .order('recorded_at', ascending: true)
            .order('id', ascending: true)
            .range(from, to);
      });

      debugPrint(
        'SUPABASE SENSOR RANGE SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'StartUTC=$utcStartTime, '
        'EndUTC=$utcEndTime, '
        'Readings=${response.length}',
      );

      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      debugPrint('SUPABASE SENSOR RANGE ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FETCH ALL SENSOR READINGS FOR A USER
  //============================================================

  Future<List<Map<String, dynamic>>> fetchAllSensorReadings({
    DateTime? startTime,
    DateTime? endTime,
  }) async {
    try {
      final userId = _currentUserId;

      if (startTime != null && endTime != null && endTime.isBefore(startTime)) {
        throw Exception('Invalid sensor date range.');
      }

      var query = _client
          .from('sensor_readings')
          .select(
            'process_id, '
            'temperature, '
            'weight, '
            'recorded_at, '
            'created_at',
          )
          .eq('user_id', userId);

      if (startTime != null) {
        query = query.gte('recorded_at', _toUtcString(startTime));
      }

      if (endTime != null) {
        query = query.lte('recorded_at', _toUtcString(endTime));
      }

      final response = await _fetchGraphPages((from, to) async {
        return await query
            .order('recorded_at', ascending: true)
            .order('id', ascending: true)
            .range(from, to);
      });

      debugPrint(
        'SUPABASE ALL SENSOR READINGS: '
        'User=$userId, '
        'Readings=${response.length}',
      );

      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      debugPrint('SUPABASE ALL SENSOR READINGS ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FINISH PROCESS
  //============================================================

  Future<void> finishProcess({
    required int processId,
    required DateTime stopTime,
    required double finalTemperature,
    required double finalWeight,
    required double weightLoss,
    required int duration,
    required String status,
  }) async {
    try {
      final userId = _currentUserId;

      _validateProcessId(processId);

      //========================================================
      // VALIDATE PROCESS COMPLETION STATUS
      //========================================================

      const allowedStatuses = {'COMPLETED', 'STOPPED', 'FAULT'};

      if (!allowedStatuses.contains(status)) {
        throw Exception('Invalid process completion status: $status');
      }

      //========================================================
      // VALIDATE FINAL SENSOR MEASUREMENTS
      //========================================================

      if (!_validTemperature(finalTemperature) ||
          !_validWeight(finalWeight) ||
          !_validWeight(weightLoss) ||
          duration < 0) {
        throw Exception('Invalid final process measurements.');
      }

      //========================================================
      // VERIFY PROCESS OWNERSHIP
      //========================================================

      final processRecord = await _client
          .from('processes')
          .select('id, start_time, initial_weight, status')
          .eq('user_id', userId)
          .eq('id', processId)
          .maybeSingle();

      if (processRecord == null) {
        throw Exception('Process record $processId was not found.');
      }

      //========================================================
      // VALIDATE STOP TIME
      //========================================================

      final startValue = processRecord['start_time'];

      if (startValue != null) {
        final startTime = DateTime.parse(startValue.toString()).toUtc();

        if (stopTime.toUtc().isBefore(startTime)) {
          throw Exception(
            'Process stop time cannot be earlier '
            'than its start time.',
          );
        }
      }

      //========================================================
      // VALIDATE WEIGHT LOSS
      //========================================================

      final initialValue = processRecord['initial_weight'];

      if (initialValue is num && initialValue.isFinite && initialValue >= 0) {
        if (weightLoss > initialValue + 0.001) {
          throw Exception('Weight loss cannot exceed initial weight.');
        }
      }

      //========================================================
      // UPDATE FINAL PROCESS RECORD
      //========================================================

      final utcStopTime = _toUtcString(stopTime);

      final response = await _client
          .from('processes')
          .update({
            'stop_time': utcStopTime,
            'final_temperature': finalTemperature,
            'final_weight': finalWeight,
            'weight_loss': weightLoss,
            'duration': duration,
            'status': status,
          })
          .eq('user_id', userId)
          .eq('id', processId)
          .select('id');

      if (response.isEmpty) {
        throw Exception('No process record was updated for ID $processId.');
      }

      debugPrint(
        'SUPABASE FINISH PROCESS SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'Status=$status, '
        'FinalTemperature=$finalTemperature C, '
        'FinalWeight=$finalWeight kg, '
        'WeightLoss=$weightLoss kg, '
        'Duration=$duration seconds, '
        'StopUTC=$utcStopTime',
      );
    } catch (e) {
      debugPrint('SUPABASE FINISH PROCESS ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // DELETE PROCESS - UPDATED
  //============================================================

  Future<void> deleteProcess(int processId) async {
    try {
      final userId = _currentUserId;

      _validateProcessId(processId);

      //========================================================
      // VERIFY PROCESS OWNERSHIP AND STATUS
      //========================================================

      final processRecord = await _client
          .from('processes')
          .select('id, status')
          .eq('user_id', userId)
          .eq('id', processId)
          .maybeSingle();

      //========================================================
      // HANDLE MISSING OR INACCESSIBLE PROCESS RECORD
      //========================================================

      // A process may still exist in the application's local
      // history even when it is no longer available in Supabase.
      //
      // Returning normally allows MachineState to remove the
      // stale local history entry and refresh the History Page.
      //
      // User ownership filters and RLS remain enforced.
      // A missing response does not prove that a database
      // record belonging to another user has been deleted.

      if (processRecord == null) {
        debugPrint(
          'SUPABASE DELETE SKIPPED: '
          'User=$userId, '
          'Process=$processId, '
          'Record is absent or inaccessible. '
          'Allowing local history cleanup.',
        );

        return;
      }

      //========================================================
      // PROTECT ACTIVE PROCESS
      //========================================================

      // Do not delete an active process.

      if (processRecord['status'] == 'RUNNING') {
        throw Exception('Cannot delete a running process.');
      }

      //========================================================
      // DELETE SENSOR READINGS FOR THIS PROCESS
      //========================================================

      final sensorResponse = await _client
          .from('sensor_readings')
          .delete()
          .eq('user_id', userId)
          .eq('process_id', processId)
          .select('id');

      debugPrint(
        'SUPABASE DELETE SENSOR SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'Deleted=${sensorResponse.length}',
      );

      //========================================================
      // DELETE PROCESS RECORD
      //========================================================

      final processResponse = await _client
          .from('processes')
          .delete()
          .eq('user_id', userId)
          .eq('id', processId)
          .neq('status', 'RUNNING')
          .select('id');

      if (processResponse.isEmpty) {
        throw Exception('No process record was deleted for ID $processId.');
      }

      debugPrint(
        'SUPABASE DELETE PROCESS SUCCESS: '
        'User=$userId, '
        'Process=$processId',
      );
    } catch (e) {
      debugPrint('SUPABASE DELETE PROCESS ERROR: $e');

      rethrow;
    }
  }

  //============================================================
  // CHECK SUPABASE CONNECTION
  //============================================================

  Future<bool> checkConnection() async {
    try {
      final userId = _currentUserId;

      await _client
          .from('processes')
          .select('id')
          .eq('user_id', userId)
          .limit(1)
          .timeout(const Duration(seconds: 5));

      debugPrint('SUPABASE CONNECTION: CONNECTED');

      return true;
    } catch (e) {
      debugPrint('SUPABASE CONNECTION ERROR: $e');

      return false;
    }
  }
}
