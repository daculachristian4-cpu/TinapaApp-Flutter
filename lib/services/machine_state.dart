import 'dart:math';
import 'dart:async';

import 'package:flutter/foundation.dart';
import '../models/process_record.dart';
import 'supabase_service.dart';
import 'notification_service.dart';

// ============================================================
// APP STATE
// ============================================================

class MachineState extends ChangeNotifier {
  double targetTemperature = 65.0;
  int processDuration = 30;

  String machineMode = 'Automatic';

  double currentTemperature = 25.0;

  // Weight instead of moisture
  double initialWeight = 5.0;
  double currentWeight = 5.0;

  bool heaterOn = false;
  bool fanOn = false;
  bool machineRunning = false;

  DateTime? processStartTime;

  Timer? processTimer;
  Timer? sensorTimer;

  int elapsedSeconds = 0;

  final List<ProcessRecord> history = [];

  final List<double> temperatureData = [];
  final List<double> weightData = [];
  final List<String> chartLabels = [];

  final Random _random = Random();

  final SupabaseService _supabaseService = SupabaseService();
  final NotificationService _notificationService = NotificationService.instance;

  int? _currentProcessId;

  double get weightLoss {
    final loss = initialWeight - currentWeight;
    return loss < 0 ? 0 : loss;
  }

  double get weightLossPercent {
    if (initialWeight <= 0) return 0;
    return (weightLoss / initialWeight) * 100;
  }

