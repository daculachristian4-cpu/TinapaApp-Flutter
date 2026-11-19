import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseService {
  final SupabaseClient _client = Supabase.instance.client;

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
  // CREATE PROCESS
  //============================================================

  Future<int> createProcess({
    required DateTime startTime,
    required double targetTemperature,
    required double initialWeight,
    required int duration,
    required String mode,
    int dryingDurationSeconds = 300,
    int smokingDurationSeconds = 300,
  }) async {
    try {
      final userId = _currentUserId;

      if (!targetTemperature.isFinite ||
          !initialWeight.isFinite ||
          initialWeight <= 0 ||
          duration < 0 ||
          dryingDurationSeconds < 0 ||
          smokingDurationSeconds < 0) {
        throw Exception('Invalid process configuration.');
      }

      if (mode != 'Automatic' && mode != 'Manual') {
        throw Exception('Invalid process mode.');
      }

      final utcStartTime = _toUtcString(startTime);

      final response = await _client
          .from('processes')
          .insert({
            'user_id': userId,
            'start_time': utcStartTime,
            'target_temperature': targetTemperature,
            'initial_weight': initialWeight,
            'duration': duration,
            'drying_duration_seconds': dryingDurationSeconds,
            'smoking_duration_seconds': smokingDurationSeconds,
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
        'Drying=$dryingDurationSeconds, '
        'Smoking=$smokingDurationSeconds',
      );

      return createdId;
    } catch (e) {
      debugPrint('SUPABASE CREATE PROCESS ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // RECORD SMOKING START
  //============================================================

  Future<void> recordSmokingStart({
    required int processId,
    required DateTime smokingStartTime,
  }) async {
    try {
      final userId = _currentUserId;

      if (processId <= 0) {
        throw Exception('Invalid process ID.');
      }

      final utcSmokingStart = _toUtcString(smokingStartTime);

      final response = await _client
          .from('processes')
          .update({'smoking_start_time': utcSmokingStart})
          .eq('user_id', userId)
          .eq('id', processId)
          .select('id');

      if (response.isEmpty) {
        throw Exception(
          'Could not record smoking start for process $processId.',
        );
      }

      debugPrint(
        'SUPABASE SMOKING START SAVED: '
        'User=$userId, '
        'Process=$processId, '
        'StartUTC=$utcSmokingStart',
      );
    } catch (e) {
      debugPrint('SUPABASE SMOKING START ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // RECORD SMOKING END
  //============================================================

  Future<void> recordSmokingEnd({
    required int processId,
    required DateTime smokingEndTime,
    required int actualSmokingDurationSeconds,
  }) async {
    try {
      final userId = _currentUserId;

      if (processId <= 0) {
        throw Exception('Invalid process ID.');
      }

      if (actualSmokingDurationSeconds < 0) {
        throw Exception('Invalid actual smoking duration.');
      }

      final utcSmokingEnd = _toUtcString(smokingEndTime);

      final response = await _client
          .from('processes')
          .update({
            'smoking_end_time': utcSmokingEnd,
            'actual_smoking_duration_seconds': actualSmokingDurationSeconds,
          })
          .eq('user_id', userId)
          .eq('id', processId)
          .select('id');

      if (response.isEmpty) {
        throw Exception('Could not record smoking end for process $processId.');
      }

      debugPrint(
        'SUPABASE SMOKING END SAVED: '
        'User=$userId, '
        'Process=$processId, '
        'EndUTC=$utcSmokingEnd, '
        'ActualDuration=$actualSmokingDurationSeconds seconds',
      );
    } catch (e) {
      debugPrint('SUPABASE SMOKING END ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FETCH PROCESS HISTORY
  //============================================================

  Future<List<Map<String, dynamic>>> fetchProcessHistory() async {
    try {
      final userId = _currentUserId;

      final response = await _client
          .from('processes')
          .select()
          .eq('user_id', userId)
          .neq('status', 'RUNNING')
          .order('start_time', ascending: false);

      debugPrint(
        'SUPABASE HISTORY RESPONSE: '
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
  // ADD SENSOR READING
  //============================================================

  Future<void> addSensorReading({
    required int processId,
    required double temperature,
    required double weight,
    double? humidity,
    DateTime? recordedAt,
  }) async {
    try {
      final userId = _currentUserId;

      if (processId <= 0) {
        throw Exception('Invalid process ID.');
      }

      if (!temperature.isFinite || !weight.isFinite) {
        throw Exception('Invalid sensor reading.');
      }

      if (weight < 0) {
        throw Exception('Weight cannot be negative.');
      }

      if (humidity != null && !humidity.isFinite) {
        throw Exception('Invalid humidity reading.');
      }

      final timestamp = _toUtcString(recordedAt ?? DateTime.now());

      final reading = <String, dynamic>{
        'user_id': userId,
        'process_id': processId,
        'temperature': temperature,
        'weight': weight,
        'recorded_at': timestamp,
      };

      if (humidity != null) {
        reading['humidity'] = humidity;
      }

      await _client.from('sensor_readings').insert(reading);

      debugPrint(
        'SUPABASE SENSOR SAVED: '
        'User=$userId, '
        'Process=$processId, '
        'Temperature=$temperature, '
        'Weight=$weight, '
        'Humidity=$humidity, '
        'RecordedAt=$timestamp',
      );
    } catch (e) {
      debugPrint('SUPABASE SENSOR ERROR: $e');
      rethrow;
    }
  }

  //============================================================
  // FETCH SENSOR READINGS
  // LEGACY FUNCTION - KEEP
  //============================================================

  Future<List<Map<String, dynamic>>> fetchSensorReadings(int processId) async {
    try {
      final userId = _currentUserId;

      if (processId <= 0) {
        throw Exception('Invalid process ID.');
      }

      final response = await _client
          .from('sensor_readings')
          .select('temperature, weight, humidity, recorded_at, created_at')
          .eq('user_id', userId)
          .eq('process_id', processId)
          .order('recorded_at', ascending: true);

      debugPrint(
        'SUPABASE SENSOR HISTORY: '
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

      if (processId <= 0) {
        throw Exception('Invalid process ID.');
      }

      if (endTime.isBefore(startTime)) {
        throw Exception('Invalid process time range.');
      }

      final utcStartTime = startTime.toUtc();

      final utcEndTime = endTime.toUtc().add(const Duration(seconds: 2));

      final response = await _client
          .from('sensor_readings')
          .select(
            'process_id, temperature, weight, humidity, recorded_at, created_at',
          )
          .eq('user_id', userId)
          .eq('process_id', processId)
          .gte('recorded_at', _toUtcString(utcStartTime))
          .lte('recorded_at', _toUtcString(utcEndTime))
          .order('recorded_at', ascending: true);

      debugPrint(
        'SUPABASE SENSOR RANGE: '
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
  // DELETE PROCESS
  //============================================================

  Future<void> deleteProcess(int processId) async {
    try {
      final userId = _currentUserId;

      if (processId <= 0) {
        throw Exception('Invalid process ID.');
      }

      final processRecord = await _client
          .from('processes')
          .select('id, start_time, stop_time')
          .eq('user_id', userId)
          .eq('id', processId)
          .maybeSingle();

      if (processRecord == null) {
        throw Exception('Process record $processId was not found.');
      }

      final startValue = processRecord['start_time'];

      if (startValue == null) {
        throw Exception(
          'Process start time is missing. '
          'Cannot safely delete sensor readings.',
        );
      }

      final startTime = DateTime.parse(startValue.toString()).toUtc();

      final stopValue = processRecord['stop_time'];

      final endTime = stopValue != null
          ? DateTime.parse(stopValue.toString())
                .toUtc()
                .add(const Duration(seconds: 2))
          : DateTime.now().toUtc().add(const Duration(seconds: 2));

      final sensorResponse = await _client
          .from('sensor_readings')
          .delete()
          .eq('user_id', userId)
          .eq('process_id', processId)
          .gte('recorded_at', _toUtcString(startTime))
          .lte('recorded_at', _toUtcString(endTime))
          .select('id');

      debugPrint(
        'SUPABASE DELETE SENSOR SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'Deleted=${sensorResponse.length}',
      );

      final processResponse = await _client
          .from('processes')
          .delete()
          .eq('user_id', userId)
          .eq('id', processId)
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

      if (processId <= 0) {
        throw Exception('Invalid process ID.');
      }

      const allowedStatuses = {'COMPLETED', 'STOPPED', 'FAULT'};

      if (!allowedStatuses.contains(status)) {
        throw Exception('Invalid process completion status: $status');
      }

      if (!finalTemperature.isFinite ||
          !finalWeight.isFinite ||
          !weightLoss.isFinite ||
          finalWeight < 0 ||
          weightLoss < 0 ||
          duration < 0) {
        throw Exception('Invalid final process measurements.');
      }

      final utcStopTime = stopTime.toUtc();

      final response = await _client
          .from('processes')
          .update({
            'stop_time': _toUtcString(utcStopTime),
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
        'StopUTC=${_toUtcString(utcStopTime)}',
      );
    } catch (e) {
      debugPrint('SUPABASE FINISH PROCESS ERROR: $e');
      rethrow;
    }
  }
}
