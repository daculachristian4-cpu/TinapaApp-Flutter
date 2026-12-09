import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Observes firmware status only. Never sends any hardware command.
class MachineOperationRecorder {
  final _pending = Queue<Map<String, dynamic>>();
  String? _user;
  String? _previousSignature;
  bool? _previousOn;
  DateTime? _previousTime;
  DateTime? _lastQueuedAt;
  final _confirmations = <String, Completer<void>>{};
  bool _confirming = false;
  double? _lastTemperature, _lastWeight;
  DateTime? _lastTemperatureAt, _lastWeightAt;
  bool _sending = false;
  DateTime? _retryAfter;
  int _sequence = 0;
  final _instance = DateTime.now().microsecondsSinceEpoch;

  void observe(Map<String, dynamic> status) {
    _observe(status);
  }

  Future<double> confirmWeight(
    Map<String, dynamic> status, {
    required bool initial,
  }) async {
    if (_confirming || _confirmations.isNotEmpty)
      throw StateError(
        'A confirmation is already pending. Refresh History after the connection is restored.',
      );
    if (Supabase.instance.client.auth.currentUser == null)
      throw StateError('Sign in first.');
    final w = _finite(status['weightGrams']);
    if (status['systemRunning'] != true ||
        status['weightReceived'] != true ||
        status['weightStatus'] != 'STABLE' ||
        w == null ||
        w <= 0 ||
        w > 100000) {
      throw StateError(
        'Machine must be ON and fish weight must be fresh, stable and positive.',
      );
    }
    if (status['heaterRunning'] != false ||
        status['c100ControllerPower'] != false ||
        status['heaterFault'] != false ||
        status['safetyCoolingActive'] != false) {
      throw StateError(
        'Heater/controller must be OFF, with no fault or safety cooling.',
      );
    }
    if (initial && status['normalCoolingActive'] != false) {
      throw StateError(
        'Initial weight must be confirmed before final cooling.',
      );
    }
    _confirming = true;
    try {
      // Queue the ordinary observation first, then the explicit measurement.
      observe(status);
      final saved = Completer<void>();
      _observe(
        status,
        confirmation: initial
            ? 'CONFIRM_INITIAL_WEIGHT'
            : 'CONFIRM_FINAL_WEIGHT',
        saved: saved,
      );
      await saved.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          throw StateError(
            'Save not verified yet; it may still be pending. Keep the fish in place and refresh History before retrying.',
          );
        },
      );
      return w;
    } finally {
      _confirming = false;
    }
  }

  void _observe(
    Map<String, dynamic> status, {
    String? confirmation,
    Completer<void>? saved,
  }) {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser?.id;
    if (user != _user) {
      _pending.clear();
      for (final c in _confirmations.values) {
        if (!c.isCompleted)
          c.completeError(
            StateError('Account changed; confirmation not verified.'),
          );
      }
      _confirmations.clear();
      _lastQueuedAt = null;
      _previousSignature = null;
      _previousOn = null;
      _previousTime = null;
      _clearMeasurements();
      _user = user;
    }
    if (user == null) {
      saved?.completeError(StateError('Sign in first.'));
      return;
    }
    if (status['systemRunning'] is! bool) return;
    final now = DateTime.now().toUtc();
    final on = status['systemRunning'] as bool;
    final gap =
        _previousTime == null ||
        now.difference(_previousTime!).inMilliseconds > 10000 ||
        now.isBefore(_previousTime!);
    final started = _previousOn == false && on;
    if (started || _previousOn == null) _clearMeasurements();
    final state = <String, dynamic>{};
    for (final key in const [
      'systemRunning',
      'fanRunning',
      'exhaustRunning',
      'heaterRunning',
      'c100ControllerPower',
      'automaticProcessActive',
      'normalCoolingActive',
      'safetyCoolingActive',
      'heaterFault',
      'dryingTimerStarted',
      'dryingTimerFinished',
      'manualC100TimerActive',
      'shutdownComplete',
    ]) {
      if (status[key] is bool) state[key] = status[key];
    }
    for (final key in const ['preparationStage', 'heaterTimerMode']) {
      if (status[key] is String) state[key] = status[key];
    }
    final temp =
        status['temperatureReceived'] == true &&
            status['temperatureSensorError'] != true
        ? _finite(status['temperature'])
        : null;
    final weight =
        status['weightReceived'] == true && status['weightStatus'] == 'STABLE'
        ? _finite(status['weightGrams'])
        : null;
    final firstValid =
        on &&
        ((_lastTemperature == null && temp != null) ||
            (_lastWeight == null && weight != null));
    if (on || _previousOn == true) {
      if (temp != null) {
        _lastTemperature = temp;
        _lastTemperatureAt = now;
      }
      if (weight != null) {
        _lastWeight = weight;
        _lastWeightAt = now;
      }
    }
    final signature = jsonEncode(state);
    // Session-bound samples, never idle/background continuous telemetry.
    final sampleDue =
        on &&
        (_lastQueuedAt == null ||
            now.difference(_lastQueuedAt!).inSeconds >= 30);
    if (confirmation != null ||
        _previousSignature == null ||
        ((on || _previousOn == true) &&
            (signature != _previousSignature ||
                gap ||
                firstValid ||
                sampleDue))) {
      final key = '$_instance-${_sequence++}';
      if (saved != null) _confirmations[key] = saved;
      _lastQueuedAt = now;
      _pending.add({
        'event_key': key,
        'observed_at': now.toIso8601String(),
        'state': state,
        'gap_before': gap,
        'start_observed': started && !gap,
        'start_source': status['startSource']?.toString(),
        'temperature': temp,
        'weight_grams': weight,
        'weight_status': status['weightStatus']?.toString(),
        'last_temperature': _lastTemperature,
        'last_temperature_at': _lastTemperatureAt?.toIso8601String(),
        'last_weight_grams': _lastWeight,
        'last_weight_at': _lastWeightAt?.toIso8601String(),
        'reason':
            confirmation ??
            (firstValid
                ? 'FIRST_VALID_SENSOR'
                : sampleDue
                ? 'PERIODIC_SAMPLE'
                : 'STATE'),
      });
    }
    _previousOn = on;
    _previousSignature = signature;
    _previousTime = now;
    if (!on) _clearMeasurements();
    if (_pending.isNotEmpty) unawaited(_flush());
  }

  double? _finite(dynamic value) {
    final n = value is num ? value.toDouble() : null;
    return n != null && n.isFinite ? n : null;
  }

  void _clearMeasurements() {
    _lastTemperature = null;
    _lastTemperatureAt = null;
    _lastWeight = null;
    _lastWeightAt = null;
  }

  Future<void> _flush() async {
    if (_sending || (_retryAfter?.isAfter(DateTime.now()) ?? false)) return;
    _sending = true;
    final client = Supabase.instance.client;
    final user = _user;
    try {
      while (_pending.isNotEmpty &&
          user != null &&
          _user == user &&
          client.auth.currentUser?.id == user) {
        final event = _pending.first;
        final key = event['event_key'] as String;
        dynamic id;
        try {
          id = await client.rpc(
            'record_machine_operation',
            params: {'p': event},
          );
        } on PostgrestException catch (e) {
          // Explicit invalid confirmations must not block later observations.
          if (_confirmations.containsKey(key) &&
              _user == user &&
              _pending.isNotEmpty &&
              identical(_pending.first, event)) {
            _pending.removeFirst();
            final c = _confirmations.remove(key);
            if (c != null && !c.isCompleted) c.completeError(e);
            debugPrint('MACHINE WEIGHT CONFIRMATION ERROR: $e');
            continue;
          }
          rethrow;
        }
        if (_user != user ||
            _pending.isEmpty ||
            !identical(_pending.first, event))
          break;
        _pending.removeFirst();
        final c = _confirmations.remove(key);
        if (c != null && !c.isCompleted) {
          if (id != null) {
            c.complete();
          } else {
            c.completeError(StateError('No session was saved.'));
          }
        }
        if (id != null)
          debugPrint(
            'MACHINE OPERATION SAVED: session=$id, state=${event['state']}',
          );
      }
      _retryAfter = null;
    } catch (e) {
      _retryAfter = DateTime.now().add(const Duration(seconds: 5));
      debugPrint('MACHINE OPERATION ERROR: $e');
    } finally {
      _sending = false;
    }
  }
}