  String get formattedTime {
    final minutes = elapsedSeconds ~/ 60;
    final seconds = elapsedSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  // ============================================================
  // LOAD HISTORY FROM SUPABASE
  // ============================================================

  Future<void> loadHistory() async {
  try {
    final records = await _supabaseService.fetchProcessHistory();

    debugPrint('Fetched history records: ${records.length}');

    history.clear();

    for (final row in records) {
      final startTime = DateTime.parse(
        row['start_time'].toString(),
      );

      final stopTime = DateTime.parse(
        row['stop_time'].toString(),
      );

      history.add(
        ProcessRecord(
          date: startTime,
          startTime: startTime,
          endTime: stopTime,
          actualDurationSeconds:
              (row['duration'] as num).toInt(),
          targetTemperature:
              (row['target_temperature'] as num).toDouble(),
          initialWeight:
              (row['initial_weight'] as num).toDouble(),
          finalWeight:
              (row['final_weight'] as num).toDouble(),
          finalTemperature:
              (row['final_temperature'] as num).toDouble(),
          mode: row['mode'].toString(),
          status: row['status'].toString(),
        ),
      );
    }

    notifyListeners();
  } catch (e) {
    debugPrint('Failed to load process history: $e');
    debugPrint('History loading failed.');
  }
}

  double get progress {
    if (processDuration <= 0) return 0;

    return min(
      1.0,
      elapsedSeconds / (processDuration * 60),
    );
  }

  // ============================================================
  // START PROCESS
  // ============================================================

  Future<void> startProcess({
  required double target,
  required int duration,
  required String mode,
  required double startingWeight,
}) async {
  if (machineRunning) return;

  // ============================================================
  // INITIAL MACHINE SETTINGS
  // ============================================================

  targetTemperature = target;
  processDuration = duration;
  machineMode = mode;

  initialWeight = startingWeight;
  currentWeight = startingWeight;

  currentTemperature = 25.0;

  elapsedSeconds = 0;
  processStartTime = DateTime.now();

  // ============================================================
  // START MACHINE IMMEDIATELY
  // DO NOT WAIT FOR SUPABASE
  // ============================================================

  machineRunning = true;

  if (machineMode == 'Automatic') {
    heaterOn = true;
    fanOn = true;
  } else {
    heaterOn = false;
    fanOn = false;
  }

  // ============================================================
  // RESET CHART DATA
  // ============================================================

  temperatureData.clear();
  weightData.clear();
  chartLabels.clear();

  _addChartPoint();

  // ============================================================
  // START PROCESS TIMER
  // ============================================================

  processTimer?.cancel();

  processTimer = Timer.periodic(
    const Duration(seconds: 1),
    (_) {
      _updateProcess();
    },
  );

  // ============================================================
  // START SENSOR SIMULATION TIMER
  // ============================================================

  sensorTimer?.cancel();

  sensorTimer = Timer.periodic(
    const Duration(seconds: 1),
    (_) {
      _simulateSensors();
    },
  );

_notificationService.scheduleProcessDone(
  startTime: processStartTime!,
  durationMinutes: processDuration,
);
  // Update UI immediately
  notifyListeners();

  // ============================================================
  // SAVE PROCESS TO SUPABASE IN BACKGROUND
  // ============================================================

  try {
    _currentProcessId = await _supabaseService.createProcess(
      startTime: processStartTime!,
      targetTemperature: targetTemperature,
      initialWeight: initialWeight,
      duration: processDuration * 60,
      mode: machineMode,
    );

    debugPrint(
      'Process created successfully. ID: $_currentProcessId',
    );
  } catch (e) {
    debugPrint(
      'Failed to create process in Supabase: $e',
    );

    // IMPORTANT:
    // Machine continues running even if Supabase fails.
    _currentProcessId = null;
  }
}

  // ============================================================
  // STOP PROCESS
  // ============================================================

  void stopProcess() {
    if (!machineRunning) return;

    finishProcess('STOPPED');
  }

  // ============================================================
  // UPDATE PROCESS
  // ============================================================

  void _updateProcess() {
    if (!machineRunning) return;

    elapsedSeconds++;

    if (elapsedSeconds >= processDuration * 60) {
      finishProcess('COMPLETED');
      return;
    }

    notifyListeners();
  }

  // ============================================================
  // SIMULATE SENSORS
  // ============================================================

  void _simulateSensors() {
    if (!machineRunning) return;

    // Temperature simulation
    if (heaterOn) {
      if (currentTemperature < targetTemperature) {
        currentTemperature +=
            _random.nextDouble() * 1.5 + 0.3;

        if (currentTemperature > targetTemperature) {
          currentTemperature = targetTemperature;
        }
      } else {
        currentTemperature +=
            (_random.nextDouble() - 0.5) * 0.5;
      }
    } else {
      if (currentTemperature > 25) {
        currentTemperature -=
            _random.nextDouble() * 0.5;
      }
    }

    // Weight simulation
    if (fanOn && currentWeight > 0) {
      final decrease =
          _random.nextDouble() * 0.015 + 0.005;

      currentWeight -= decrease;

      if (currentWeight < 0) {
        currentWeight = 0;
      }
    }

    _addChartPoint();

    // Save sensor reading to Supabase
    if (_currentProcessId != null) {
      _supabaseService
          .addSensorReading(
            processId: _currentProcessId!,
            temperature: currentTemperature,
            weight: currentWeight,
          )
          .catchError((error) {
        debugPrint(
          'Failed to save sensor reading: $error',
        );
      });
    }

    notifyListeners();
  }

  // ============================================================
  // CHART DATA
  // ============================================================

  void _addChartPoint() {
    final now = DateTime.now();

    final label =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';

    chartLabels.add(label);

    temperatureData.add(
      double.parse(
        currentTemperature.toStringAsFixed(1),
      ),
    );

    weightData.add(
      double.parse(
        currentWeight.toStringAsFixed(2),
      ),
    );

    if (chartLabels.length > 30) {
      chartLabels.removeAt(0);
      temperatureData.removeAt(0);
      weightData.removeAt(0);
    }
  }

// ============================================================
// RESET MACHINE AFTER PROCESS
// ============================================================

void _resetAfterProcess() {
  machineRunning = false;

  heaterOn = false;
  fanOn = false;

  elapsedSeconds = 0;
  processStartTime = null;

  // Return sensors to idle/default state
  currentTemperature = 25.0;
  currentWeight = initialWeight;

  // Clear monitoring graphs
  temperatureData.clear();
  weightData.clear();
  chartLabels.clear();
}

  // ============================================================
  // FINISH PROCESS
  // ============================================================

  ProcessRecord? finishProcess(String status) {
    if (!machineRunning) return null;

    final endTime = DateTime.now();

    final record = ProcessRecord(
      date: processStartTime ?? endTime,
      startTime: processStartTime ?? endTime,
      endTime: endTime,
      actualDurationSeconds: elapsedSeconds,
      targetTemperature: targetTemperature,
      initialWeight: initialWeight,
      finalWeight: currentWeight,
      mode: machineMode,
      status: status,
      finalTemperature: currentTemperature,
    );

    history.insert(0, record);

    // Update completed/stopped process in Supabase
    if (_currentProcessId != null) {
      _supabaseService
          .finishProcess(
            processId: _currentProcessId!,
            stopTime: endTime,
            finalTemperature: currentTemperature,
            finalWeight: currentWeight,
            weightLoss: weightLoss,
            duration: elapsedSeconds,
            status: status,
          )
          .catchError((error) {
        debugPrint(
          'Failed to finish process: $error',
        );
      });
    }

    if (status == 'STOPPED') {
  _notificationService.cancelProcessDone();
  _notificationService.showProcessStopped();
}
if (status == 'COMPLETED') {
  _notificationService.cancelProcessDone();
  _notificationService.showProcessDone();
}

    _currentProcessId = null;

// Stop timers
processTimer?.cancel();
sensorTimer?.cancel();

processTimer = null;
sensorTimer = null;

// Reset machine back to idle
_resetAfterProcess();

notifyListeners();

return record;
  }

  // ============================================================
  // HEATER
  // ============================================================

  void toggleHeater() {
    if (machineRunning && machineMode == 'Automatic') {
      return;
    }

    heaterOn = !heaterOn;
    notifyListeners();
  }

  // ============================================================
  // FAN
  // ============================================================

  void toggleFan() {
    if (machineRunning && machineMode == 'Automatic') {
      return;
    }

    fanOn = !fanOn;
    notifyListeners();
  }

  // ============================================================
  // CLEAR HISTORY
  // ============================================================

  void clearHistory() {
    history.clear();
    notifyListeners();
  }

  // ============================================================
  // RESET SETTINGS
  // ============================================================

  void resetSettings() {
    targetTemperature = 65;
    processDuration = 30;
    machineMode = 'Automatic';

    notifyListeners();
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    processTimer?.cancel();
    sensorTimer?.cancel();
    super.dispose();
  }
}