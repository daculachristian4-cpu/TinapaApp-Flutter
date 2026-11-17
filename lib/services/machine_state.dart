import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/process_record.dart';
import 'supabase_service.dart';
import 'notification_service.dart';
import 'esp32_service.dart';

class MachineState extends ChangeNotifier {
  //============================================================
  // PROCESS CONFIGURATION
  //============================================================

  static const double automaticTargetTemperature = 90.0;
  static const double waitingTemperature = 45.0;
  static const double coolingTargetTemperature = 25.0;

  static const int defaultDryingDuration = 5 * 60;
  static const int smokingDuration = 8 * 60;

  double targetTemperature = automaticTargetTemperature;

  int processDuration = 0;

  int heaterIntervalDuration = defaultDryingDuration;
  int heaterIntervalRemaining = defaultDryingDuration;

  bool heaterIntervalFinished = false;
  bool dryingTargetReached = false;

  int smokingRemaining = smokingDuration;

  String machineMode = 'Automatic';
  String processStage = 'IDLE';

  String get stageDescription {
    switch (processStage) {
      case 'DRYING':
        return 'Drying';
      case 'WAITING':
        return 'Waiting for temperature to drop';
      case 'SMOKING':
        return 'Smoking';
      case 'COOLING':
        return 'Cooling';
      case 'MANUAL':
        return 'Manual Mode';
      case 'COMPLETED':
        return 'Completed';
      case 'STOPPED':
        return 'Stopped';
      case 'FAULT':
        return 'Heater Fault';
      default:
        return 'Idle';
    }
  }

  //============================================================
  // SENSOR VALUES
  //============================================================

  double? currentTemperature;
  double? currentWeight;
  double? currentChamberMoisture;

  // Operator-entered initial weight.
  // This remains fixed throughout the process.
  double initialWeight = 0.0;

  bool _hasReceivedTemperature = false;
  bool _hasReceivedWeight = false;
  bool _hasReceivedChamberMoisture = false;

  bool get hasActualTemperature =>
      _hasReceivedTemperature &&
      currentTemperature != null &&
      currentTemperature!.isFinite;

  bool get hasActualWeight =>
      _hasReceivedWeight &&
      currentWeight != null &&
      currentWeight!.isFinite &&
      currentWeight! >= 0;

  bool get hasActualChamberMoisture =>
      _hasReceivedChamberMoisture &&
      currentChamberMoisture != null &&
      currentChamberMoisture!.isFinite &&
      currentChamberMoisture! >= 0 &&
      currentChamberMoisture! <= 100;

  bool get hasWeightLossData =>
      initialWeight > 0 &&
      hasActualWeight &&
      currentWeight! > 0 &&
      (machineRunning ||
          processStage == 'COMPLETED' ||
          processStage == 'STOPPED');

  //============================================================
  // MACHINE AND RELAY STATUS
  //============================================================

  bool heaterOn = false;
  bool fanOn = false;
  bool machineRunning = false;

  bool humidifierRunning = false;
  bool exhaustRunning = false;

  bool humidifierManualStop = false;
  bool exhaustIN1Active = false;

  bool heaterFault = false;
  bool heaterStatusReceived = false;
  bool heaterAutoMode = false;

  bool _relayCommandInProgress = false;

  bool get relayControlsEnabled =>
      machineRunning && esp32Connected && !_relayCommandInProgress;

  bool get coolingMode => machineRunning && processStage == 'COOLING';

  bool get coolingComplete =>
      !machineRunning &&
      processStage == 'COMPLETED' &&
      currentTemperature != null &&
      currentTemperature! <= coolingTargetTemperature;

  bool get isAutomaticMode => machineMode == 'Automatic';
  bool get isManualMode => machineMode == 'Manual';

  //============================================================
  // PROCESS TIMERS
  //============================================================

  DateTime? processStartTime;

  Timer? processTimer;
  Timer? sensorTimer;
  Timer? esp32PollingTimer;

  int elapsedSeconds = 0;

  //============================================================
  // HISTORY AND CHARTS
  //============================================================

  final List<ProcessRecord> history = [];

  final List<double> temperatureData = [];
  final List<double> weightData = [];
  final List<String> chartLabels = [];

