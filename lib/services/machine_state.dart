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
  static const double reheatingTargetTemperature = 45.0;
  static const double coolingTargetTemperature = 35.0;
  static const double safetyCoolingTargetTemperature = 35.0;
  static const double heaterFaultTemperature = 110.0;

  static const int defaultDryingDuration = 5 * 60;
  static const int defaultSmokingDuration = 5 * 60;

  static const int minimumSmokingDuration = 60;
  static const int maximumSmokingDuration = 60 * 60;

  double targetTemperature = automaticTargetTemperature;
  int processDuration = 0;

  int heaterIntervalDuration = defaultDryingDuration;
  int heaterIntervalRemaining = defaultDryingDuration;

  bool heaterIntervalFinished = false;
  bool dryingTargetReached = false;

  int smokingIntervalDuration = defaultSmokingDuration;
  int smokingRemaining = defaultSmokingDuration;

  String machineMode = 'Automatic';
  String processStage = 'IDLE';

  String get stageDescription {
    switch (processStage) {
      case 'DRYING':
        return 'Drying at 90°C';
      case 'COOLING_TO_REHEAT':
        return 'Cooling before reheating';
      case 'REHEATING':
        return 'Reheating to 45°C';
      case 'SMOKING':
        return 'Smoking';
      case 'COOLING':
        return 'Final Cooling';
      case 'FAULT_COOLING':
        return 'Safety Cooling - Heater Fault';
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
          processStage == 'STOPPED' ||
          processStage == 'FAULT');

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

  bool safetyCoolingActive = false;

  bool _heaterFaultProcess = false;
  bool _faultCoolingReachedTarget = false;

  bool get faultCoolingMode => machineRunning && _heaterFaultProcess;

  bool _relayCommandInProgress = false;

  bool get relayControlsEnabled =>
      machineRunning && esp32Connected && !_relayCommandInProgress;

  bool get coolingMode => machineRunning && processStage == 'COOLING';

  bool get intermediateCoolingMode =>
      machineRunning && processStage == 'COOLING_TO_REHEAT';

  bool get reheatingMode => machineRunning && processStage == 'REHEATING';

  bool get smokingMode => machineRunning && processStage == 'SMOKING';

  bool get manualSmokingAvailable =>
      machineRunning &&
      isManualMode &&
      processStage == 'MANUAL' &&
      !_heaterFaultProcess;

  bool get coolingComplete =>
      !machineRunning &&
      processStage == 'COMPLETED' &&
      hasActualTemperature &&
      currentTemperature! <= coolingTargetTemperature;

  bool get isAutomaticMode => machineMode == 'Automatic';
  bool get isManualMode => machineMode == 'Manual';

  //============================================================
  // TIMERS
  //============================================================

  DateTime? processStartTime;

  Timer? processTimer;
  Timer? sensorTimer;
  Timer? esp32PollingTimer;

  int elapsedSeconds = 0;

  //============================================================
  // ACTUAL SMOKING RECORD
  //============================================================

  DateTime? smokingStartTime;
  DateTime? smokingEndTime;

  int? actualSmokingDurationSeconds;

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

  // Public getter for MonitoringPage.
  int? get currentProcessId => _currentProcessId;

  bool _savingSensorReading = false;
  bool _finishingProcess = false;

  bool _recordingSmokingStart = false;
  bool _recordingSmokingEnd = false;

  //============================================================
  // ESP32 CONNECTION
  //============================================================

  bool esp32Connected = false;

  String esp32StartSource = 'NONE';

  bool _checkingEsp32 = false;
  bool _handlingEsp32Transition = false;
  bool _startingProcess = false;

  bool _lastEsp32SystemRunning = false;

  bool _finalCoolingCommandSent = false;
  bool _finalCoolingCommandInProgress = false;

  bool _intermediateCoolingCommandsInProgress = false;
  bool _reheatingCommandsInProgress = false;
  bool _smokingCommandsInProgress = false;

  String _finishStatusAfterCooling = 'COMPLETED';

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
    if (initialWeight <= 0 || !hasWeightLossData) {
      return 0;
    }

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
  // DATABASE HELPERS
  //============================================================

  double _numberAsDouble(dynamic value, {double fallback = 0.0}) {
    if (value is num) {
      final result = value.toDouble();
      if (result.isFinite) return result;
    }

    return fallback;
  }

  int _numberAsInt(dynamic value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return fallback;
  }

  DateTime _dateTimeFromDatabase(dynamic value, {DateTime? fallback}) {
    if (value != null) {
      try {
        return DateTime.parse(value.toString()).toLocal();
      } catch (e) {
        debugPrint('Invalid database timestamp: $value');
      }
    }

    return fallback ?? DateTime.now();
  }

  //============================================================
  // RECORD ACTUAL SMOKING START
  //============================================================

  Future<void> _recordSmokingStart() async {
    if (smokingStartTime != null || _recordingSmokingStart) {
      return;
    }

    _recordingSmokingStart = true;

    final startTime = DateTime.now();

    smokingStartTime = startTime;
    smokingEndTime = null;
    actualSmokingDurationSeconds = null;

    final processId = _currentProcessId;

    try {
      if (processId == null) {
        debugPrint('SMOKING START: No Supabase process ID available.');
        return;
      }

      await _supabaseService.recordSmokingStart(
        processId: processId,
        smokingStartTime: startTime,
      );

      debugPrint('SMOKING START SAVED: Process=$processId, Start=$startTime');
    } catch (e) {
      debugPrint('SMOKING START SAVE ERROR: $e');
    } finally {
      _recordingSmokingStart = false;
      notifyListeners();
    }
  }

  //============================================================
  // RECORD ACTUAL SMOKING END
  //============================================================

  Future<void> _recordSmokingEnd() async {
    if (smokingStartTime == null ||
        smokingEndTime != null ||
        _recordingSmokingEnd) {
      return;
    }

    _recordingSmokingEnd = true;

    final endTime = DateTime.now();

    final actualDuration = max(
      0,
      endTime.difference(smokingStartTime!).inSeconds,
    );

    smokingEndTime = endTime;
    actualSmokingDurationSeconds = actualDuration;

    final processId = _currentProcessId;

    try {
      if (processId == null) {
        debugPrint('SMOKING END: No Supabase process ID available.');
        return;
      }

      await _supabaseService.recordSmokingEnd(
        processId: processId,
        smokingEndTime: endTime,
        actualSmokingDurationSeconds: actualDuration,
      );

      debugPrint(
        'SMOKING END SAVED: Process=$processId, '
        'End=$endTime, Duration=$actualDuration seconds',
      );
    } catch (e) {
      debugPrint('SMOKING END SAVE ERROR: $e');
    } finally {
      _recordingSmokingEnd = false;
      notifyListeners();
    }
  }

  //============================================================
  // RETRY SMOKING DATABASE RECORDS
  //============================================================

  Future<void> _retrySmokingDatabaseRecords() async {
    if (_currentProcessId == null) return;

    if (smokingStartTime != null) {
      try {
        await _supabaseService.recordSmokingStart(
          processId: _currentProcessId!,
          smokingStartTime: smokingStartTime!,
        );
      } catch (e) {
        debugPrint('SMOKING START RETRY ERROR: $e');
      }
    }

    if (smokingEndTime != null && actualSmokingDurationSeconds != null) {
      try {
        await _supabaseService.recordSmokingEnd(
          processId: _currentProcessId!,
          smokingEndTime: smokingEndTime!,
          actualSmokingDurationSeconds: actualSmokingDurationSeconds!,
        );
      } catch (e) {
        debugPrint('SMOKING END RETRY ERROR: $e');
      }
    }
  }

  //============================================================
  // SMOKING INTERVAL CONFIGURATION
  //============================================================

  void setSmokingInterval(int seconds) {
    if (seconds < minimumSmokingDuration || seconds > maximumSmokingDuration) {
      throw Exception('Smoking interval must be between 1 and 60 minutes.');
    }

    if (machineRunning && processStage == 'SMOKING') {
      throw Exception(
        'Cannot change smoking interval while smoking is active.',
      );
    }

    smokingIntervalDuration = seconds;
    smokingRemaining = seconds;

    notifyListeners();
  }

  //============================================================
  // LOAD HISTORY
  //============================================================

  Future<void> loadHistory() async {
    try {
      final records = await _supabaseService.fetchProcessHistory();

      history.clear();

      for (final row in records) {
        final startTime = _dateTimeFromDatabase(row['start_time']);

        final stopTime = _dateTimeFromDatabase(
          row['stop_time'],
          fallback: startTime,
        );

        final initial = _numberAsDouble(row['initial_weight']);

        final finalWeight = _numberAsDouble(
          row['final_weight'],
          fallback: initial,
        );

        final finalTemperature = _numberAsDouble(row['final_temperature']);

        history.add(
          ProcessRecord(
            processId: _numberAsInt(row['id']),
            date: startTime,
            startTime: startTime,
            endTime: stopTime,
            actualDurationSeconds: _numberAsInt(row['duration']),
            targetTemperature: _numberAsDouble(
              row['target_temperature'],
              fallback: automaticTargetTemperature,
            ),
            initialWeight: initial,
            finalWeight: finalWeight,
            finalTemperature: finalTemperature,
            mode: row['mode']?.toString() ?? 'Automatic',
            status: row['status']?.toString() ?? 'UNKNOWN',
            smokingStartTime: row['smoking_start_time'] != null
                ? _dateTimeFromDatabase(row['smoking_start_time'])
                : null,
            smokingEndTime: row['smoking_end_time'] != null
                ? _dateTimeFromDatabase(row['smoking_end_time'])
                : null,
            actualSmokingDurationSeconds:
                row['actual_smoking_duration_seconds'] != null
                ? _numberAsInt(row['actual_smoking_duration_seconds'])
                : null,
          ),
        );
      }

      notifyListeners();

      debugPrint('Loaded ${history.length} process history records.');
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
    int? smokingInterval,
  }) async {
    if (machineRunning || _startingProcess) return;

    if (heaterFault) {
      throw Exception(
        'Heater fault is still latched. '
        'Check the ESP32 and reset the fault before starting.',
      );
    }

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

    if (smokingInterval != null &&
        (smokingInterval < minimumSmokingDuration ||
            smokingInterval > maximumSmokingDuration)) {
      throw Exception('Smoking interval must be between 1 and 60 minutes.');
    }

    if (heaterInterval <= 0) {
      throw Exception('Drying duration must be greater than zero.');
    }

    if (duration < 0) {
      throw Exception('Invalid process duration.');
    }

    _startingProcess = true;

    bool faultDetectedDuringStart = false;
    bool localProcessStarted = false;

    try {
      await _esp32Service.systemON();

      final status = await _esp32Service.getStatus();

      faultDetectedDuringStart =
          status['heaterFault'] == true ||
          status['safetyCoolingActive'] == true;

      if (faultDetectedDuringStart) {
        heaterFault = true;

        throw Exception('Heater fault detected. The machine cannot start.');
      }

      if (status['systemRunning'] != true) {
        throw Exception('ESP32 did not confirm that the machine is running.');
      }

      _updateTemperatureFromStatus(status);
      _updateWeightFromStatus(status);
      _updateChamberMoisture(status);

      machineMode = mode;

      targetTemperature = mode == 'Automatic'
          ? automaticTargetTemperature
          : target;

      initialWeight = startingWeight;

      heaterIntervalDuration = heaterInterval;
      heaterIntervalRemaining = heaterIntervalDuration;

      heaterIntervalFinished = false;
      dryingTargetReached = false;

      if (smokingInterval != null) {
        smokingIntervalDuration = smokingInterval;
      }

      smokingRemaining = smokingIntervalDuration;

      processDuration = duration;
      elapsedSeconds = 0;

      _lastEsp32SystemRunning = true;

      esp32StartSource = status['startSource']?.toString() ?? 'APP';

      _finalCoolingCommandSent = false;
      _finalCoolingCommandInProgress = false;
      _finishStatusAfterCooling = 'COMPLETED';

      await _esp32Service.humidifierOFF();

      if (isAutomaticMode) {
        await _esp32Service.heaterAuto90();
      } else {
        await _esp32Service.heaterOFF();
      }

      await _beginLocalProcess(startTime: DateTime.now());

      localProcessStarted = machineRunning;

      await checkEsp32Status();
    } catch (_) {
      if (!faultDetectedDuringStart && !localProcessStarted) {
        try {
          await _esp32Service.heaterOFF();
          await _esp32Service.systemOFF();
        } catch (shutdownError) {
          debugPrint('Failed to shut down after start error: $shutdownError');
        }
      }

      if (!localProcessStarted) {
        _lastEsp32SystemRunning = false;
      }

      rethrow;
    } finally {
      _startingProcess = false;
    }
  }

  //============================================================
  // TEMPERATURE HANDLER
  //============================================================

  void _updateTemperatureFromStatus(Map<String, dynamic> status) {
    final received = status['temperatureReceived'] == true;
    final value = status['temperature'];

    if (!received || value is! num) {
      currentTemperature = null;
      _hasReceivedTemperature = false;
      return;
    }

    final temperature = value.toDouble();

    if (!temperature.isFinite) {
      currentTemperature = null;
      _hasReceivedTemperature = false;
      return;
    }

    currentTemperature = temperature;
    _hasReceivedTemperature = true;
  }

  //============================================================
  // SHUTDOWN TEMPERATURE HANDLER
  //============================================================

  bool _applyShutdownTemperature(Map<String, dynamic> status) {
    final received = status['shutdownTemperatureReceived'] == true;

    final value = status['shutdownTemperature'];

    if (!received || value is! num) {
      return false;
    }

    final temperature = value.toDouble();

    if (!temperature.isFinite) {
      return false;
    }

    currentTemperature = temperature;
    _hasReceivedTemperature = true;

    return true;
  }

  //============================================================
  // WEIGHT HANDLER
  //============================================================

  void _updateWeightFromStatus(Map<String, dynamic> status) {
    if (status['weightReceived'] != true || status['weightGrams'] is! num) {
      return;
    }

    final weight = (status['weightGrams'] as num).toDouble() / 1000.0;

    if (weight.isFinite && weight >= 0) {
      currentWeight = weight;
      _hasReceivedWeight = true;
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

    smokingRemaining = smokingIntervalDuration;

    smokingStartTime = null;
    smokingEndTime = null;
    actualSmokingDurationSeconds = null;

    _recordingSmokingStart = false;
    _recordingSmokingEnd = false;

    processStage = isAutomaticMode ? 'DRYING' : 'MANUAL';

    heaterOn = false;
    fanOn = false;
    humidifierRunning = false;
    exhaustRunning = false;

    safetyCoolingActive = false;

    _heaterFaultProcess = false;
    _faultCoolingReachedTarget = false;

    _finalCoolingCommandSent = false;
    _finalCoolingCommandInProgress = false;

    _intermediateCoolingCommandsInProgress = false;
    _reheatingCommandsInProgress = false;
    _smokingCommandsInProgress = false;

    _finishStatusAfterCooling = 'COMPLETED';

    temperatureData.clear();
    weightData.clear();
    chartLabels.clear();

    _currentProcessId = null;
    _savingSensorReading = false;
    _finishingProcess = false;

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
        dryingDurationSeconds: heaterIntervalDuration,
        smokingDurationSeconds: smokingIntervalDuration,
      );

      debugPrint(
        'SUPABASE PROCESS CREATED: ID=$_currentProcessId, '
        'Drying=${heaterIntervalDuration}s, '
        'Smoking=${smokingIntervalDuration}s',
      );
    } catch (e) {
      _currentProcessId = null;

      debugPrint('WARNING: Process is running without a Supabase record: $e');
    }
  }

  //============================================================
  // STOP PROCESS MANUALLY
  //============================================================

  Future<ProcessRecord?> stopProcess() async {
    if (!machineRunning) return null;

    if (_heaterFaultProcess || safetyCoolingActive) {
      throw Exception(
        'Cannot stop during safety cooling. '
        'Wait for the safety cooling sequence.',
      );
    }

    if (_handlingEsp32Transition) {
      throw Exception('Machine shutdown is already in progress.');
    }

    if (processStage == 'COOLING') {
      _finishStatusAfterCooling = 'STOPPED';
      notifyListeners();
      return null;
    }

    _finishStatusAfterCooling = 'STOPPED';

    await _startFinalCoolingStage();

    return null;
  }

  //============================================================
  // PROCESS TIMER
  //============================================================

  void _updateProcess() {
    if (!machineRunning) return;

    elapsedSeconds++;

    if (processStage == 'DRYING' && isAutomaticMode) {
      _updateDryingTimer();
    }

    if (processStage == 'SMOKING') {
      _updateSmokingTimer();
    }

    notifyListeners();
  }

  //============================================================
  // DRYING TIMER
  //============================================================

  void _updateDryingTimer() {
    if (!machineRunning || processStage != 'DRYING') {
      return;
    }

    if (!hasActualTemperature) return;

    if (!dryingTargetReached) {
      if (currentTemperature! >= automaticTargetTemperature) {
        dryingTargetReached = true;

        debugPrint(
          'DRYING TARGET REACHED: '
          '${currentTemperature!.toStringAsFixed(1)} C',
        );
      } else {
        return;
      }
    }

    if (heaterIntervalRemaining > 0) {
      heaterIntervalRemaining--;
    }

    if (heaterIntervalRemaining <= 0) {
      heaterIntervalRemaining = 0;
      heaterIntervalFinished = true;

      _startIntermediateCoolingStage();
    }
  }

  //============================================================
  // INTERMEDIATE COOLING
  //============================================================

  void _startIntermediateCoolingStage() {
    if (!machineRunning ||
        processStage != 'DRYING' ||
        _intermediateCoolingCommandsInProgress) {
      return;
    }

    processStage = 'COOLING_TO_REHEAT';

    heaterOn = false;
    fanOn = true;
    exhaustRunning = true;
    humidifierRunning = false;

    notifyListeners();

    unawaited(_runIntermediateCoolingCommands());
  }

  Future<void> _runIntermediateCoolingCommands() async {
    if (_intermediateCoolingCommandsInProgress) return;

    _intermediateCoolingCommandsInProgress = true;

    try {
      await _esp32Service.heaterOFF();
      await _esp32Service.humidifierOFF();

      await _esp32Service.fanON();
      await _esp32Service.exhaustON();

      debugPrint(
        'INTERMEDIATE COOLING STARTED. '
        'Heater OFF, Humidifier OFF, Fan ON, Exhaust ON.',
      );
    } catch (e) {
      debugPrint('Intermediate cooling command failed: $e');
    } finally {
      _intermediateCoolingCommandsInProgress = false;
      notifyListeners();

      // Recheck the latest available temperature only
      // after all cooling commands have finished.
      if (machineRunning && processStage == 'COOLING_TO_REHEAT') {
        _checkIntermediateCoolingTemperature();
      }
    }
  }

  void _checkIntermediateCoolingTemperature() {
    if (!machineRunning ||
        processStage != 'COOLING_TO_REHEAT' ||
        !hasActualTemperature ||
        _intermediateCoolingCommandsInProgress ||
        _reheatingCommandsInProgress) {
      return;
    }

    if (currentTemperature! <= coolingTargetTemperature) {
      _startReheatingStage();
    }
  }

  //============================================================
  // REHEATING
  //============================================================

  void _startReheatingStage() {
    if (!machineRunning ||
        processStage != 'COOLING_TO_REHEAT' ||
        _intermediateCoolingCommandsInProgress ||
        _reheatingCommandsInProgress) {
      return;
    }

    processStage = 'REHEATING';
    heaterOn = true;

    notifyListeners();

    unawaited(_runReheatingCommands());
  }

  Future<void> _runReheatingCommands() async {
    if (_reheatingCommandsInProgress) return;

    _reheatingCommandsInProgress = true;

    try {
      await _esp32Service.fanOFF();
      await _esp32Service.exhaustOFF();

      await _esp32Service.heaterAuto45();

      debugPrint('REHEATING STARTED. Target temperature: 45 C.');
    } catch (e) {
      debugPrint('Reheating command failed: $e');
    } finally {
      _reheatingCommandsInProgress = false;
      notifyListeners();

      if (machineRunning && processStage == 'REHEATING') {
        _checkReheatingTemperature();
      }
    }
  }

  void _checkReheatingTemperature() {
    if (!machineRunning ||
        processStage != 'REHEATING' ||
        !hasActualTemperature ||
        _reheatingCommandsInProgress ||
        _smokingCommandsInProgress) {
      return;
    }

    if (currentTemperature! >= reheatingTargetTemperature) {
      _startSmokingStage();
    }
  }

  //============================================================
  // MANUAL SMOKING
  //============================================================

  Future<void> startManualSmoking() async {
    if (!machineRunning || !isManualMode) {
      throw Exception('Start a Manual Mode process first.');
    }

    if (processStage != 'MANUAL') {
      throw Exception('Manual Smoking is not available at this stage.');
    }

    if (!hasActualTemperature) {
      throw Exception('Waiting for a valid temperature reading.');
    }

    if (_heaterFaultProcess || heaterFault) {
      throw Exception('Manual Smoking is disabled during a heater fault.');
    }

    if (_smokingCommandsInProgress) return;

    _smokingCommandsInProgress = true;

    try {
      await _esp32Service.heaterOFF();

      heaterOn = false;

      // Manual mode allows the humidifier command.
      await setHumidifier(true);

      processStage = 'SMOKING';
      smokingRemaining = smokingIntervalDuration;

      await _recordSmokingStart();

      notifyListeners();

      debugPrint(
        'MANUAL SMOKING STARTED: '
        '$smokingIntervalDuration seconds.',
      );
    } finally {
      _smokingCommandsInProgress = false;
      notifyListeners();
    }
  }

  Future<void> stopManualSmoking() async {
    if (!machineRunning || !isManualMode || processStage != 'SMOKING') {
      return;
    }

    await _startFinalCoolingStage();
  }

  //============================================================
  // AUTOMATIC SMOKING
  //============================================================

  void _startSmokingStage() {
    if (!machineRunning ||
        processStage != 'REHEATING' ||
        _reheatingCommandsInProgress ||
        _smokingCommandsInProgress) {
      return;
    }

    // Keep the stage at REHEATING while relay commands
    // are being executed. The smoking timer will not run yet.
    unawaited(_runSmokingStageCommands());
  }

  Future<void> _runSmokingStageCommands() async {
    if (_smokingCommandsInProgress ||
        !machineRunning ||
        processStage != 'REHEATING') {
      return;
    }

    _smokingCommandsInProgress = true;

    try {
      await _esp32Service.heaterOFF();

      if (!machineRunning ||
          _heaterFaultProcess ||
          processStage != 'REHEATING') {
        return;
      }

      heaterOn = false;

      // Permit this internal automatic transition to turn
      // on the humidifier while stage is still REHEATING.
      await setHumidifier(true);

      if (!machineRunning ||
          _heaterFaultProcess ||
          processStage != 'REHEATING') {
        await _esp32Service.humidifierOFF();
        return;
      }

      // Start the smoking stage and countdown only after
      // the heater and humidifier commands succeed.
      processStage = 'SMOKING';
      smokingRemaining = smokingIntervalDuration;

      await _recordSmokingStart();

      debugPrint(
        'AUTOMATIC SMOKING STARTED: '
        '$smokingIntervalDuration seconds.',
      );
    } catch (e) {
      debugPrint('Smoking stage activation failed: $e');
    } finally {
      _smokingCommandsInProgress = false;
      notifyListeners();
    }
  }

  //============================================================
  // SMOKING TIMER
  //============================================================

  void _updateSmokingTimer() {
    if (!machineRunning || processStage != 'SMOKING') {
      return;
    }

    if (smokingRemaining > 0) {
      smokingRemaining--;
    }

    if (smokingRemaining <= 0) {
      smokingRemaining = 0;
      unawaited(_startFinalCoolingStage());
    }
  }

  //============================================================
  // FINAL COOLING
  //============================================================

  Future<void> _startFinalCoolingStage() async {
    if (!machineRunning ||
        processStage == 'COMPLETED' ||
        processStage == 'FAULT_COOLING' ||
        _heaterFaultProcess ||
        processStage == 'COOLING' ||
        _finalCoolingCommandInProgress ||
        _finalCoolingCommandSent) {
      return;
    }

    // Lock the transition BEFORE awaiting any database
    // or network operation to prevent duplicate commands.
    _finalCoolingCommandInProgress = true;

    final wasSmoking = processStage == 'SMOKING';

    processStage = 'COOLING';

    heaterOn = false;
    fanOn = true;
    exhaustRunning = true;
    humidifierRunning = false;

    notifyListeners();

    try {
      if (wasSmoking) {
        await _recordSmokingEnd();
      }

      if (!machineRunning || _heaterFaultProcess || processStage != 'COOLING') {
        return;
      }

      // Master interprets systemOFF as START FINAL COOLING.
      // It does not immediately shut down the machine.
      await _esp32Service.systemOFF();

      _finalCoolingCommandSent = true;

      debugPrint(
        'FINAL COOLING COMMAND SENT. '
        'Waiting for Master shutdown confirmation at '
        '${coolingTargetTemperature.toStringAsFixed(0)} C.',
      );
    } catch (e) {
      _finalCoolingCommandSent = false;

      debugPrint('Failed to start ESP32 final cooling: $e');
    } finally {
      _finalCoolingCommandInProgress = false;
      notifyListeners();
    }
  }

  //============================================================
  // FINAL COOLING TEMPERATURE CHECK
  //============================================================

  void _checkCoolingTemperature() {
    if (!machineRunning || processStage != 'COOLING' || !hasActualTemperature) {
      return;
    }

    if (currentTemperature! <= coolingTargetTemperature) {
      debugPrint(
        'FINAL COOLING TARGET REACHED: '
        '${currentTemperature!.toStringAsFixed(1)} C. '
        'Waiting for Master shutdown confirmation.',
      );
    }
  }

  //============================================================
  // PART 2 CONTINUES BELOW
  //============================================================

  //============================================================
  // ESP32 STATUS
  //============================================================

  Future<void> checkEsp32Status() async {
    if (_checkingEsp32 || _handlingEsp32Transition) {
      return;
    }

    _checkingEsp32 = true;

    try {
      final status = await _esp32Service.getStatus();

      esp32Connected = true;

      final esp32Running = status['systemRunning'] == true;

      esp32StartSource = status['startSource']?.toString() ?? 'NONE';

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

      if (status['safetyCoolingActive'] is bool) {
        safetyCoolingActive = status['safetyCoolingActive'] == true;
      }

      humidifierRunning = status['humidifierRunning'] == true;

      exhaustRunning = status['exhaustRunning'] == true;

      humidifierManualStop = status['humidifierManualStop'] == true;

      exhaustIN1Active = status['exhaustIN1Active'] == true;

      if (status['fanRunning'] is bool) {
        fanOn = status['fanRunning'] == true;
      }

      _updateTemperatureFromStatus(status);
      _updateWeightFromStatus(status);
      _updateChamberMoisture(status);

      //========================================================
      // HEATER FAULT DETECTION
      //========================================================

      final bool faultReported = heaterFault || safetyCoolingActive;

      if (machineRunning && faultReported) {
        await _handleHeaterFault();
      }

      final bool masterConfirmedSafetyTarget =
          status['safetyCoolingTargetReached'] == true;

      if ((_heaterFaultProcess || faultReported) &&
          masterConfirmedSafetyTarget) {
        _faultCoolingReachedTarget = true;
      }

      //========================================================
      // SAFETY SHUTDOWN TEMPERATURE
      //========================================================

      if (_heaterFaultProcess &&
          !esp32Running &&
          status['shutdownComplete'] == true) {
        final hasShutdownTemperature = _applyShutdownTemperature(status);

        final reason = status['shutdownReason']?.toString();

        if (hasShutdownTemperature &&
            currentTemperature! <= safetyCoolingTargetTemperature &&
            (reason == 'SAFETY_COOLING' || masterConfirmedSafetyTarget)) {
          _faultCoolingReachedTarget = true;
        }
      }

      //========================================================
      // PHYSICAL START
      //========================================================

      if (esp32Running &&
          !machineRunning &&
          !_startingProcess &&
          !heaterFault &&
          !safetyCoolingActive) {
        _lastEsp32SystemRunning = true;

        await _beginLocalProcess(startTime: DateTime.now());
      }

      //========================================================
      // MASTER FINAL COOLING SHUTDOWN CONFIRMATION
      //========================================================

      if (!esp32Running &&
          machineRunning &&
          _lastEsp32SystemRunning &&
          !_heaterFaultProcess &&
          !safetyCoolingActive) {
        if (processStage == 'COOLING') {
          final shutdownComplete = status['shutdownComplete'] == true;

          final shutdownTemperatureReceived =
              status['shutdownTemperatureReceived'] == true;

          final shutdownReason = status['shutdownReason']?.toString();

          final hasShutdownTemperature = _applyShutdownTemperature(status);

          final validNormalShutdown =
              shutdownComplete &&
              shutdownTemperatureReceived &&
              hasShutdownTemperature &&
              shutdownReason == 'NORMAL_COOLING' &&
              currentTemperature! <= coolingTargetTemperature;

          if (validNormalShutdown) {
            _lastEsp32SystemRunning = false;

            debugPrint(
              'MASTER CONFIRMED FINAL COOLING COMPLETE: '
              '${currentTemperature!.toStringAsFixed(1)} C',
            );

            _handlingEsp32Transition = true;

            try {
              await finishProcess(_finishStatusAfterCooling);
            } finally {
              _handlingEsp32Transition = false;
            }
          } else {
            debugPrint(
              'Waiting for valid Master shutdown confirmation. '
              'shutdownComplete=$shutdownComplete, '
              'temperatureReceived=$shutdownTemperatureReceived, '
              'reason=$shutdownReason',
            );
          }
        } else if (!_heaterFaultProcess) {
          _lastEsp32SystemRunning = false;

          _handlingEsp32Transition = true;

          try {
            await finishProcess('STOPPED');
          } finally {
            _handlingEsp32Transition = false;
          }
        }
      }

      //========================================================
      // RESET LIVE RELAY DISPLAY WHEN SYSTEM IS OFF
      //========================================================

      if (!esp32Running) {
        humidifierRunning = false;
        exhaustRunning = false;
        fanOn = false;
        heaterOn = false;
        exhaustIN1Active = false;
      }

      //========================================================
      // AUTOMATIC STAGE CHECKS
      //========================================================

      if (machineRunning && !_heaterFaultProcess) {
        if (isAutomaticMode) {
          _checkIntermediateCoolingTemperature();
          _checkReheatingTemperature();
        }

        if (processStage == 'COOLING') {
          _checkCoolingTemperature();
        }
      }

      //========================================================
      // FINAL COOLING COMMAND RETRY
      //========================================================

      if (machineRunning &&
          processStage == 'COOLING' &&
          !_finalCoolingCommandSent &&
          !_finalCoolingCommandInProgress &&
          esp32Running &&
          !_heaterFaultProcess) {
        unawaited(_retryFinalCoolingCommand());
      }

      //========================================================
      // FAULT COOLING COMPLETION
      //========================================================

      if (_heaterFaultProcess &&
          !esp32Running &&
          status['shutdownComplete'] == true &&
          _faultCoolingReachedTarget &&
          machineRunning) {
        final hasShutdownTemperature = _applyShutdownTemperature(status);

        final reason = status['shutdownReason']?.toString();

        if (hasShutdownTemperature &&
            currentTemperature! <= safetyCoolingTargetTemperature &&
            reason == 'SAFETY_COOLING') {
          debugPrint(
            'SAFETY COOLING COMPLETE. '
            'Recording process as FAULT.',
          );

          _lastEsp32SystemRunning = false;

          _handlingEsp32Transition = true;

          try {
            await finishProcess('FAULT');
          } finally {
            _handlingEsp32Transition = false;
          }
        }
      }

      //========================================================
      // CHART AND SENSOR HISTORY
      //========================================================

      if (machineRunning) {
        _addChartPoint();
        await _saveCurrentSensorReading();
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
  // SAVE SENSOR READING
  //============================================================

  Future<void> _saveCurrentSensorReading() async {
    if (!machineRunning ||
        _currentProcessId == null ||
        _savingSensorReading ||
        !hasActualTemperature ||
        !hasActualWeight ||
        currentWeight! <= 0) {
      return;
    }

    _savingSensorReading = true;

    try {
      await _supabaseService.addSensorReading(
        processId: _currentProcessId!,
        temperature: currentTemperature!,
        weight: currentWeight!,
        humidity: hasActualChamberMoisture ? currentChamberMoisture : null,
        recordedAt: DateTime.now(),
      );
    } catch (e) {
      debugPrint('Failed to save sensor reading: $e');
    } finally {
      _savingSensorReading = false;
    }
  }

  //============================================================
  // RETRY FINAL COOLING COMMAND
  //============================================================

  Future<void> _retryFinalCoolingCommand() async {
    if (!machineRunning ||
        processStage != 'COOLING' ||
        _finalCoolingCommandSent ||
        _finalCoolingCommandInProgress ||
        _heaterFaultProcess) {
      return;
    }

    _finalCoolingCommandInProgress = true;

    try {
      debugPrint('Retrying ESP32 final cooling command...');

      await _esp32Service.systemOFF();

      _finalCoolingCommandSent = true;

      debugPrint('Final cooling retry successful.');
    } catch (e) {
      _finalCoolingCommandSent = false;

      debugPrint('Final cooling retry failed: $e');
    } finally {
      _finalCoolingCommandInProgress = false;
      notifyListeners();
    }
  }

  //============================================================
  // HEATER FAULT HANDLING
  //============================================================

  Future<void> _handleHeaterFault() async {
    if (!machineRunning || _heaterFaultProcess) {
      return;
    }

    debugPrint('HEATER FAULT DETECTED');

    final wasSmoking = processStage == 'SMOKING';

    // Activate local safety state BEFORE database operations.
    _heaterFaultProcess = true;
    heaterFault = true;

    processStage = 'FAULT_COOLING';

    heaterOn = false;
    fanOn = true;
    exhaustRunning = true;
    humidifierRunning = false;

    _faultCoolingReachedTarget = false;

    // Prevent normal cooling commands from continuing.
    _finalCoolingCommandSent = false;
    _finalCoolingCommandInProgress = false;

    notifyListeners();

    // Master firmware must independently enforce safety cooling.
    // This database operation must never delay the local fault state.
    if (wasSmoking) {
      await _recordSmokingEnd();
    }

    debugPrint(
      'SAFETY COOLING ACTIVE. '
      'Waiting for Master safety cooling confirmation.',
    );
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

    if (_heaterFaultProcess && turnOn) {
      throw Exception('Humidifier cannot be turned ON during safety cooling.');
    }

    if (processStage == 'COOLING' && turnOn) {
      throw Exception('Humidifier is unavailable during final cooling.');
    }

    if (isAutomaticMode &&
        turnOn &&
        processStage != 'SMOKING' &&
        !_smokingCommandsInProgress) {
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

    if (_heaterFaultProcess && !turnOn) {
      throw Exception('Fan cannot be turned OFF during safety cooling.');
    }

    if (processStage == 'COOLING' && !turnOn) {
      throw Exception(
        'Fan cannot be turned OFF before final cooling is complete.',
      );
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

    if (_heaterFaultProcess && !turnOn) {
      throw Exception('Exhaust cannot be turned OFF during safety cooling.');
    }

    if (processStage == 'COOLING' && !turnOn) {
      throw Exception(
        'Exhaust cannot be turned OFF before final cooling is complete.',
      );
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

    if (_heaterFaultProcess && turnOn) {
      throw Exception('Heater cannot be turned ON while a fault is latched.');
    }

    if (heaterFault && turnOn) {
      throw Exception('Heater fault is latched. Reset the fault first.');
    }

    if (isAutomaticMode) {
      throw Exception('Heater is automatically controlled in Automatic Mode.');
    }

    if (processStage == 'COOLING' && turnOn) {
      throw Exception('Heater cannot be turned ON during final cooling.');
    }

    if (processStage == 'COOLING_TO_REHEAT' && turnOn) {
      throw Exception(
        'Heater must remain OFF until temperature reaches '
        '${coolingTargetTemperature.toStringAsFixed(0)} C.',
      );
    }

    if (processStage == 'SMOKING' && turnOn) {
      throw Exception('Heater must remain OFF during Smoking.');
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
    safetyCoolingActive = false;

    _heaterFaultProcess = false;
    _faultCoolingReachedTarget = false;

    heaterIntervalFinished = false;
    dryingTargetReached = false;

    heaterIntervalRemaining = heaterIntervalDuration;
    smokingRemaining = smokingIntervalDuration;

    humidifierRunning = false;
    exhaustRunning = false;

    humidifierManualStop = false;
    exhaustIN1Active = false;

    _finalCoolingCommandSent = false;
    _finalCoolingCommandInProgress = false;

    _intermediateCoolingCommandsInProgress = false;
    _reheatingCommandsInProgress = false;
    _smokingCommandsInProgress = false;

    _finishStatusAfterCooling = 'COMPLETED';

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

    smokingStartTime = null;
    smokingEndTime = null;
    actualSmokingDurationSeconds = null;

    _recordingSmokingStart = false;
    _recordingSmokingEnd = false;

    temperatureData.clear();
    weightData.clear();
    chartLabels.clear();

    _savingSensorReading = false;
  }

  //============================================================
  // FINISH PROCESS
  //============================================================

  Future<ProcessRecord?> finishProcess(String status) async {
    if (!machineRunning || _finishingProcess) {
      return null;
    }

    if (_heaterFaultProcess && status != 'FAULT') {
      debugPrint(
        'Blocked process finish "$status": '
        'safety cooling is active.',
      );

      return null;
    }

    if (status == 'FAULT' && !_faultCoolingReachedTarget) {
      debugPrint(
        'Blocked FAULT completion: '
        'safety cooling target has not been confirmed.',
      );

      return null;
    }

    if (status == 'COMPLETED' &&
        (!hasActualTemperature ||
            currentTemperature! > coolingTargetTemperature)) {
      debugPrint(
        'Blocked COMPLETED status: '
        'final cooling target has not been confirmed.',
      );

      return null;
    }

    _finishingProcess = true;

    try {
      await _retrySmokingDatabaseRecords();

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
        smokingStartTime: smokingStartTime,
        smokingEndTime: smokingEndTime,
        actualSmokingDurationSeconds: actualSmokingDurationSeconds,
      );

      processTimer?.cancel();
      sensorTimer?.cancel();

      processTimer = null;
      sensorTimer = null;

      if (processId != null) {
        try {
          await _supabaseService.finishProcess(
            processId: processId,
            stopTime: endTime,
            finalTemperature: finalTemperature,
            finalWeight: finalWeight,
            weightLoss: finalWeightLoss,
            duration: elapsedSeconds,
            status: status,
          );

          debugPrint(
            'SUPABASE PROCESS UPDATE CONFIRMED: '
            'ID=$processId, Status=$status',
          );
        } catch (e) {
          debugPrint(
            'WARNING: Local process finished, '
            'but Supabase update failed: $e',
          );
        }
      } else {
        debugPrint(
          'WARNING: No Supabase process ID. '
          'This process cannot be saved to history.',
        );
      }

      history.insert(0, record);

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

      if (status == 'FAULT') {
        _notificationService.cancelProcessDone();

        _notificationService.showHeaterFault(
          detectedTime: endTime,
          temperature: finalTemperature,
        );
      }

      _currentProcessId = null;

      _resetAfterProcess(status);

      notifyListeners();

      debugPrint('PROCESS FINISHED: $status');

      return record;
    } finally {
      _finishingProcess = false;
    }
  }

  //============================================================
  // FAN TOGGLE - LEGACY UI SUPPORT
  //============================================================

  Future<void> toggleFan() async {
    if (!machineRunning) return;

    if (_heaterFaultProcess) {
      throw Exception('Fan control is locked during safety cooling.');
    }

    if (processStage == 'COOLING') {
      throw Exception('Fan is locked ON during final cooling.');
    }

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

    smokingIntervalDuration = defaultSmokingDuration;
    smokingRemaining = defaultSmokingDuration;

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
