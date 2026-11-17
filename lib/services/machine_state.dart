
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/process_record.dart';
import 'supabase_service.dart';
import 'notification_service.dart';
import 'esp32_service.dart';

class MachineState extends ChangeNotifier {
  double targetTemperature = 65.0;

  int processDuration = 30 * 60;

  int heaterIntervalDuration = 30 * 60;
  int heaterIntervalRemaining = 30 * 60;
  bool heaterIntervalFinished = false;

  String machineMode = 'Automatic';

  double? currentTemperature;
  double? currentWeight;
  double? currentChamberMoisture;

  double initialWeight = 0.0;

  bool heaterOn = false;
  bool fanOn = false;
  bool machineRunning = false;

  bool humidifierRunning = false;
  bool exhaustRunning = false;
  bool humidifierManualStop = false;
  bool exhaustIN1Active = false;

  bool _relayCommandInProgress = false;

  bool get relayControlsEnabled =>
      machineRunning && esp32Connected && !_relayCommandInProgress;

  bool get coolingMode =>
      machineRunning && heaterIntervalFinished;

  bool get coolingComplete =>
      !machineRunning &&
      heaterIntervalFinished &&
      currentTemperature != null &&
      currentTemperature! <= 25.0;

  DateTime? processStartTime;

  Timer? processTimer;
  Timer? sensorTimer;
  Timer? esp32PollingTimer;

  int elapsedSeconds = 0;

  final List<ProcessRecord> history = [];

  final List<double> temperatureData = [];
  final List<double> weightData = [];
  final List<String> chartLabels = [];

  final SupabaseService _supabaseService = SupabaseService();
  final Esp32Service _esp32Service = Esp32Service();

  bool esp32Connected = false;
  String esp32StartSource = 'NONE';

  bool _checkingEsp32 = false;
  bool _handlingEsp32Transition = false;
  bool _lastEsp32SystemRunning = false;

  bool _hasReceivedTemperature = false;
  bool _hasReceivedWeight = false;
  bool _hasReceivedChamberMoisture = false;

  bool get hasActualTemperature => _hasReceivedTemperature;
  bool get hasActualWeight => _hasReceivedWeight;

  bool get hasActualChamberMoisture =>
      _hasReceivedChamberMoisture;

  bool get hasWeightLossData =>
      _hasReceivedWeight &&
      currentWeight != null &&
      initialWeight > 0;

  final NotificationService _notificationService =
      NotificationService.instance;

  int? _currentProcessId;

  // ============================================================
  // WEIGHT LOSS
  // ============================================================

  double get weightLoss {
    final weight = currentWeight ?? initialWeight;
    final loss = initialWeight - weight;
    return loss < 0 ? 0 : loss;
  }

  double get weightLossPercent {
    if (initialWeight <= 0) return 0;
    return (weightLoss / initialWeight) * 100;
  }

  // ============================================================
  // FORMATTED VALUES
  // ============================================================

