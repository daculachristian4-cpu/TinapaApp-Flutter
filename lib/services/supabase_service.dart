import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseService {
  final SupabaseClient _client = Supabase.instance.client;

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
      final response = await _client
          .from('processes')
          .insert({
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
        'SUPABASE CREATE PROCESS SUCCESS: $response',
      );

      return response['id'] as int;
    } catch (e) {
      debugPrint(
        'SUPABASE CREATE PROCESS ERROR: $e',
      );

      rethrow;
    }
  }

  // ============================================================
  // FETCH PROCESS HISTORY
  // ============================================================

  Future<List<Map<String, dynamic>>> fetchProcessHistory() async {
    try {
      final response = await _client
          .from('processes')
          .select()
          .neq('status', 'RUNNING')
          .order('start_time', ascending: false);

      debugPrint(
        'SUPABASE HISTORY RESPONSE: $response',
      );

      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      debugPrint(
        'SUPABASE HISTORY ERROR: $e',
      );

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
      await _client.from('sensor_readings').insert({
        'process_id': processId,
        'temperature': temperature,
        'weight': weight,
      });

      debugPrint(
        'SUPABASE SENSOR SAVED: '
        'Process=$processId, '
        'Temperature=$temperature, '
        'Weight=$weight',
      );
    } catch (e) {
      debugPrint(
        'SUPABASE SENSOR ERROR: $e',
      );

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
      await _client
          .from('processes')
          .update({
            'stop_time': stopTime.toIso8601String(),
            'final_temperature': finalTemperature,
            'final_weight': finalWeight,
            'weight_loss': weightLoss,
            'duration': duration,
            'status': status,
          })
          .eq('id', processId);

      debugPrint(
        'SUPABASE FINISH PROCESS SUCCESS: '
        'Process=$processId, '
        'Status=$status',
      );
    } catch (e) {
      debugPrint(
        'SUPABASE FINISH PROCESS ERROR: $e',
      );

      rethrow;
    }
  }
}