  final SupabaseService _supabaseService = SupabaseService();
  final Esp32Service _esp32Service = Esp32Service();

  final NotificationService _notificationService = NotificationService.instance;

  int? _currentProcessId;

  //============================================================
  // ESP32 CONNECTION
  //============================================================

  bool esp32Connected = false;

  String esp32StartSource = 'NONE';

  bool _checkingEsp32 = false;
  bool _handlingEsp32Transition = false;

  bool _lastEsp32SystemRunning = false;

  //============================================================
  // WEIGHT LOSS
  //============================================================

  double get weightLoss {
    if (!hasActualWeight || currentWeight! <= 0 || initialWeight <= 0) {
      return 0;
    }

    final loss = initialWeight - currentWeight!;

    return loss < 0 ? 0 : loss;
  }

  double get weightLossPercent {
    if (initialWeight <= 0 || !hasWeightLossData) return 0;

    return (weightLoss / initialWeight) * 100;
  }

  //============================================================
  // FORMATTED VALUES
  //============================================================

  String get formattedTime {
    final minutes = elapsedSeconds ~/ 60;
    final seconds = elapsedSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedProcessDuration {
    final minutes = elapsedSeconds ~/ 60;
    final seconds = elapsedSeconds % 60;

    return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
  }

  String get formattedHeaterInterval {
    final minutes = heaterIntervalRemaining ~/ 60;
    final seconds = heaterIntervalRemaining % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedSmokingTime {
    final minutes = smokingRemaining ~/ 60;
    final seconds = smokingRemaining % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedChamberMoisture {
    if (!hasActualChamberMoisture) {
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

  //============================================================
  // LOAD HISTORY
  //============================================================

  Future<void> loadHistory() async {
    try {
      final records = await _supabaseService.fetchProcessHistory();

      history.clear();

      for (final row in records) {
        final startTime = DateTime.parse(row['start_time'].toString())
            .toLocal();

        final stopTime = DateTime.parse(row['stop_time'].toString()).toLocal();

        history.add(
          ProcessRecord(
            processId: (row['id'] as num).toInt(),
            date: startTime,
            startTime: startTime,
            endTime: stopTime,
            actualDurationSeconds: (row['duration'] as num).toInt(),
            targetTemperature: (row['target_temperature'] as num).toDouble(),
            initialWeight: (row['initial_weight'] as num).toDouble(),
            finalWeight: (row['final_weight'] as num).toDouble(),
            finalTemperature: (row['final_temperature'] as num).toDouble(),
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

  //============================================================
  // START PROCESS
  //============================================================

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

    if (mode != 'Automatic' && mode != 'Manual') {
      throw Exception('Invalid machine mode.');
    }

    if (!startingWeight.isFinite ||
        startingWeight <= 0 ||
        startingWeight > 100) {
      throw Exception('Invalid initial fish weight.');
    }

    initialWeight = startingWeight;

    currentWeight = null;
    _hasReceivedWeight = false;

    await _esp32Service.systemON();

    try {
      final status = await _esp32Service.getStatus();

      if (status['systemRunning'] != true) {
        throw Exception('ESP32 did not confirm that the machine is running.');
      }

      // TEMPERATURE

      if (status['temperatureReceived'] == true &&
          status['temperature'] is num) {
        final temperature = (status['temperature'] as num).toDouble();

        if (temperature.isFinite) {
          currentTemperature = temperature;
          _hasReceivedTemperature = true;
        }
      }

      // WEIGHT

      if (status['weightReceived'] == true && status['weightGrams'] is num) {
        final weight = (status['weightGrams'] as num).toDouble() / 1000.0;

        if (weight.isFinite && weight >= 0) {
          currentWeight = weight;
          _hasReceivedWeight = true;
        }
      }

      // CHAMBER MOISTURE

      _updateChamberMoisture(status);

      machineMode = mode;

      targetTemperature = mode == 'Automatic'
          ? automaticTargetTemperature
          : target;

      initialWeight = startingWeight;

      heaterIntervalDuration = heaterInterval > 0
          ? heaterInterval
          : defaultDryingDuration;

      heaterIntervalRemaining = heaterIntervalDuration;

      heaterIntervalFinished = false;
      dryingTargetReached = false;

      smokingRemaining = smokingDuration;

      processDuration = duration;
      elapsedSeconds = 0;

      _lastEsp32SystemRunning = true;

      esp32StartSource = status['startSource']?.toString() ?? 'APP';

      if (isAutomaticMode) {
        await _esp32Service.heaterAuto90();
      } else {
        await _esp32Service.heaterOFF();
      }

      await _beginLocalProcess(startTime: DateTime.now());

      await checkEsp32Status();
    } catch (e) {
      try {
        await _esp32Service.systemOFF();
      } catch (shutdownError) {
        debugPrint('Failed to shut down after start error: $shutdownError');
      }

      _lastEsp32SystemRunning = false;

      rethrow;
    }
  }

  //============================================================
  // CHAMBER MOISTURE HANDLER
  //============================================================

  void _updateChamberMoisture(Map<String, dynamic> status) {
    final received = status['chamberMoistureReceived'] == true;
    final value = status['chamberMoisture'];

    if (status['systemRunning'] != true || !received || value is! num) {
      currentChamberMoisture = null;
      _hasReceivedChamberMoisture = false;
      return;
    }

    final moisture = value.toDouble();

    if (!moisture.isFinite || moisture < 0 || moisture > 100) {
      currentChamberMoisture = null;
      _hasReceivedChamberMoisture = false;
      return;
    }

    currentChamberMoisture = moisture;
    _hasReceivedChamberMoisture = true;
  }

  //============================================================
  // BEGIN LOCAL PROCESS
  //============================================================

  Future<void> _beginLocalProcess({required DateTime startTime}) async {
    if (machineRunning) return;

    processStartTime = startTime;

    elapsedSeconds = 0;
    machineRunning = true;

    heaterIntervalRemaining = heaterIntervalDuration;

    heaterIntervalFinished = false;
    dryingTargetReached = false;

    smokingRemaining = smokingDuration;

    processStage = isAutomaticMode ? 'DRYING' : 'MANUAL';

    heaterOn = false;
    fanOn = false;

    humidifierRunning = false;
    exhaustRunning = false;

    heaterFault = false;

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
      _currentProcessId = await _supabaseService.createProcess(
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

  //============================================================
  // STOP PROCESS MANUALLY
  //============================================================

  Future<ProcessRecord?> stopProcess() async {
    if (!machineRunning) return null;

    await _esp32Service.systemOFF();

    _lastEsp32SystemRunning = false;

    return finishProcess('STOPPED');
  }

  //============================================================
  // PROCESS TIMER
  //============================================================

  void _updateProcess() {
    if (!machineRunning) return;

    elapsedSeconds++;

    if (isAutomaticMode) {
      switch (processStage) {
        case 'DRYING':
          _updateDryingTimer();
          break;

        case 'SMOKING':
          _updateSmokingTimer();
          break;
      }
    }

    notifyListeners();
  }

  //============================================================
  // DRYING TIMER
  //============================================================

  void _updateDryingTimer() {
    if (heaterIntervalRemaining > 0) {
      heaterIntervalRemaining--;
    }

    if (hasActualTemperature &&
        currentTemperature! >= automaticTargetTemperature) {
      dryingTargetReached = true;
    }

    final timerFinished = heaterIntervalRemaining <= 0;

    if (dryingTargetReached && timerFinished) {
      _startWaitingStage();
    }
  }

  //============================================================
  // WAITING STAGE
  //============================================================

  void _startWaitingStage() {
    if (!machineRunning || processStage != 'DRYING') {
      return;
    }

    processStage = 'WAITING';

    heaterIntervalFinished = true;

    heaterOn = false;

    notifyListeners();

    unawaited(_runWaitingStageCommands());
  }

  Future<void> _runWaitingStageCommands() async {
    try {
      await _esp32Service.heaterOFF();

      await checkEsp32Status();
    } catch (e) {
      debugPrint('Waiting stage command failed: $e');
    }
  }

  void _checkWaitingTemperature() {
    if (!machineRunning || processStage != 'WAITING') {
      return;
    }

    if (!hasActualTemperature) return;

    if (currentTemperature! <= waitingTemperature) {
      _startSmokingStage();
    }
  }

  //============================================================
  // SMOKING STAGE
  //============================================================

  void _startSmokingStage() {
    if (!machineRunning || processStage != 'WAITING') {
      return;
    }

    processStage = 'SMOKING';

    smokingRemaining = smokingDuration;

    heaterOn = false;

    notifyListeners();

    unawaited(_runSmokingStageCommands());
  }

  Future<void> _runSmokingStageCommands() async {
    try {
      await _esp32Service.heaterOFF();

      await setHumidifier(true);

      debugPrint('SMOKING STAGE STARTED');
    } catch (e) {
      debugPrint('Smoking stage activation failed: $e');
    }
  }

  void _updateSmokingTimer() {
    if (smokingRemaining > 0) {
      smokingRemaining--;
    }

    if (smokingRemaining <= 0) {
      _startCoolingStage();
    }
  }

  //============================================================
  // COOLING STAGE
  //============================================================

  void _startCoolingStage() {
    if (!machineRunning || processStage != 'SMOKING') {
      return;
    }

    processStage = 'COOLING';

    fanOn = true;

    notifyListeners();

    unawaited(_runCoolingStageCommands());
  }

  Future<void> _runCoolingStageCommands() async {
    try {
      await setHumidifier(false);

      await setFan(true);

      await setExhaust(true);

      debugPrint('COOLING STAGE STARTED');
    } catch (e) {
      debugPrint('Cooling stage activation failed: $e');
    }
  }

  //============================================================
  // CHECK COOLING TEMPERATURE
  //============================================================

  void _checkCoolingTemperature() {
    if (!machineRunning || processStage != 'COOLING') {
      return;
    }

    if (!hasActualTemperature) return;

    if (currentTemperature! <= coolingTargetTemperature) {
      unawaited(_completeAtTargetTemperature());
    }
  }

  //============================================================
  // ESP32 STATUS
  //============================================================

  Future<void> checkEsp32Status() async {
    if (_checkingEsp32) return;

    _checkingEsp32 = true;

    try {
      final status = await _esp32Service.getStatus();

      esp32Connected = true;

      final esp32Running = status['systemRunning'] == true;

      esp32StartSource = status['startSource']?.toString() ?? 'NONE';

      // HEATER STATUS

      if (status['heaterStatusReceived'] is bool) {
        heaterStatusReceived = status['heaterStatusReceived'] == true;
      }

      if (status['heaterRunning'] is bool) {
        heaterOn = status['heaterRunning'] == true;
      }

      if (status['heaterFault'] is bool) {
        heaterFault = status['heaterFault'] == true;
      }

      if (status['heaterAutoMode'] is bool) {
        heaterAutoMode = status['heaterAutoMode'] == true;
      }

      // RELAY STATUS

      humidifierRunning = status['humidifierRunning'] == true;

      exhaustRunning = status['exhaustRunning'] == true;

      humidifierManualStop = status['humidifierManualStop'] == true;

      exhaustIN1Active = status['exhaustIN1Active'] == true;

      if (status['fanRunning'] is bool) {
        fanOn = status['fanRunning'] == true;
      }

      // TEMPERATURE

      if (status['temperatureReceived'] == true &&
          status['temperature'] is num) {
        final temperature = (status['temperature'] as num).toDouble();

        if (temperature.isFinite) {
          currentTemperature = temperature;
          _hasReceivedTemperature = true;
        }
      }

      // WEIGHT: GRAMS TO KILOGRAMS

      if (status['weightReceived'] == true && status['weightGrams'] is num) {
        final weight = (status['weightGrams'] as num).toDouble() / 1000.0;

        if (weight.isFinite && weight >= 0) {
          currentWeight = weight;
          _hasReceivedWeight = true;
        }
      }

      // CHAMBER MOISTURE: DHT22

      _updateChamberMoisture(status);

      // PHYSICAL START

      if (esp32Running && !machineRunning) {
        _lastEsp32SystemRunning = true;

        await _beginLocalProcess(startTime: DateTime.now());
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
        heaterOn = false;

        exhaustIN1Active = false;
      }

      // AUTOMATIC STAGE CHECKS

      if (machineRunning && isAutomaticMode) {
        _checkWaitingTemperature();

        _checkCoolingTemperature();
      }

      // CHART AND SENSOR HISTORY

      if (machineRunning) {
        _addChartPoint();

        if (_currentProcessId != null &&
            hasActualTemperature &&
            hasActualWeight &&
            currentWeight! > 0) {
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
      }

      // HEATER FAULT HANDLING

      if (machineRunning && heaterFault) {
        unawaited(_handleHeaterFault());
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

  //============================================================
  // HEATER FAULT HANDLING
  //============================================================

  Future<void> _handleHeaterFault() async {
    if (!machineRunning || _handlingEsp32Transition) {
      return;
    }

    _handlingEsp32Transition = true;

    try {
      debugPrint('HEATER FAULT DETECTED');

      await _esp32Service.systemOFF();

      _lastEsp32SystemRunning = false;

      finishProcess('FAULT');
    } catch (e) {
      debugPrint('Heater fault shutdown failed: $e');
    } finally {
      _handlingEsp32Transition = false;
    }
  }

  //============================================================
  // AUTOMATIC COMPLETION AT 25 C
  //============================================================

  Future<void> _completeAtTargetTemperature() async {
    if (!machineRunning || _handlingEsp32Transition) {
      return;
    }

    if (processStage != 'COOLING' ||
        !hasActualTemperature ||
        currentTemperature! > coolingTargetTemperature) {
      return;
    }

    _handlingEsp32Transition = true;

    try {
      try {
        await _esp32Service.fanOFF();
      } catch (e) {
        debugPrint('Fan shutdown failed: $e');
      }

      try {
        await _esp32Service.exhaustOFF();
      } catch (e) {
        debugPrint('Exhaust shutdown failed: $e');
      }

      try {
        await _esp32Service.humidifierOFF();
      } catch (e) {
        debugPrint('Humidifier shutdown failed: $e');
      }

      await _esp32Service.systemOFF();

      _lastEsp32SystemRunning = false;

      finishProcess('COMPLETED');
    } catch (e) {
      debugPrint('Automatic cooling shutdown failed: $e');
    } finally {
      _handlingEsp32Transition = false;
    }
  }

  //============================================================
  // ESP32 POLLING
  //============================================================

  void startEsp32Polling() {
    esp32PollingTimer?.cancel();

    checkEsp32Status();

    esp32PollingTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => checkEsp32Status(),
    );
  }

  //============================================================
  // HUMIDIFIER CONTROL
  //============================================================

  Future<void> setHumidifier(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    if (isAutomaticMode && turnOn && processStage != 'SMOKING') {
      throw Exception('Humidifier is controlled automatically during Smoking.');
    }

    await _sendRelayCommand(turnOn ? 'humidifier_on' : 'humidifier_off');
  }

  //============================================================
  // FAN CONTROL
  //============================================================

  Future<void> setFan(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    if (isAutomaticMode && processStage == 'DRYING' && turnOn) {
      throw Exception('Fan is unavailable during Drying.');
    }

    await _sendRelayCommand(turnOn ? 'fan_on' : 'fan_off');
  }

  //============================================================
  // EXHAUST CONTROL
  //============================================================

  Future<void> setExhaust(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    if (isAutomaticMode && processStage == 'DRYING' && turnOn) {
      throw Exception('Exhaust is unavailable during Drying.');
    }

    await _sendRelayCommand(turnOn ? 'exhaust_on' : 'exhaust_off');
  }

  //============================================================
  // HEATER CONTROL
  //============================================================

  Future<void> setHeater(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    if (isAutomaticMode) {
      throw Exception('Heater is automatically controlled in Automatic Mode.');
    }

    if (turnOn) {
      await _esp32Service.heaterON();
    } else {
      await _esp32Service.heaterOFF();
    }

    await checkEsp32Status();
  }

  Future<void> toggleHeater() async {
    if (isAutomaticMode && machineRunning) return;

    await setHeater(!heaterOn);
  }

  //============================================================
  // RELAY COMMAND HANDLER
  //============================================================

  Future<void> _sendRelayCommand(String command) async {
    if (_relayCommandInProgress) {
      throw Exception('Another relay command is in progress.');
    }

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

  //============================================================
  // CHART DATA
  //============================================================

  void _addChartPoint() {
    if (!hasActualTemperature ||
        !hasActualWeight ||
        currentTemperature == null ||
        currentWeight == null ||
        currentWeight! <= 0) {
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

  //============================================================
  // RESET AFTER PROCESS
  //============================================================

  void _resetAfterProcess(String finalStatus) {
    machineRunning = false;

    heaterOn = false;
    fanOn = false;

    heaterFault = finalStatus == 'FAULT';

    heaterIntervalFinished = false;
    dryingTargetReached = false;

    smokingRemaining = smokingDuration;

    humidifierRunning = false;
    exhaustRunning = false;

    humidifierManualStop = false;
    exhaustIN1Active = false;

    switch (finalStatus) {
      case 'COMPLETED':
        processStage = 'COMPLETED';
        break;

      case 'STOPPED':
        processStage = 'STOPPED';
        break;

      case 'FAULT':
        processStage = 'FAULT';
        break;

      default:
        processStage = 'IDLE';
    }

    processStartTime = null;

    temperatureData.clear();
    weightData.clear();
    chartLabels.clear();
  }

  //============================================================
  // FINISH PROCESS
  //============================================================

  ProcessRecord? finishProcess(String status) {
    if (!machineRunning) return null;

    final endTime = DateTime.now();
    final processId = _currentProcessId;

    final finalTemperature = currentTemperature ?? 0.0;

    final hasFinalWeight = hasActualWeight && currentWeight! > 0;

    final finalWeight = hasFinalWeight ? currentWeight! : initialWeight;

    final finalWeightLoss = hasFinalWeight
        ? max(0.0, initialWeight - finalWeight)
        : 0.0;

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
            weightLoss: finalWeightLoss,
            duration: elapsedSeconds,
            status: status,
          )
          .catchError((error) {
            debugPrint('Failed to finish process: $error');
          });
    }

    // STOPPED notification

    if (status == 'STOPPED') {
      _notificationService.cancelProcessDone();

      _notificationService.showProcessStopped(
        stopTime: endTime,
        durationSeconds: elapsedSeconds,
        finalTemperature: finalTemperature,
        finalWeight: finalWeight,
        weightLoss: finalWeightLoss,
      );
    }

    // COMPLETED notification

    if (status == 'COMPLETED') {
      _notificationService.cancelProcessDone();

      _notificationService.showProcessDone(
        endTime: endTime,
        durationSeconds: elapsedSeconds,
        finalTemperature: finalTemperature,
        finalWeight: finalWeight,
        weightLoss: finalWeightLoss,
      );
    }

    // FAULT notification

    if (status == 'FAULT') {
      _notificationService.cancelProcessDone();
    }

    _currentProcessId = null;

    processTimer?.cancel();
    sensorTimer?.cancel();

    processTimer = null;
    sensorTimer = null;

    _resetAfterProcess(status);

    notifyListeners();

    debugPrint('PROCESS FINISHED: $status');

    return record;
  }

  //============================================================
  // FAN TOGGLE - LEGACY UI SUPPORT
  //============================================================

  Future<void> toggleFan() async {
    if (!machineRunning) return;

    if (isAutomaticMode && processStage == 'DRYING') {
      return;
    }

    await setFan(!fanOn);
  }

  //============================================================
  // DELETE HISTORY
  //============================================================

  Future<void> deleteHistoryRecord(int processId) async {
    try {
      await _supabaseService.deleteProcess(processId);

      history.removeWhere((record) => record.processId == processId);

      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete process record: $e');
      rethrow;
    }
  }

  //============================================================
  // RESET SETTINGS
  //============================================================

  void resetSettings() {
    targetTemperature = automaticTargetTemperature;

    processDuration = 0;

    heaterIntervalDuration = defaultDryingDuration;
    heaterIntervalRemaining = defaultDryingDuration;

    heaterIntervalFinished = false;
    dryingTargetReached = false;

    smokingRemaining = smokingDuration;

    machineMode = 'Automatic';

    notifyListeners();
  }

  //============================================================
  // DISPOSE
  //============================================================

  @override
  void dispose() {
    processTimer?.cancel();
    sensorTimer?.cancel();
    esp32PollingTimer?.cancel();

    super.dispose();
  }
}