  String get formattedTime {
    final minutes = elapsedSeconds ~/ 60;
    final seconds = elapsedSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedProcessDuration {
    final minutes = processDuration ~/ 60;
    final seconds = processDuration % 60;

    return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
  }

  String get formattedHeaterInterval {
    final minutes = heaterIntervalRemaining ~/ 60;
    final seconds = heaterIntervalRemaining % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedChamberMoisture {
    if (!hasActualChamberMoisture ||
        currentChamberMoisture == null) {
      return 'No data';
    }

    return '${currentChamberMoisture!.toStringAsFixed(1)}%';
  }

  double get progress {
    if (processDuration <= 0) return 0;
    return min(1.0, elapsedSeconds / processDuration);
  }

  MachineState() {
    startEsp32Polling();
  }

  // ============================================================
  // LOAD HISTORY
  // ============================================================

  Future<void> loadHistory() async {
    try {
      final records =
          await _supabaseService.fetchProcessHistory();

      history.clear();

      for (final row in records) {
        final startTime =
            DateTime.parse(row['start_time'].toString()).toLocal();

        final stopTime =
            DateTime.parse(row['stop_time'].toString()).toLocal();

        history.add(
          ProcessRecord(
            processId: (row['id'] as num).toInt(),
            date: startTime,
            startTime: startTime,
            endTime: stopTime,
            actualDurationSeconds: (row['duration'] as num).toInt(),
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
    }
  }

  // ============================================================
  // START PROCESS
  // ============================================================

  Future<void> startProcess({
    required double target,
    required int duration,
    required int heaterInterval,
    required String mode,
    required double startingWeight,
  }) async {
    if (machineRunning) return;

    if (!esp32Connected) {
      throw Exception('ESP32 is not connected.');
    }

    await _esp32Service.sendCommand('system_on');

    final status = await _esp32Service.getStatus();

    if (status['systemRunning'] != true) {
      throw Exception(
        'ESP32 did not confirm that the machine is running.',
      );
    }

    targetTemperature = target;
    processDuration = duration;

    heaterIntervalDuration = heaterInterval;
    heaterIntervalRemaining = heaterInterval;
    heaterIntervalFinished = false;

    machineMode = mode;
    initialWeight = startingWeight;

    elapsedSeconds = 0;
    _lastEsp32SystemRunning = true;

    esp32StartSource =
        status['startSource']?.toString() ?? 'APP';

    await _beginLocalProcess(
      startTime: DateTime.now(),
    );

    await checkEsp32Status();
  }

  // ============================================================
  // BEGIN LOCAL PROCESS
  // ============================================================

  Future<void> _beginLocalProcess({
    required DateTime startTime,
  }) async {
    if (machineRunning) return;

    processStartTime = startTime;
    elapsedSeconds = 0;
    machineRunning = true;

    heaterIntervalRemaining = heaterIntervalDuration;
    heaterIntervalFinished = false;

    heaterOn = machineMode == 'Automatic';
    fanOn = false;

    temperatureData.clear();
    weightData.clear();
    chartLabels.clear();

    _addChartPoint();

    processTimer?.cancel();

    processTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _updateProcess(),
    );

    sensorTimer?.cancel();

    sensorTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => checkEsp32Status(),
    );

    notifyListeners();

    try {
      _currentProcessId =
          await _supabaseService.createProcess(
        startTime: processStartTime!,
        targetTemperature: targetTemperature,
        initialWeight: initialWeight,
        duration: processDuration,
        mode: machineMode,
      );

      debugPrint('Process created. ID: $_currentProcessId');
    } catch (e) {
      debugPrint('Failed to create process: $e');
      _currentProcessId = null;
    }
  }

  // ============================================================
  // STOP PROCESS MANUALLY
  // ============================================================

  Future<ProcessRecord?> stopProcess() async {
    if (!machineRunning) return null;

    await _esp32Service.sendCommand('system_off');

    _lastEsp32SystemRunning = false;

    return finishProcess('STOPPED');
  }

  // ============================================================
  // PROCESS TIMER
  // ============================================================

  void _updateProcess() {
    if (!machineRunning) return;

    elapsedSeconds++;

    if (!heaterIntervalFinished &&
        machineMode == 'Automatic') {
      if (heaterIntervalRemaining > 0) {
        heaterIntervalRemaining--;
      }

      if (heaterIntervalRemaining <= 0) {
        heaterIntervalRemaining = 0;
        _finishHeaterInterval();
      }
    }

    notifyListeners();
  }

  // ============================================================
  // HEATER INTERVAL FINISHED - START COOLING
  // ============================================================

  void _finishHeaterInterval() {
    if (heaterIntervalFinished) return;

    heaterIntervalFinished = true;

    // Heater OFF.
    heaterOn = false;

    // Fan ON for cooling.
    fanOn = true;

    notifyListeners();

    if (esp32Connected && machineRunning) {
      setFan(true).catchError((error) {
        debugPrint('Automatic fan activation failed: $error');
      });

      setExhaust(true).catchError((error) {
        debugPrint('Automatic exhaust activation failed: $error');
      });
    }
  }

  // ============================================================
  // ESP32 STATUS
  // ============================================================

  Future<void> checkEsp32Status() async {
    if (_checkingEsp32) return;

    _checkingEsp32 = true;

    try {
      final status = await _esp32Service.getStatus();

      esp32Connected = true;

      final esp32Running =
          status['systemRunning'] == true;

      esp32StartSource =
          status['startSource']?.toString() ?? 'NONE';

      humidifierRunning =
          status['humidifierRunning'] == true;

      exhaustRunning =
          status['exhaustRunning'] == true;

      humidifierManualStop =
          status['humidifierManualStop'] == true;

      exhaustIN1Active =
          status['exhaustIN1Active'] == true;

      // FAN STATUS
      if (status['fanRunning'] is bool) {
        fanOn = status['fanRunning'] == true;
      }

      // TEMPERATURE
      if (status['temperatureReceived'] == true &&
          status['temperature'] is num) {
        currentTemperature =
            (status['temperature'] as num).toDouble();

        _hasReceivedTemperature = true;
      }

      // WEIGHT: grams to kilograms
      if (status['weightReceived'] == true &&
          status['weightGrams'] is num) {
        currentWeight =
            (status['weightGrams'] as num).toDouble() / 1000.0;

        _hasReceivedWeight = true;
      }

      // DHT22 CHAMBER MOISTURE
      if (status['chamberMoisture'] is num) {
        currentChamberMoisture =
            (status['chamberMoisture'] as num).toDouble();

        _hasReceivedChamberMoisture = true;
      }

      // PHYSICAL START
      if (esp32Running && !machineRunning) {
        _lastEsp32SystemRunning = true;

        await _beginLocalProcess(
          startTime: DateTime.now(),
        );
      }

      // PHYSICAL OFF
      if (!esp32Running &&
          machineRunning &&
          _lastEsp32SystemRunning &&
          !_handlingEsp32Transition) {
        _lastEsp32SystemRunning = false;
        finishProcess('STOPPED');
      }

      if (!esp32Running) {
        _lastEsp32SystemRunning = false;

        humidifierRunning = false;
        exhaustRunning = false;
        fanOn = false;
        exhaustIN1Active = false;
      }

      if (machineRunning) {
        _addChartPoint();

        if (_currentProcessId != null &&
            _hasReceivedTemperature &&
            _hasReceivedWeight) {
          _supabaseService
              .addSensorReading(
                processId: _currentProcessId!,
                temperature: currentTemperature!,
                weight: currentWeight!,
              )
              .catchError((error) {
            debugPrint('Failed to save sensor reading: $error');
          });
        }

        // AUTOMATIC COOLING COMPLETION
        // Heater interval must be finished first.
        // Actual temperature must be 25°C or below.
        if (heaterIntervalFinished &&
            _hasReceivedTemperature &&
            currentTemperature != null &&
            currentTemperature! <= 25.0 &&
            !_handlingEsp32Transition) {
          await _completeAtTargetTemperature();
        }
      }

      notifyListeners();
    } catch (e) {
      esp32Connected = false;

      debugPrint('ESP32 status check failed: $e');

      notifyListeners();
    } finally {
      _checkingEsp32 = false;
    }
  }

  // ============================================================
  // AUTOMATIC COMPLETION AT 25°C
  // ============================================================

  Future<void> _completeAtTargetTemperature() async {
    if (!machineRunning || _handlingEsp32Transition) {
      return;
    }

    if (!heaterIntervalFinished ||
        !_hasReceivedTemperature ||
        currentTemperature == null ||
        currentTemperature! > 25.0) {
      return;
    }

    _handlingEsp32Transition = true;

    try {
      // Explicitly turn OFF cooling relays.
      await _esp32Service.sendCommand('fan_off');
      await _esp32Service.sendCommand('exhaust_off');

      fanOn = false;
      exhaustRunning = false;

      // Then turn OFF the machine.
      await _esp32Service.sendCommand('system_off');

      _lastEsp32SystemRunning = false;

      finishProcess('COMPLETED');
    } catch (e) {
      debugPrint('Automatic cooling shutdown failed: $e');
    } finally {
      _handlingEsp32Transition = false;
    }
  }

  // ============================================================
  // ESP32 POLLING
  // ============================================================

  void startEsp32Polling() {
    esp32PollingTimer?.cancel();

    checkEsp32Status();

    esp32PollingTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => checkEsp32Status(),
    );
  }

  // ============================================================
  // HUMIDIFIER CONTROL
  // ============================================================

  Future<void> setHumidifier(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    await _sendRelayCommand(
      turnOn ? 'humidifier_on' : 'humidifier_off',
    );
  }

  // ============================================================
  // FAN CONTROL
  // ============================================================

  Future<void> setFan(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    await _sendRelayCommand(
      turnOn ? 'fan_on' : 'fan_off',
    );
  }

  // ============================================================
  // EXHAUST CONTROL
  // ============================================================

  Future<void> setExhaust(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    await _sendRelayCommand(
      turnOn ? 'exhaust_on' : 'exhaust_off',
    );
  }

  // ============================================================
  // SEND RELAY COMMAND
  // ============================================================

  Future<void> _sendRelayCommand(String command) async {
    if (_relayCommandInProgress) return;

    _relayCommandInProgress = true;
    notifyListeners();

    try {
      await _esp32Service.sendCommand(command);
      await checkEsp32Status();
    } finally {
      _relayCommandInProgress = false;
      notifyListeners();
    }
  }

  // ============================================================
  // CHART DATA
  // ============================================================

  void _addChartPoint() {
    if (!_hasReceivedTemperature ||
        !_hasReceivedWeight ||
        currentTemperature == null ||
        currentWeight == null) {
      return;
    }

    final now = DateTime.now();

    final label =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';

    chartLabels.add(label);

    temperatureData.add(currentTemperature!);
    weightData.add(currentWeight!);

    if (chartLabels.length > 30) {
      chartLabels.removeAt(0);
      temperatureData.removeAt(0);
      weightData.removeAt(0);
    }
  }

  // ============================================================
  // RESET AFTER PROCESS
  // ============================================================

  void _resetAfterProcess() {
    machineRunning = false;

    heaterOn = false;
    fanOn = false;

    heaterIntervalRemaining = 0;
    heaterIntervalFinished = false;

    humidifierRunning = false;
    exhaustRunning = false;
    humidifierManualStop = false;
    exhaustIN1Active = false;

    elapsedSeconds = 0;
    processStartTime = null;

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
    final processId = _currentProcessId;

    final finalTemperature = currentTemperature ?? 0.0;
    final finalWeight = currentWeight ?? initialWeight;

    final record = ProcessRecord(
      processId: processId ?? 0,
      date: processStartTime ?? endTime,
      startTime: processStartTime ?? endTime,
      endTime: endTime,
      actualDurationSeconds: elapsedSeconds,
      targetTemperature: targetTemperature,
      initialWeight: initialWeight,
      finalWeight: finalWeight,
      mode: machineMode,
      status: status,
      finalTemperature: finalTemperature,
    );

    history.insert(0, record);

    if (processId != null) {
      _supabaseService
          .finishProcess(
            processId: processId,
            stopTime: endTime,
            finalTemperature: finalTemperature,
            finalWeight: finalWeight,
            weightLoss: weightLoss,
            duration: elapsedSeconds,
            status: status,
          )
          .catchError((error) {
        debugPrint('Failed to finish process: $error');
      });
    }

    if (status == 'STOPPED') {
      _notificationService.cancelProcessDone();

      _notificationService.showProcessStopped(
        stopTime: endTime,
        durationSeconds: elapsedSeconds,
        finalTemperature: finalTemperature,
        finalWeight: finalWeight,
        weightLoss: weightLoss,
      );
    }

    if (status == 'COMPLETED') {
      _notificationService.cancelProcessDone();

      _notificationService.showProcessDone(
        endTime: endTime,
        durationSeconds: elapsedSeconds,
        finalTemperature: finalTemperature,
        finalWeight: finalWeight,
        weightLoss: weightLoss,
      );
    }

    _currentProcessId = null;

    processTimer?.cancel();
    sensorTimer?.cancel();

    processTimer = null;
    sensorTimer = null;

    _resetAfterProcess();

    notifyListeners();

    return record;
  }

  // ============================================================
  // HEATER CONTROL
  // ============================================================

  void toggleHeater() {
    if (machineRunning && machineMode == 'Automatic') {
      return;
    }

    heaterOn = !heaterOn;
    notifyListeners();
  }

  // ============================================================
  // FAN CONTROL
  // ============================================================

  void toggleFan() {
    if (machineRunning &&
        machineMode == 'Automatic' &&
        !heaterIntervalFinished) {
      return;
    }

    fanOn = !fanOn;
    notifyListeners();
  }

  // ============================================================
  // DELETE HISTORY
  // ============================================================

  Future<void> deleteHistoryRecord(int processId) async {
    try {
      await _supabaseService.deleteProcess(processId);

      history.removeWhere(
        (record) => record.processId == processId,
      );

      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete process record: $e');
      rethrow;
    }
  }

  // ============================================================
  // RESET SETTINGS
  // ============================================================

  void resetSettings() {
    targetTemperature = 65;

    processDuration = 30 * 60;

    heaterIntervalDuration = 30 * 60;
    heaterIntervalRemaining = 30 * 60;

    heaterIntervalFinished = false;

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
    esp32PollingTimer?.cancel();

    super.dispose();
  }
}
