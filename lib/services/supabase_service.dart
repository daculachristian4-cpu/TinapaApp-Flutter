import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseService {
  final SupabaseClient _client = Supabase.instance.client;

  // ============================================================
  // CURRENT USER
  // ============================================================

  String get _currentUserId {
    final user = _client.auth.currentUser;

    if (user == null) {
      throw Exception('No logged-in user.');
    }

    return user.id;
  }

  // ============================================================
  // CREATE PROCESS
  // ============================================================

  Future<int> createProcess({
    required DateTime startTime,
    required double targetTemperature,
    required double initialWeight,
    required int duration,
    required String mode,
  }) async {
    try {
      final userId = _currentUserId;

      // Get existing process IDs for THIS USER only.
      final existingResponse = await _client
          .from('processes')
          .select('id')
          .eq('user_id', userId)
          .order('id', ascending: true);

      final existingIds = existingResponse
          .map<int>((row) => row['id'] as int)
          .toSet();

      // Reuse the smallest available ID for THIS USER.
      int newProcessId = 1;

      while (existingIds.contains(newProcessId)) {
        newProcessId++;
      }

      final response = await _client
          .from('processes')
          .insert({
            'id': newProcessId,
            'user_id': userId,
            'start_time': startTime.toIso8601String(),
            'target_temperature': targetTemperature,
            'initial_weight': initialWeight,
            'duration': duration,
            'mode': mode,
            'status': 'RUNNING',
          })
          .select('id')
          .single();

      debugPrint(
        'SUPABASE CREATE PROCESS SUCCESS: '
        'User=$userId, '
        'ID=${response['id']}',
      );

      return response['id'] as int;
    } catch (e) {
      debugPrint('SUPABASE CREATE PROCESS ERROR: $e');

      rethrow;
    }
  }

  // ============================================================
  // FETCH PROCESS HISTORY
  // ============================================================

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

  // ============================================================
  // ADD SENSOR READING
  // ============================================================

  Future<void> addSensorReading({
    required int processId,
    required double temperature,
    required double weight,
  }) async {
    try {
      final userId = _currentUserId;

      await _client.from('sensor_readings').insert({
        'user_id': userId,
        'process_id': processId,
        'temperature': temperature,
        'weight': weight,
      });

      debugPrint(
        'SUPABASE SENSOR SAVED: '
        'User=$userId, '
        'Process=$processId, '
        'Temperature=$temperature, '
        'Weight=$weight',
      );
    } catch (e) {
      debugPrint('SUPABASE SENSOR ERROR: $e');

      rethrow;
    }
  }

  // ============================================================
  // FETCH SENSOR READINGS FOR A PROCESS
  // ============================================================

  Future<List<Map<String, dynamic>>> fetchSensorReadings(
    int processId,
  ) async {
    try {
      final userId = _currentUserId;

      final response = await _client
          .from('sensor_readings')
          .select('temperature, weight, created_at')
          .eq('user_id', userId)
          .eq('process_id', processId)
          .order('created_at', ascending: true);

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

  // ============================================================
  // DELETE PROCESS
  // ============================================================

  Future<void> deleteProcess(int processId) async {
    try {
      final userId = _currentUserId;

      // Delete sensor readings belonging to THIS USER
      // and THIS PROCESS only.
      final sensorResponse = await _client
          .from('sensor_readings')
          .delete()
          .eq('user_id', userId)
          .eq('process_id', processId)
          .select('process_id');

      debugPrint(
        'SUPABASE DELETE SENSOR SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'Deleted=${sensorResponse.length}',
      );

      // Delete process belonging to THIS USER only.
      final processResponse = await _client
          .from('processes')
          .delete()
          .eq('user_id', userId)
          .eq('id', processId)
          .select('id');

      debugPrint(
        'SUPABASE DELETE PROCESS SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'Deleted=${processResponse.length}',
      );

      if (processResponse.isEmpty) {
        throw Exception(
          'No process record was deleted for ID $processId',
        );
      }
    } catch (e) {
      debugPrint('SUPABASE DELETE PROCESS ERROR: $e');

      rethrow;
    }
  }

  // ============================================================
  // FINISH PROCESS
  // ============================================================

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

      final response = await _client
          .from('processes')
          .update({
            'stop_time': stopTime.toIso8601String(),
            'final_temperature': finalTemperature,
            'final_weight': finalWeight,
            'weight_loss': weightLoss,
            'duration': duration,
            'status': status,
          })
          .eq('user_id', userId)
          .eq('id', processId)
          .select('id');

      debugPrint(
        'SUPABASE FINISH PROCESS SUCCESS: '
        'User=$userId, '
        'Process=$processId, '
        'Status=$status',
      );

      if (response.isEmpty) {
        throw Exception(
          'No process record was updated for ID $processId',
        );
      }
    } catch (e) {
      debugPrint('SUPABASE FINISH PROCESS ERROR: $e');

      rethrow;
    }
  }
}