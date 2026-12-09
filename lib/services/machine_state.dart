import 'machine_operation_recorder.dart';

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/process_record.dart';
import 'supabase_service.dart';
import 'local_process_backup.dart';
import 'notification_service.dart';
import 'esp32_service.dart';

class MachineState extends ChangeNotifier {
  //============================================================
  // PROCESS CONFIGURATION
  //============================================================

  static const double automaticTargetTemperature = 65.0;

  static const double coolingTargetTemperature = 35.0;

  static const double safetyCoolingTargetTemperature = 30.0;

  static const double heaterFaultTemperature = 110.0;

  static const int defaultDryingDuration = 900;

  static const int minimumDryingDuration = 1;

  static const int maximumDryingDuration = 18000;

  static const Duration temperatureTimeout = Duration(seconds: 6);

  static const Duration timerTimeout = Duration(seconds: 6);

  double targetTemperature = automaticTargetTemperature;

  int processDuration = 0;

  int heaterIntervalDuration = defaultDryingDuration;

  int heaterIntervalRemaining = defaultDryingDuration;

  bool heaterIntervalFinished = false;

  bool dryingTargetReached = false;

  String machineMode = 'Manual';

  String processStage = 'IDLE';

  // Preparation is a powered machine state, not an experiment.
  String preparationStage = 'NONE';
  bool physicalSystemOn = false;
  bool preparationSupported = false;
  bool get preparing => preparationStage != 'NONE';
  bool get poweredOrBusy =>
      machineRunning ||
      physicalSystemOn ||
      preparing ||
      _startingProcess ||
      _finishingProcess ||
      normalCoolingActive ||
      safetyCoolingActive;
  final LocalProcessBackup _localProcessBackup = LocalProcessBackup();
  String? historyBackupWarning;
  bool get canStartPreparedDrying =>
      preparationSupported &&
      esp32Connected &&
      physicalSystemOn &&
      preparationStage == 'READY' &&
      hasActualWeight &&
      currentWeight! >= 0.005 &&
      hasActualTemperature &&
      currentTemperature! >= minimumStartTemperature &&
      !heaterFault &&
      !heaterOn &&
      !c100ControllerPower &&
      !normalCoolingActive &&
      !safetyCoolingActive &&
      fanOn &&
      exhaustRunning;
  static const double minimumStartTemperature = 55.0;
  bool chamberStartFirmwareSupported = false;

  bool get chamberReady =>
      esp32Connected &&
      physicalSystemOn &&
      hasActualTemperature &&
      _lastTemperatureReceivedAt != null &&
      DateTime.now().difference(_lastTemperatureReceivedAt!) <
          temperatureTimeout &&
      currentTemperature! >= minimumStartTemperature &&
      currentTemperature! < heaterFaultTemperature &&
      !heaterFault &&
      !normalCoolingActive &&
      !safetyCoolingActive;

  bool get canStartFromChamber =>
      chamberReady &&
      !preparing &&
      !machineRunning &&
      !_esp32AutomaticProcessActive &&
      hasActualWeight &&
      currentWeight! >= 0.005 &&
      currentWeight! <= 100;

  Future<void> setMachinePower(bool turnOn) async {
    if (_disposed ||
        !esp32Connected ||
        _startingProcess ||
        _relayCommandInProgress ||
        _shutdownCommandInProgress ||
        _finishingProcess) {
      throw Exception('Machine control unavailable.');
    }
    if (turnOn) {
      if (heaterFault ||
          normalCoolingActive ||
          safetyCoolingActive ||
          machineRunning ||
          preparing) {
        throw Exception('Machine is busy or safety locked.');
      }
      await _sendRelayCommand('system_on');
      if (!physicalSystemOn) throw Exception('Machine ON not confirmed.');
      if (!_esp32AutomaticProcessActive) machineMode = 'Manual';
      notifyListeners();
      return;
    }
    if (safetyCoolingActive || heaterFault) {
      throw Exception('Safety cooling / fault. Check the physical machine.');
    }
    if (machineRunning) {
      await stopProcess();
      return;
    }
    if (preparing) {
      await cancelPreparation();
      return;
    }
    if (!physicalSystemOn || normalCoolingActive) return;
    if (heaterOn ||
        c100ControllerPower ||
        !hasActualTemperature ||
        currentTemperature! > coolingTargetTemperature) {
      await _sendRelayCommand('start_final_cooling');
      if (physicalSystemOn &&
          (!normalCoolingActive ||
              heaterOn ||
              c100ControllerPower ||
              !fanOn ||
              !exhaustRunning)) {
        throw Exception('Cooling / heater cutoff not confirmed.');
      }
    } else {
      await _sendRelayCommand('system_off');
      if (physicalSystemOn && !normalCoolingActive) {
        throw Exception('Machine OFF not confirmed.');
      }
    }
  }

  String get preparationMessage {
    if (!esp32Connected) return 'Connection lost. Check the physical machine.';
    if (heaterFault || safetyCoolingActive)
      return 'Safety cooling / fault. Check the machine.';
    if (normalCoolingActive) return 'Cooling after preparation cancellation.';
    switch (preparationStage) {
      case 'PREHEATING':
        return 'Preheating to the MAX6675 target. Keep the tray empty.';
      case 'STABILIZING':
        return 'Target reached. Heater off. Waiting for thermal and weight stability.';
      case 'TARE_REQUIRED':
        return 'Keep the tray empty and press the physical TARE button.';
      case 'TARING':
        return 'Taring. Keep the tray empty and still.';
      case 'LOAD_FISH':
        return 'Tare complete. Insert tinapa, close doors and wait for stable weight.';
      case 'READY':
        return 'Loaded weight stable. Confirm Start Drying.';
      default:
        return physicalSystemOn
            ? 'Standby. No drying record is running.'
            : 'System off.';
    }
  }

  //============================================================
  // MASTER HEATER TIMER
  //============================================================

  String heaterTimerMode = 'STANDBY';

  int heaterRemainingSeconds = 0;

  bool manualHeaterTimerActive = false;

  bool manualHeaterTimerFinished = false;

  int manualHeaterRemainingSeconds = 0;

  bool dryingTimerReceived = false;

  DateTime? _lastTimerReceivedAt;

  bool get hasActualHeaterTimer {
    if (!esp32Connected ||
        !dryingTimerReceived ||
        _lastTimerReceivedAt == null) {
      return false;
    }

    return DateTime.now().difference(_lastTimerReceivedAt!) < timerTimeout;
  }

  //============================================================
  // PROCESS STAGE DESCRIPTION
  //============================================================

  String get stageDescription {
    if (!machineRunning && (physicalSystemOn || preparing))
      return preparationMessage;
    if (machineRunning && !esp32Connected) {
      return 'Connection Lost';
    }

    switch (processStage) {
      case 'DRYING':
        if (!dryingTargetReached) {
          return 'Waiting for confirmed drying countdown';
        }

        return 'Drying Countdown';

      case 'COOLING':
        return 'Final Cooling to 35ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â°C';

      case 'FAULT_COOLING':
        return 'Safety Cooling - Heater Fault';

      case 'MANUAL':
        if (manualHeaterTimerActive) {
          return 'Manual Heater Running';
        }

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

  // All internal weight values are in kilograms.

  double? currentWeight;

  double initialWeight = 0.0;

  bool _hasReceivedTemperature = false;

  bool _hasReceivedWeight = false;

  DateTime? _lastTemperatureReceivedAt;

  double? _lastValidTemperature;

  double? _lastStableWeight;

  String weightStatus = 'WAITING';

  //============================================================
  // TEMPERATURE VALIDATION
  //============================================================

  bool get hasActualTemperature {
    if (!_hasReceivedTemperature ||
        currentTemperature == null ||
        !currentTemperature!.isFinite ||
        _lastTemperatureReceivedAt == null) {
      return false;
    }

    if (machineRunning) {
      return esp32Connected &&
          DateTime.now().difference(_lastTemperatureReceivedAt!) <
              temperatureTimeout;
    }

    return true;
  }

  //============================================================
  // WEIGHT VALIDATION
  //============================================================

  bool get hasActualWeight =>
      _hasReceivedWeight &&
      currentWeight != null &&
      currentWeight!.isFinite &&
      weightStatus == 'STABLE' &&
      (!machineRunning || esp32Connected);

  bool get weightUnstable => weightStatus == 'UNSTABLE';

  bool get weightTaring => weightStatus == 'TARING' || weightStatus == 'TARE';

  bool get weightSensorError =>
      weightStatus == 'ERROR' || weightStatus == 'NO_DATA';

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

  bool exhaustRunning = false;

  // Display-only elapsed time since first observed ON. Not hardware feedback.
  final Stopwatch _relayObservationClock = Stopwatch()..start();
  int? _lastRelayObservationMs;
  int? _fanObservedSinceMs;
  int? _exhaustObservedSinceMs;

  void _clearRelayObservation() {
    _lastRelayObservationMs = null;
    _fanObservedSinceMs = null;
    _exhaustObservedSinceMs = null;
  }

  void _observeRelayRunTimes(Map<String, dynamic> status) {
    final now = _relayObservationClock.elapsedMilliseconds;
    final previous = _lastRelayObservationMs;
    if (previous == null || now - previous >= timerTimeout.inMilliseconds) {
      _clearRelayObservation();
    }
    _lastRelayObservationMs = now;
    final powered = status['systemRunning'] == true;
    if (powered && status['fanRunning'] == true) {
      _fanObservedSinceMs ??= now;
    } else {
      _fanObservedSinceMs = null;
    }
    if (powered && status['exhaustRunning'] == true) {
      _exhaustObservedSinceMs ??= now;
    } else {
      _exhaustObservedSinceMs = null;
    }
  }

  String _formatObservedRelayTime(int? started, bool running) {
    final last = _lastRelayObservationMs;
    if (!esp32Connected ||
        last == null ||
        _relayObservationClock.elapsedMilliseconds - last >=
            timerTimeout.inMilliseconds) {
      return '--:--';
    }
    if (!running) return '00:00';
    if (started == null) return '--:--';
    return _formatSeconds((last - started) ~/ 1000);
  }

  String get formattedFanRunTime =>
      _formatObservedRelayTime(_fanObservedSinceMs, fanOn);

  String get formattedExhaustRunTime =>
      _formatObservedRelayTime(_exhaustObservedSinceMs, exhaustRunning);

  bool exhaustIN1Active = false;

  bool heaterFault = false;

  bool heaterStatusReceived = false;

  bool heaterAutoMode = false;

  bool c100ControllerPower = false;

  String heaterFaultReason = 'NONE';

  //============================================================
  // COOLING STATUS FROM MASTER
  //============================================================

  bool safetyCoolingActive = false;

  bool normalCoolingActive = false;

  bool safetyCoolingTargetReached = false;

  bool normalCoolingTargetReached = false;

  bool shutdownComplete = false;

  String shutdownReason = 'NONE';

  bool _heaterFaultProcess = false;

  bool _esp32AutomaticProcessActive = false;

  bool _relayCommandInProgress = false;

  bool get faultCoolingMode =>
      machineRunning && (_heaterFaultProcess || safetyCoolingActive);

  bool get relayControlsEnabled =>
      physicalSystemOn &&
      esp32Connected &&
      !_relayCommandInProgress &&
      !_startingProcess &&
      !_shutdownCommandInProgress;

  bool get coolingMode =>
      machineRunning && (processStage == 'COOLING' || normalCoolingActive);

  bool get coolingComplete =>
      !machineRunning &&
      processStage == 'COMPLETED' &&
      shutdownComplete &&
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

  // Flutter only tracks elapsed process time.
  // All heater countdowns are controlled by the Master.

  //============================================================
  // HISTORY AND CHART DATA
  //============================================================

  final List<ProcessRecord> history = [];

  final List<double> temperatureData = [];

  final List<double> weightData = [];

  final List<String> chartLabels = [];

  final SupabaseService _supabaseService = SupabaseService();

  final Esp32Service _esp32Service = Esp32Service();

  final NotificationService _notificationService = NotificationService.instance;

  int? _currentProcessId;

  int? get currentProcessId => _currentProcessId;

  bool _savingSensorReading = false;

  bool _creatingProcessRecord = false;

  bool _finishingProcess = false;

  DateTime? _lastSensorSaveTime;

  //============================================================
  // ESP32 CONNECTION
  //============================================================

  bool esp32Connected = false;

  String esp32StartSource = 'NONE';

  bool _checkingEsp32 = false;

  bool _startingProcess = false;

  bool _disposed = false;

  bool _finalCoolingCommandInProgress = false;

  bool _shutdownCommandInProgress = false;

  bool _faultCommandInProgress = false;

  bool _stopRequested = false;

  //============================================================
  // WEIGHT LOSS
  //============================================================

  double get weightLoss {
    if (!hasActualWeight || currentWeight! <= 0 || initialWeight <= 0) {
      return 0.0;
    }

    final loss = initialWeight - currentWeight!;

    return loss < 0 ? 0.0 : loss;
  }

  double get weightLossPercent {
    if (!hasWeightLossData || initialWeight <= 0) {
      return 0.0;
    }

    return (weightLoss / initialWeight) * 100.0;
  }

  //============================================================
  // FORMATTED VALUES
  //============================================================

  String _formatSeconds(int totalSeconds) {
    final safeSeconds = max(0, totalSeconds);

    final minutes = safeSeconds ~/ 60;

    final seconds = safeSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  //============================================================
  // ELAPSED PROCESS TIME
  //============================================================

  String get formattedTime {
    return _formatSeconds(elapsedSeconds);
  }

  String get formattedProcessDuration {
    final minutes = elapsedSeconds ~/ 60;

    final seconds = elapsedSeconds % 60;

    return '${minutes}m '
        '${seconds.toString().padLeft(2, '0')}s';
  }

  //============================================================
  // AUTOMATIC DRYING COUNTDOWN
  //============================================================

  String get formattedHeaterInterval {
    if (machineRunning && !hasActualHeaterTimer) {
      return '--:--';
    }

    if (machineRunning && isManualMode && manualHeaterTimerActive) {
      return _formatSeconds(manualHeaterRemainingSeconds);
    }

    return _formatSeconds(heaterIntervalRemaining);
  }

  //============================================================
  // MANUAL HEATER COUNTDOWN
  //============================================================

  String get formattedManualHeaterTime {
    if (!hasActualHeaterTimer) {
      return '--:--';
    }

    return _formatSeconds(manualHeaterRemainingSeconds);
  }

  //============================================================
  // UNIFIED HEATER TIMER
  //============================================================

  String get formattedHeaterTimer {
    if (!esp32Connected) return '--:--';
    if (!physicalSystemOn) return 'STANDBY';
    if (heaterFault || safetyCoolingActive) return 'HEATER CUTOFF';
    if (!hasActualHeaterTimer) return '--:--';
    switch (heaterTimerMode) {
      case 'MANUAL':
      case 'DRYING':
        return _formatSeconds(heaterRemainingSeconds);
      case 'WAITING':
        return 'WAITING 65 C';
      case 'COOLING':
        return 'COOLING';
      case 'FAULT':
        return 'HEATER CUTOFF';
      case 'DONE':
        return '00:00';
      case 'STANDBY':
        return 'STANDBY';
      default:
        return '--:--';
    }
  }

  //============================================================
  // HEATER TIMER DESCRIPTION
  //============================================================

  String get heaterTimerDescription {
    if (!machineRunning) {
      return 'Heater standby';
    }

    if (!hasActualHeaterTimer) {
      return 'Waiting for Master timer data';
    }

    switch (heaterTimerMode) {
      case 'MANUAL':
        return 'Manual heater countdown';

      case 'WAITING':
        return 'Waiting for chamber to reach 65ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â°C';

      case 'DRYING':
        return 'Automatic drying countdown';

      case 'COOLING':
        return 'Cooling to 35ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â°C';

      case 'FAULT':
        return 'Safety cooling to 30ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â°C';

      case 'DONE':
        return 'Manual heater timer finished';

      default:
        return 'Heater standby';
    }
  }

  //============================================================
  // FORMATTED CHAMBER TEMPERATURE
  //============================================================

  String get formattedTemperature {
    if (!esp32Connected) {
      return 'Disconnected';
    }

    if (!hasActualTemperature) {
      return 'No data';
    }

    return '${currentTemperature!.toStringAsFixed(2)}ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â°C';
  }

  //============================================================
  // FORMATTED WEIGHT - KILOGRAMS
  //============================================================

  String get formattedWeight {
    if (!esp32Connected) {
      return 'Disconnected';
    }

    if (weightUnstable) {
      return 'Unstable';
    }

    if (weightTaring) {
      return 'Taring...';
    }

    if (weightSensorError) {
      return 'Sensor error';
    }

    if (!hasActualWeight) {
      return 'No data';
    }

    return '${currentWeight!.toStringAsFixed(3)} kg';
  }

  //============================================================
  // FORMATTED WEIGHT - GRAMS
  //============================================================

  String get formattedWeightGrams {
    if (!esp32Connected) {
      return 'Disconnected';
    }

    if (weightUnstable) {
      return 'Unstable';
    }

    if (weightTaring) {
      return 'Taring...';
    }

    if (weightSensorError) {
      return 'Sensor error';
    }

    if (!hasActualWeight) {
      return 'No data';
    }

    final grams = currentWeight! * 1000.0;

    return '${grams.toStringAsFixed(2)} g';
  }

  //============================================================
  // PROCESS PROGRESS
  //============================================================

  double get progress {
    if (processStage == 'COMPLETED') {
      return 1.0;
    }

    if (isAutomaticMode && heaterIntervalDuration > 0) {
      final completed = heaterIntervalDuration - heaterIntervalRemaining;

      return (completed / heaterIntervalDuration).clamp(0.0, 1.0).toDouble();
    }

    if (processDuration <= 0) {
      return 0.0;
    }

    return (elapsedSeconds / processDuration).clamp(0.0, 1.0).toDouble();
  }

  //============================================================
  // CONSTRUCTOR
  //============================================================

  MachineState() {
    startEsp32Polling();
  }

  //============================================================
  // SAFE NOTIFICATION
  //============================================================

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  //============================================================
  // DATABASE HELPERS
  //============================================================

  double _numberAsDouble(dynamic value, {double fallback = 0.0}) {
    if (value is num) {
      final result = value.toDouble();

      if (result.isFinite) {
        return result;
      }
    }

    return fallback;
  }

  int _numberAsInt(dynamic value, {int fallback = 0}) {
    if (value is num && value.isFinite) {
      return value.toInt();
    }

    return fallback;
  }

  int? _validTimerInteger(
    dynamic value, {
    required int minimum,
    required int maximum,
  }) {
    if (value is! num || !value.isFinite) {
      return null;
    }

    final result = value.toInt();

    if (result != value || result < minimum || result > maximum) {
      return null;
    }

    return result;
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
  // LOAD PROCESS HISTORY
  //============================================================

  Future<void> loadHistory() async {
    List<ProcessRecord> backups = [];
    try {
      backups = await _localProcessBackup.load();
    } catch (e) {
      debugPrint('Local backup loading failed: $e');
    }
    if (_disposed) return;
    for (final record in backups) {
      if (!history.any((item) => item.processId == record.processId))
        history.add(record);
    }
    history.sort((a, b) => b.startTime.compareTo(a.startTime));
    notifyListeners();
    try {
      final records = await _supabaseService.fetchProcessHistory();

      if (_disposed) {
        return;
      }

      final localRecords = history.where((item) => item.processId < 0).toList();
      history.clear();
      history.addAll(localRecords);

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

        history.add(
          ProcessRecord(
            processId: _numberAsInt(row['id']),

            date: startTime,

            startTime: startTime,

            endTime: stopTime,

            actualDurationSeconds: _numberAsInt(row['duration']),

            dryingDurationSeconds: _numberAsInt(row['drying_duration_seconds']),

            targetTemperature: _numberAsDouble(
              row['target_temperature'],
              fallback: automaticTargetTemperature,
            ),

            initialWeight: initial,

            finalWeight: finalWeight,

            finalTemperature: _numberAsDouble(row['final_temperature']),

            mode: row['mode']?.toString() ?? 'Automatic',

            status: row['status']?.toString() ?? 'UNKNOWN',
          ),
        );
      }

      history.sort((a, b) => b.startTime.compareTo(a.startTime));
      notifyListeners();

      debugPrint(
        'Loaded ${history.length} '
        'process history records.',
      );
    } catch (e) {
      debugPrint('Failed to load process history: $e');
    }
  }

  //============================================================
  // RESET LIVE SENSOR VALUES
  //============================================================

  void _resetLiveSensors() {
    currentTemperature = null;

    currentWeight = null;

    _lastValidTemperature = null;

    _lastStableWeight = null;

    _hasReceivedTemperature = false;

    _hasReceivedWeight = false;

    _lastTemperatureReceivedAt = null;

    weightStatus = 'WAITING';
  }

  //============================================================
  // RESET HEATER TIMER VALUES
  //============================================================

  void _resetHeaterTimer() {
    heaterTimerMode = 'STANDBY';

    heaterRemainingSeconds = 0;

    manualHeaterTimerActive = false;

    manualHeaterTimerFinished = false;

    manualHeaterRemainingSeconds = 0;

    dryingTimerReceived = false;

    _lastTimerReceivedAt = null;

    heaterIntervalRemaining = heaterIntervalDuration;

    heaterIntervalFinished = false;

    dryingTargetReached = false;
  }

  //============================================================
  // CONNECTION FAILURE HANDLER
  //============================================================

  void _markConnectionLost() {
    _clearRelayObservation();
    esp32Connected = false;

    dryingTimerReceived = false;

    _lastTimerReceivedAt = null;

    _hasReceivedTemperature = false;

    _hasReceivedWeight = false;

    if (machineRunning) {
      currentTemperature = null;

      currentWeight = null;

      weightStatus = 'NO_DATA';
    }

    // Do not assume the heater or relays
    // have turned OFF after Wi-Fi loss.
    // Preserve their last reported state.

    notifyListeners();
  }

  //============================================================
  // UPDATE RELAY STATUS FROM MASTER
  //============================================================

  void _updateRelayStatus(Map<String, dynamic> status) {
    heaterOn = status['heaterRunning'] == true;

    heaterFault = status['heaterFault'] == true;

    heaterStatusReceived = status['heaterStatusReceived'] == true;

    heaterAutoMode = status['heaterAutoMode'] == true;

    c100ControllerPower = status['c100ControllerPower'] == true;

    heaterFaultReason = status['heaterFaultReason']?.toString() ?? 'NONE';

    fanOn = status['fanRunning'] == true;

    exhaustRunning = status['exhaustRunning'] == true;

    exhaustIN1Active = status['exhaustIN1Active'] == true;

    _esp32AutomaticProcessActive = status['automaticProcessActive'] == true;

    normalCoolingActive = status['normalCoolingActive'] == true;

    normalCoolingTargetReached = status['normalCoolingTargetReached'] == true;

    safetyCoolingActive = status['safetyCoolingActive'] == true;

    safetyCoolingTargetReached = status['safetyCoolingTargetReached'] == true;

    shutdownComplete = status['shutdownComplete'] == true;

    shutdownReason = status['shutdownReason']?.toString() ?? 'NONE';

    esp32StartSource = status['startSource']?.toString() ?? 'NONE';
  }

  //============================================================
  // MAX6675 TEMPERATURE HANDLER
  //============================================================

  void _updateTemperatureFromStatus(Map<String, dynamic> status) {
    if (status['systemRunning'] != true) {
      return;
    }

    final received = status['temperatureReceived'] == true;

    final sensorError = status['temperatureSensorError'] == true;

    final value = status['temperature'];

    if (!received || sensorError || value is! num) {
      currentTemperature = null;

      _hasReceivedTemperature = false;

      return;
    }

    final temperature = value.toDouble();

    if (!temperature.isFinite || temperature < 0 || temperature > 1023.75) {
      currentTemperature = null;

      _hasReceivedTemperature = false;

      return;
    }

    // Already calibrated by the ESP32 Slave.
    // Do not apply another offset in Flutter.

    currentTemperature = temperature;

    _lastValidTemperature = temperature;

    _hasReceivedTemperature = true;

    _lastTemperatureReceivedAt = DateTime.now();
  }

  //============================================================
  // HX711 WEIGHT HANDLER
  //============================================================

  void _updateWeightFromStatus(Map<String, dynamic> status) {
    if (status['systemRunning'] != true) {
      return;
    }

    weightStatus = status['weightStatus']?.toString() ?? 'WAITING';

    if (weightStatus == 'TARE') {
      weightStatus = 'TARING';
    }

    final received = status['weightReceived'] == true;

    final value = status['weightGrams'];

    // Reject all non-stable readings.

    if (!received || weightStatus != 'STABLE' || value is! num) {
      currentWeight = null;

      _hasReceivedWeight = false;

      return;
    }

    // Convert grams from ESP32 to kilograms.

    final weight = value.toDouble() / 1000.0;

    if (!weight.isFinite) {
      currentWeight = null;

      _hasReceivedWeight = false;

      weightStatus = 'ERROR';

      return;
    }

    currentWeight = weight;

    if (weight >= 0) _lastStableWeight = weight;

    _hasReceivedWeight = true;

    weightStatus = 'STABLE';
  }

  //============================================================
  // UPDATE MASTER HEATER TIMER
  //============================================================

  void _updateMasterHeaterTimer(Map<String, dynamic> status) {
    final systemRunning = status['systemRunning'] == true;

    if (!systemRunning) {
      heaterTimerMode = 'STANDBY';

      heaterRemainingSeconds = 0;

      manualHeaterTimerActive = false;

      manualHeaterRemainingSeconds = 0;

      dryingTimerReceived = false;

      _lastTimerReceivedAt = null;

      return;
    }

    final mode = status['heaterTimerMode']?.toString() ?? '';

    const supportedModes = {
      'STANDBY',
      'MANUAL',
      'WAITING',
      'DRYING',
      'COOLING',
      'FAULT',
      'DONE',
    };

    final remaining = _validTimerInteger(
      status['heaterRemainingSeconds'],

      minimum: 0,

      maximum: maximumDryingDuration,
    );

    if (!supportedModes.contains(mode) || remaining == null) {
      dryingTimerReceived = false;

      _lastTimerReceivedAt = null;

      return;
    }

    //==========================================================
    // MANUAL TIMER VALIDATION
    //==========================================================

    final manualRemaining = _validTimerInteger(
      status['manualC100RemainingSeconds'],

      minimum: 0,

      maximum: Esp32Service.manualHeaterDuration,
    );

    if (manualRemaining == null || status['manualC100TimerActive'] is! bool) {
      dryingTimerReceived = false;

      _lastTimerReceivedAt = null;

      return;
    }

    //==========================================================
    // AUTOMATIC TIMER VALIDATION
    //==========================================================

    final configuredDuration = _validTimerInteger(
      status['dryingDurationSeconds'],

      minimum: minimumDryingDuration,

      maximum: maximumDryingDuration,
    );

    final dryingRemaining = _validTimerInteger(
      status['dryingRemainingSeconds'],

      minimum: 0,

      maximum: maximumDryingDuration,
    );

    if (_esp32AutomaticProcessActive) {
      if (configuredDuration == null ||
          dryingRemaining == null ||
          dryingRemaining > configuredDuration ||
          status['dryingTimerStarted'] is! bool ||
          status['dryingTimerFinished'] is! bool) {
        dryingTimerReceived = false;

        _lastTimerReceivedAt = null;

        return;
      }
    }

    if (mode == 'MANUAL' && remaining > Esp32Service.manualHeaterDuration) {
      dryingTimerReceived = false;

      _lastTimerReceivedAt = null;

      return;
    }

    //==========================================================
    // SAVE TIMER STATE REPORTED BY MASTER
    //==========================================================

    heaterTimerMode = mode;

    heaterRemainingSeconds = remaining;

    manualHeaterTimerActive = status['manualC100TimerActive'] == true;

    manualHeaterTimerFinished = status['manualHeaterTimerFinished'] == true;

    manualHeaterRemainingSeconds = manualRemaining;

    if (_esp32AutomaticProcessActive &&
        configuredDuration != null &&
        dryingRemaining != null) {
      heaterIntervalDuration = configuredDuration;

      heaterIntervalRemaining = dryingRemaining;

      dryingTargetReached = status['dryingTimerStarted'] == true;

      heaterIntervalFinished = status['dryingTimerFinished'] == true;
    }

    dryingTimerReceived = true;

    _lastTimerReceivedAt = DateTime.now();

    // No local decrement is performed here.
    // Master controls all remaining seconds.
  }

  //============================================================
  // MASTER HISTORICAL SENSOR SNAPSHOTS
  //============================================================

  void _updateHistoricalSnapshots(Map<String, dynamic> status) {
    final temperature = status['lastValidTemperature'];

    final weight = status['lastStableWeightGrams'];

    if (temperature is num) {
      final value = temperature.toDouble();

      if (value.isFinite && value >= 0 && value <= 1023.75) {
        _lastValidTemperature = value;
      }
    }

    if (weight is num) {
      final value = weight.toDouble() / 1000.0;

      if (value.isFinite && value >= 0) {
        _lastStableWeight = value;
      }
    }

    // These values are historical snapshots.
    // They are not accepted as new live readings.
  }

  //============================================================
  // SYNCHRONIZE COMPLETE ESP32 STATUS
  //============================================================

  DateTime? _lastLiveDiagnosticSave;
  bool _savingLiveDiagnostic = false;

  Future<void> _logLiveDiagnostic(Map<String, dynamic> status) async {
    if (_disposed || _savingLiveDiagnostic || status['systemRunning'] != true) {
      return;
    }

    final now = DateTime.now();

    if (_lastLiveDiagnosticSave != null &&
        now.difference(_lastLiveDiagnosticSave!) < const Duration(seconds: 5)) {
      return;
    }

    _lastLiveDiagnosticSave = now;

    final temperature = status['temperature'];
    final weight = status['weightGrams'];

    debugPrint(
      'LIVE RECORDING CHECK: '
      'Temperature=$temperature, '
      'Weight=$weight, '
      'Status=${status['weightStatus']}',
    );

    if (status['temperatureReceived'] != true ||
        status['temperatureSensorError'] == true ||
        status['weightReceived'] != true ||
        status['weightStatus'] != 'STABLE' ||
        temperature is! num ||
        weight is! num ||
        !temperature.isFinite ||
        !weight.isFinite) {
      debugPrint('LIVE RECORDING SKIPPED: Invalid sensor readings');
      return;
    }

    _savingLiveDiagnostic = true;

    try {
      await _supabaseService.saveLiveDiagnostic(
        temperature: temperature.toDouble(),
        weightGrams: weight.toDouble(),
        weightStatus: 'STABLE',
      );
    } catch (e) {
      debugPrint('SUPABASE LIVE ERROR: $e');
    } finally {
      _savingLiveDiagnostic = false;
    }
  }

  final MachineOperationRecorder _operationRecorder =
      MachineOperationRecorder();

  Future<double> confirmOperationFishWeight({required bool initial}) async {
    if (_disposed || !esp32Connected) {
      throw StateError('Connect to the ESP32 first.');
    }
    // Read only. No heater, relay, or machine commands are sent.
    final status = await _esp32Service.getStatus();
    if (_disposed) throw StateError('Machine state was closed.');
    return await _operationRecorder.confirmWeight(status, initial: initial);
  }

  void _applyStatus(Map<String, dynamic> status) {
    _observeRelayRunTimes(status);
    try {
      _operationRecorder.observe(status);
    } catch (e) {
      debugPrint('MACHINE OPERATION OBSERVATION ERROR: $e');
    }
    // Continuous diagnostic writes disabled; operation events are recorded instead.
    esp32Connected = true;
    physicalSystemOn = status['systemRunning'] == true;
    preparationSupported = status['preparationStage'] is String;
    chamberStartFirmwareSupported =
        status['minimumStartTemperature'] == minimumStartTemperature;
    final previousPreparation = preparationStage;
    preparationStage = physicalSystemOn
        ? status['preparationStage']?.toString() ?? 'NONE'
        : 'NONE';
    _updateRelayStatus(status);
    final readinessTarget = status['preheatTargetTemperature'];
    if ((preparing || status['automaticProcessActive'] == true) &&
        readinessTarget is num &&
        readinessTarget.isFinite) {
      targetTemperature = readinessTarget.toDouble();
    }
    final configured = status['preparationDurationSeconds'];
    if (preparing && configured is num) {
      heaterIntervalDuration = configured.toInt();
      heaterIntervalRemaining = heaterIntervalDuration;
    }
    if (previousPreparation != preparationStage &&
        !heaterFault &&
        !safetyCoolingActive &&
        (preparationStage == 'TARE_REQUIRED' ||
            preparationStage == 'LOAD_FISH' ||
            preparationStage == 'READY' ||
            preparationStage == 'STABILIZING')) {
      unawaited(
        _notificationService
            .showPreparationPrompt(
              title: preparationStage == 'TARE_REQUIRED'
                  ? 'TINAPA: Press tare'
                  : preparationStage == 'LOAD_FISH'
                  ? 'TINAPA: Insert fish'
                  : preparationStage == 'READY'
                  ? 'TINAPA: Ready to dry'
                  : 'TINAPA: Target reached',
              body: preparationMessage,
            )
            .catchError((Object e) {
              debugPrint('Preparation notification failed: $e');
            }),
      );
    }

    _updateTemperatureFromStatus(status);

    _updateWeightFromStatus(status);

    _updateMasterHeaterTimer(status);

    if (status['systemRunning'] != true && machineRunning) {
      _updateHistoricalSnapshots(status);
    }
  }

  //============================================================
  // WAIT FOR VALID TEMPERATURE
  //============================================================

  Future<Map<String, dynamic>> _waitForValidTemperature() async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));

    while (!_disposed && DateTime.now().isBefore(deadline)) {
      final status = await _esp32Service.getStatus();

      _applyStatus(status);

      if (status['systemRunning'] != true) {
        throw Exception('ESP32 stopped during startup.');
      }

      if (heaterFault || safetyCoolingActive) {
        throw Exception('Heater fault detected during startup.');
      }

      if (hasActualTemperature) {
        if (currentTemperature! >= heaterFaultTemperature) {
          throw Exception('Chamber temperature is too high.');
        }

        return status;
      }

      await Future.delayed(const Duration(milliseconds: 500));
    }

    throw Exception('Waiting for a valid chamber temperature.');
  }

  //============================================================
  // START PROCESS
  //============================================================

  Future<void> prepareAutomatic({
    required double target,
    required int duration,
  }) async {
    if (_disposed || _startingProcess || machineRunning || preparing) return;
    if (!esp32Connected || heaterFault || !preparationSupported) {
      throw Exception(
        'Updated Master firmware and a fault-free connection are required.',
      );
    }
    if (!target.isFinite ||
        target < 30 ||
        target >= heaterFaultTemperature ||
        duration < minimumDryingDuration ||
        duration > maximumDryingDuration) {
      throw Exception('Invalid readiness target or drying duration.');
    }
    _startingProcess = true;
    notifyListeners();
    try {
      while (_checkingEsp32 && !_disposed) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      if (_disposed) return;
      var status = await _esp32Service.getStatus();
      _applyStatus(status);
      if (!preparationSupported ||
          preparing ||
          heaterFault ||
          normalCoolingActive ||
          safetyCoolingActive ||
          status['automaticProcessActive'] == true ||
          heaterOn) {
        throw Exception('Machine must be idle.');
      }
      if (!physicalSystemOn) await _esp32Service.systemON();
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      var ready = false;
      while (!_disposed && DateTime.now().isBefore(deadline)) {
        status = await _esp32Service.getStatus();
        _applyStatus(status);
        if (!physicalSystemOn ||
            heaterFault ||
            normalCoolingActive ||
            safetyCoolingActive) {
          throw Exception('Startup interrupted.');
        }
        if (hasActualTemperature &&
            hasActualWeight &&
            !heaterOn &&
            !c100ControllerPower) {
          ready = true;
          break;
        }
        await Future.delayed(const Duration(milliseconds: 500));
      }
      if (!ready || _disposed)
        throw Exception('Wait for valid temperature and tare completion.');
      await _esp32Service.prepareDrying(target, duration);
      status = await _esp32Service.getStatus();
      _applyStatus(status);
      if (!preparing)
        throw Exception('Preparation was not confirmed by Master.');
      machineMode = 'Automatic';
      initialWeight = 0;
    } finally {
      _startingProcess = false;
      notifyListeners();
      if (!_disposed) unawaited(checkEsp32Status());
    }
  }

  Future<void> cancelPreparation() async {
    if (!esp32Connected || !preparing || _startingProcess) return;
    _startingProcess = true;
    notifyListeners();
    try {
      await _esp32Service.cancelPreparation();
      _applyStatus(await _esp32Service.getStatus());
    } finally {
      _startingProcess = false;
      notifyListeners();
      if (!_disposed) unawaited(checkEsp32Status());
    }
  }

  Future<void> startPreparedDrying() async {
    if (_disposed ||
        _startingProcess ||
        machineRunning ||
        !canStartPreparedDrying) {
      throw Exception('Wait for stable loaded weight and confirmed tare.');
    }
    _startingProcess = true;
    notifyListeners();
    try {
      while (_checkingEsp32 && !_disposed) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      if (_disposed) return;
      var status = await _esp32Service.getStatus();
      _applyStatus(status);
      if (!canStartPreparedDrying)
        throw Exception('Loaded weight is no longer ready.');
      final duration = status['preparationDurationSeconds'];
      if (duration is! num ||
          !duration.isFinite ||
          duration.toInt() != duration ||
          duration.toInt() < minimumDryingDuration ||
          duration.toInt() > maximumDryingDuration) {
        throw Exception('Invalid Master duration.');
      }
      await _esp32Service.sendCommand(
        'automatic_process_start:${duration.toInt()}',
      );
      status = await _esp32Service.getStatus();
      _applyStatus(status);
      final measured = status['confirmedInitialWeightGrams'];
      if (status['automaticProcessActive'] != true ||
          status['dryingTimerStarted'] != true ||
          status['heaterFault'] == true ||
          measured is! num ||
          !measured.isFinite ||
          measured <= 0) {
        throw Exception(
          'Master did not confirm drying and initial weight. Check machine status.',
        );
      }
      initialWeight = measured.toDouble() / 1000.0;
      machineMode = 'Automatic';
      processDuration = 0;
      heaterIntervalDuration = duration.toInt();
      _beginLocalProcess(startTime: DateTime.now());
      _applyStatus(status);
      _syncProcessStage();
      unawaited(_createProcessRecord());
    } finally {
      _startingProcess = false;
      notifyListeners();
      if (!_disposed) unawaited(checkEsp32Status());
    }
  }

  Future<void> startProcess({
    required double target,

    required int duration,

    required int heaterInterval,

    required String mode,

    required double startingWeight,
  }) async {
    if (_disposed || machineRunning || _startingProcess || _finishingProcess) {
      return;
    }

    if (heaterFault) {
      throw Exception(
        'Heater fault is still latched. '
        'Inspect and reset the physical machine.',
      );
    }

    if (!esp32Connected) {
      throw Exception('ESP32 is not connected.');
    }

    if (!canStartFromChamber ||
        (mode == 'Automatic' && !chamberStartFirmwareSupported)) {
      throw Exception(
        'Wait for 55 C, stable weight and compatible Master firmware.',
      );
    }

    if (mode != 'Automatic' && mode != 'Manual') {
      throw Exception('Invalid machine mode.');
    }

    if (!startingWeight.isFinite ||
        startingWeight <= 0 ||
        startingWeight > 100) {
      throw Exception('Invalid initial fish weight.');
    }

    if (!target.isFinite || target <= 0 || target >= heaterFaultTemperature) {
      throw Exception('Invalid target temperature.');
    }

    if (heaterInterval < minimumDryingDuration ||
        heaterInterval > maximumDryingDuration) {
      throw Exception(
        'Drying duration must be between '
        '1 second and 300 minutes.',
      );
    }

    if (duration < 0) {
      throw Exception('Invalid process duration.');
    }

    _startingProcess = true;

    notifyListeners();

    try {
      // Wait for any active status poll to finish.
      // Prevent startup and polling from
      // processing conflicting snapshots.

      while (_checkingEsp32 && !_disposed) {
        await Future.delayed(const Duration(milliseconds: 50));
      }

      if (_disposed) {
        return;
      }

      if (machineRunning) {
        throw Exception('The machine is already running.');
      }

      final preStartStatus = await _esp32Service.getStatus();

      _applyStatus(preStartStatus);

      if (!canStartFromChamber ||
          (mode == 'Automatic' && !chamberStartFirmwareSupported)) {
        throw Exception(
          'Fresh Master status does not confirm safe start at 55 C.',
        );
      }

      machineMode = mode;

      targetTemperature = mode == 'Automatic'
          ? automaticTargetTemperature
          : target;

      initialWeight = mode == 'Automatic' ? currentWeight! : startingWeight;

      heaterIntervalDuration = heaterInterval;

      processDuration = duration;

      elapsedSeconds = 0;

      _resetHeaterTimer();

      // System power was already confirmed by the Master.
      Map<String, dynamic> confirmedStatus;

      //========================================================
      // AUTOMATIC PROCESS START
      //========================================================

      if (isAutomaticMode) {
        // Send the configured duration directly
        // to the ESP32 Master.
        //
        // Example:
        // automatic_process_start:900

        await _esp32Service.sendCommand(
          'automatic_process_start:$heaterInterval',
        );

        confirmedStatus = await _esp32Service.getStatus();

        _applyStatus(confirmedStatus);

        if (confirmedStatus['systemRunning'] != true ||
            confirmedStatus['automaticProcessActive'] != true ||
            confirmedStatus['heaterRunning'] != true ||
            confirmedStatus['heaterFault'] == true ||
            confirmedStatus['fanRunning'] != true ||
            confirmedStatus['exhaustRunning'] != true) {
          throw Exception('ESP32 did not confirm automatic startup.');
        }

        final measured = confirmedStatus['confirmedInitialWeightGrams'];
        if (confirmedStatus['dryingTimerStarted'] != true ||
            measured is! num ||
            !measured.isFinite ||
            measured < 5 ||
            measured > 100000) {
          throw Exception(
            'Master did not confirm the drying countdown and initial weight.',
          );
        }
        initialWeight = measured.toDouble() / 1000.0;

        if (!hasActualHeaterTimer || heaterIntervalDuration != heaterInterval) {
          throw Exception(
            'Master drying timer was not confirmed. '
            'Check ESP32 firmware compatibility.',
          );
        }
      }
      //========================================================
      // MANUAL PROCESS START
      //========================================================
      else {
        await _esp32Service.heaterOFF();

        confirmedStatus = await _esp32Service.getStatus();

        _applyStatus(confirmedStatus);

        if (confirmedStatus['systemRunning'] != true ||
            confirmedStatus['heaterRunning'] != false ||
            confirmedStatus['c100ControllerPower'] != false ||
            confirmedStatus['automaticProcessActive'] == true ||
            confirmedStatus['heaterFault'] == true) {
          throw Exception('ESP32 did not confirm manual startup.');
        }
      }

      //========================================================
      // START LOCAL MONITORING AND DATABASE RECORD
      //========================================================

      _beginLocalProcess(startTime: DateTime.now());

      _applyStatus(confirmedStatus);

      _syncProcessStage();

      unawaited(_createProcessRecord());

      notifyListeners();
    } catch (e) {
      debugPrint('Process startup failed: $e');

      // Do not leave an uncertain heating session
      // running after a failed startup.

      try {
        final status = await _esp32Service.getStatus();

        _applyStatus(status);

        if (status['systemRunning'] == true && !machineRunning) {
          await _esp32Service.sendCommand('start_final_cooling');
        }
      } catch (shutdownError) {
        debugPrint(
          'Startup safety command unconfirmed: '
          '$shutdownError',
        );
      }

      rethrow;
    } finally {
      _startingProcess = false;

      notifyListeners();

      if (!_disposed) {
        unawaited(checkEsp32Status());
      }
    }
  }

  //============================================================
  // BEGIN LOCAL PROCESS
  //============================================================

  void _beginLocalProcess({required DateTime startTime}) {
    if (machineRunning) {
      return;
    }

    processStartTime = startTime;

    elapsedSeconds = 0;

    machineRunning = true;

    processStage = isAutomaticMode ? 'DRYING' : 'MANUAL';

    _heaterFaultProcess = false;

    _stopRequested = false;

    _finalCoolingCommandInProgress = false;

    _shutdownCommandInProgress = false;

    _faultCommandInProgress = false;

    _currentProcessId = null;

    _savingSensorReading = false;

    _lastSensorSaveTime = null;

    temperatureData.clear();

    weightData.clear();

    chartLabels.clear();

    //==========================================================
    // LOCAL ELAPSED PROCESS TIME
    //==========================================================

    processTimer?.cancel();

    processTimer = Timer.periodic(
      const Duration(seconds: 1),

      (_) => _updateProcess(),
    );

    // ESP32 status polling is already active.
    // No duplicate sensor polling timer is needed.

    sensorTimer?.cancel();

    sensorTimer = null;

    _addChartPoint();

    notifyListeners();
  }

  //============================================================
  // CREATE SUPABASE PROCESS RECORD
  //============================================================

  Future<void> _createProcessRecord() async {
    debugPrint('========== PROCESS DIAGNOSTIC ==========');
    debugPrint('machineRunning=$machineRunning');
    debugPrint('physicalSystemOn=$physicalSystemOn');
    debugPrint('currentProcessId=$_currentProcessId');
    debugPrint('creatingProcess=$_creatingProcessRecord');
    debugPrint('processStartTime=$processStartTime');
    debugPrint('initialWeight=$initialWeight');
    debugPrint('currentWeight=$currentWeight');
    debugPrint('weightStatus=$weightStatus');
    debugPrint('machineMode=$machineMode');
    debugPrint('========================================');
    if (!machineRunning ||
        _currentProcessId != null ||
        _creatingProcessRecord ||
        processStartTime == null ||
        initialWeight <= 0) {
      return;
    }

    _creatingProcessRecord = true;

    try {
      final id = await _supabaseService.createProcess(
        startTime: processStartTime!,

        targetTemperature: targetTemperature,

        initialWeight: initialWeight,

        duration: processDuration,

        mode: machineMode,

        dryingDurationSeconds: heaterIntervalDuration,

        // Retained temporarily for compatibility
        // with the current Supabase service.
        // There is no smoking process.
      );

      _currentProcessId = id;

      debugPrint('SUPABASE PROCESS CREATED: ID=$id');
    } catch (e) {
      debugPrint('Process record creation failed: $e');
    } finally {
      _creatingProcessRecord = false;

      notifyListeners();
    }
  }

  //============================================================
  // LOCAL PROCESS TIMER
  //============================================================

  void _updateProcess() {
    if (!machineRunning || processStartTime == null) {
      return;
    }

    elapsedSeconds = max(
      0,

      DateTime.now().difference(processStartTime!).inSeconds,
    );

    // DO NOT decrement heaterIntervalRemaining.
    //
    // DO NOT decrement manualHeaterRemainingSeconds.
    //
    // Both countdowns come from the ESP32 Master.

    notifyListeners();
  }

  //============================================================
  // SYNCHRONIZE PROCESS STAGE FROM MASTER
  //============================================================

  void _syncProcessStage() {
    if (!machineRunning) {
      return;
    }

    //==========================================================
    // HEATER FAULT HAS HIGHEST PRIORITY
    //==========================================================

    if (heaterFault || safetyCoolingActive || heaterTimerMode == 'FAULT') {
      _heaterFaultProcess = true;

      processStage = 'FAULT_COOLING';

      return;
    }

    //==========================================================
    // FINAL COOLING CONFIRMED BY MASTER
    //==========================================================

    if (normalCoolingActive || heaterTimerMode == 'COOLING') {
      processStage = 'COOLING';

      return;
    }

    //==========================================================
    // AUTOMATIC DRYING
    //==========================================================

    if (_esp32AutomaticProcessActive) {
      machineMode = 'Automatic';

      // Preserve MAX6675 readiness target reported by Master.
      processStage = 'DRYING';

      return;
    }

    //==========================================================
    // MANUAL OPERATION
    //==========================================================

    processStage = 'MANUAL';
  }

  //============================================================
  // REQUEST NORMAL PROCESS STOP
  //============================================================

  Future<ProcessRecord?> stopProcess() async {
    if (!machineRunning) {
      return null;
    }

    if (!esp32Connected) {
      throw Exception(
        'ESP32 is disconnected. '
        'Check the physical machine.',
      );
    }

    if (_heaterFaultProcess || heaterFault || safetyCoolingActive) {
      throw Exception(
        'Safety cooling is active. '
        'Check the physical machine.',
      );
    }

    if (_shutdownCommandInProgress) {
      throw Exception('Shutdown is already in progress.');
    }

    _stopRequested = true;

    notifyListeners();

    if (normalCoolingActive) {
      return null;
    }

    await _startFinalCoolingStage();

    return null;
  }

  //============================================================
  // REQUEST FINAL COOLING
  //============================================================

  Future<void> _startFinalCoolingStage() async {
    if (!machineRunning ||
        !esp32Connected ||
        _finalCoolingCommandInProgress ||
        _heaterFaultProcess ||
        heaterFault) {
      return;
    }

    _finalCoolingCommandInProgress = true;

    notifyListeners();

    try {
      // New Master command.
      // Master will turn OFF heater, enable
      // Fan and Exhaust, and lock the controls.

      await _esp32Service.sendCommand('start_final_cooling');

      final status = await _esp32Service.getStatus();

      _applyStatus(status);

      if (status['systemRunning'] != true) {
        return;
      }

      if (status['normalCoolingActive'] != true ||
          status['heaterRunning'] != false ||
          status['c100ControllerPower'] != false ||
          status['fanRunning'] != true ||
          status['exhaustRunning'] != true) {
        throw Exception('Final cooling was not confirmed.');
      }

      processStage = 'COOLING';

      debugPrint('MASTER FINAL COOLING CONFIRMED');
    } finally {
      _finalCoolingCommandInProgress = false;

      notifyListeners();
    }
  }

  //============================================================
  // SAFETY COOLING PROTECTION
  //============================================================

  Future<void> _ensureFaultCooling() async {
    if (!machineRunning ||
        !esp32Connected ||
        _faultCommandInProgress ||
        _shutdownCommandInProgress) {
      return;
    }

    _faultCommandInProgress = true;

    try {
      // The Master owns the actual safety cutoff.
      // Request heater relay OFF if the reported
      // relay states do not match fault cooling.

      await _esp32Service.sendCommand('heater_relay_off');

      final status = await _esp32Service.getStatus();

      _applyStatus(status);

      _syncProcessStage();
    } catch (e) {
      debugPrint('Safety cooling command unconfirmed: $e');
    } finally {
      _faultCommandInProgress = false;

      notifyListeners();
    }
  }

  //============================================================
  // FINAL COOLING AND SHUTDOWN CHECK
  //============================================================

  Future<void> _checkCoolingAndShutdown() async {
    if (!machineRunning ||
        !esp32Connected ||
        !hasActualTemperature ||
        _shutdownCommandInProgress ||
        _finalCoolingCommandInProgress ||
        _faultCommandInProgress ||
        _relayCommandInProgress ||
        _creatingProcessRecord) {
      return;
    }

    // Never consider cooling complete
    // while the heater or controller is powered.

    if (heaterOn || c100ControllerPower || !fanOn || !exhaustRunning) {
      return;
    }

    //==========================================================
    // SAFETY COOLING COMPLETE
    //==========================================================

    if (_heaterFaultProcess || safetyCoolingActive || heaterFault) {
      if (safetyCoolingActive &&
          safetyCoolingTargetReached &&
          currentTemperature! <= safetyCoolingTargetTemperature) {
        await _shutdownAfterCooling('FAULT');
      }

      return;
    }

    //==========================================================
    // NORMAL COOLING COMPLETE
    //==========================================================

    if (!normalCoolingActive ||
        !normalCoolingTargetReached ||
        currentTemperature! > coolingTargetTemperature) {
      return;
    }

    if (_stopRequested) {
      await _shutdownAfterCooling('STOPPED');

      return;
    }

    if (_esp32AutomaticProcessActive &&
        heaterIntervalFinished &&
        hasActualHeaterTimer) {
      await _shutdownAfterCooling('COMPLETED');

      return;
    }

    // If cooling was requested before the drying
    // countdown finished, record it as STOPPED.

    await _shutdownAfterCooling('STOPPED');
  }

  //============================================================
  // REQUEST CONFIRMED SYSTEM SHUTDOWN
  //============================================================

  Future<void> _shutdownAfterCooling(String requestedStatus) async {
    if (!machineRunning ||
        !esp32Connected ||
        _shutdownCommandInProgress ||
        _finishingProcess) {
      return;
    }

    _shutdownCommandInProgress = true;

    notifyListeners();

    try {
      // Recheck actual ESP32 state before shutdown.

      final status = await _esp32Service.getStatus();

      _applyStatus(status);

      if (status['systemRunning'] != true) {
        await _finishFromMasterStatus(status);

        return;
      }

      if (status['heaterRunning'] != false ||
          status['c100ControllerPower'] != false ||
          status['fanRunning'] != true ||
          status['exhaustRunning'] != true ||
          !hasActualTemperature) {
        return;
      }

      //========================================================
      // FAULT SHUTDOWN
      //========================================================

      if (requestedStatus == 'FAULT') {
        if (status['safetyCoolingActive'] != true ||
            status['safetyCoolingTargetReached'] != true ||
            currentTemperature! > safetyCoolingTargetTemperature) {
          return;
        }

        await _esp32Service.systemOFF();
      }
      //========================================================
      // NORMAL AUTOMATIC COMPLETION
      //========================================================
      else if (requestedStatus == 'COMPLETED') {
        if (status['automaticProcessActive'] != true ||
            status['dryingTimerFinished'] != true ||
            status['normalCoolingActive'] != true ||
            status['normalCoolingTargetReached'] != true ||
            heaterFault ||
            safetyCoolingActive ||
            currentTemperature! > coolingTargetTemperature) {
          return;
        }

        // Master sends PROCESS:DONE to the Slave.
        // Slave performs three completion beeps.

        await _esp32Service.sendCommand('automatic_process_complete');
      }
      //========================================================
      // USER STOPPED PROCESS
      //========================================================
      else {
        if (status['normalCoolingActive'] != true ||
            status['normalCoolingTargetReached'] != true ||
            heaterFault ||
            safetyCoolingActive ||
            currentTemperature! > coolingTargetTemperature) {
          return;
        }

        await _esp32Service.systemOFF();
      }

      //========================================================
      // CONFIRM ACTUAL SHUTDOWN
      //========================================================

      final confirmedStatus = await _esp32Service.getStatus();

      _applyStatus(confirmedStatus);

      if (confirmedStatus['systemRunning'] == false) {
        await _finishFromMasterStatus(confirmedStatus);
      }
    } catch (e) {
      debugPrint('Machine shutdown is unconfirmed: $e');

      // The next status poll will retry the check.
      // Never declare a completed process
      // before receiving an actual OFF state.
    } finally {
      _shutdownCommandInProgress = false;

      notifyListeners();
    }
  }

  //============================================================
  // FINISH USING MASTER SHUTDOWN REASON
  //============================================================

  Future<ProcessRecord?> _finishFromMasterStatus(
    Map<String, dynamic> status,
  ) async {
    if (!machineRunning ||
        _finishingProcess ||
        status['systemRunning'] != false) {
      return null;
    }

    if (_creatingProcessRecord) {
      // Allow the current database creation to
      // complete before finalizing the record.
      // A later poll will retry finalization.

      return null;
    }

    _updateHistoricalSnapshots(status);

    final reason = status['shutdownReason']?.toString() ?? 'NONE';

    String finalStatus;

    if (reason == 'FAULT' ||
        status['heaterFault'] == true ||
        _heaterFaultProcess) {
      finalStatus = 'FAULT';
    } else if (reason == 'COMPLETED' &&
        status['shutdownComplete'] == true &&
        status['dryingTimerFinished'] == true &&
        _lastValidTemperature != null &&
        _lastValidTemperature! <= coolingTargetTemperature) {
      finalStatus = 'COMPLETED';
    } else {
      finalStatus = 'STOPPED';
    }

    return _finalizeProcess(finalStatus);
  }

  //============================================================
  // ESP32 STATUS POLLING
  //============================================================

  Future<void> checkEsp32Status() async {
    if (_disposed ||
        _checkingEsp32 ||
        _startingProcess ||
        _relayCommandInProgress ||
        _finalCoolingCommandInProgress ||
        _shutdownCommandInProgress ||
        _finishingProcess) {
      return;
    }

    _checkingEsp32 = true;

    try {
      final status = await _esp32Service.getStatus();

      if (_disposed) {
        return;
      }

      final esp32Running = status['systemRunning'] == true;

      //========================================================
      // PHYSICAL MACHINE START OR RECONNECTION
      //========================================================

      if (esp32Running &&
          !machineRunning &&
          status['automaticProcessActive'] != true) {
        // Manual monitoring is independent of a recorded drying session.
        _applyStatus(status);
        _addChartPoint();
        if ((normalCoolingActive || safetyCoolingActive) &&
            !heaterOn &&
            !c100ControllerPower &&
            fanOn &&
            exhaustRunning &&
            hasActualTemperature &&
            ((safetyCoolingActive &&
                    safetyCoolingTargetReached &&
                    currentTemperature! <= safetyCoolingTargetTemperature) ||
                (!heaterFault &&
                    normalCoolingActive &&
                    normalCoolingTargetReached &&
                    currentTemperature! <= coolingTargetTemperature))) {
          await _esp32Service.systemOFF();
          _applyStatus(await _esp32Service.getStatus());
        }
        notifyListeners();
        return;
      }
      if (esp32Running && !machineRunning) {
        _resetLiveSensors();

        _resetHeaterTimer();

        _applyStatus(status);

        machineMode = _esp32AutomaticProcessActive ? 'Automatic' : 'Manual';

        processDuration = 0;
        final confirmed = status['confirmedInitialWeightGrams'];
        initialWeight = confirmed is num && confirmed.isFinite && confirmed > 0
            ? confirmed.toDouble() / 1000.0
            : 0.0;

        _beginLocalProcess(startTime: DateTime.now());

        _syncProcessStage();

        // Preserve the Master's actual timer
        // instead of resetting it on reconnect.

        _updateMasterHeaterTimer(status);
      }
      //========================================================
      // NORMAL LIVE STATUS UPDATE
      //========================================================
      else {
        _applyStatus(status);
      }

      //========================================================
      // MASTER CONFIRMED SYSTEM OFF
      //========================================================

      if (!esp32Running) {
        heaterOn = false;

        c100ControllerPower = false;

        fanOn = false;

        exhaustRunning = false;

        exhaustIN1Active = false;

        heaterAutoMode = false;

        manualHeaterTimerActive = false;

        manualHeaterRemainingSeconds = 0;

        if (machineRunning) {
          await _finishFromMasterStatus(status);
        }

        notifyListeners();

        return;
      }

      if (!machineRunning) {
        notifyListeners();

        return;
      }

      //========================================================
      // CAPTURE INITIAL STABLE FISH WEIGHT
      //========================================================

      // Never substitute a later drying measurement for the initial weight.

      // A physical start may initially have
      // no stable weight. Create the process
      // record only when a valid weight exists.

      if (_currentProcessId == null &&
          initialWeight > 0 &&
          !_creatingProcessRecord) {
        unawaited(_createProcessRecord());
      }

      //========================================================
      // MASTER PROCESS STAGE
      //========================================================

      _syncProcessStage();

      //========================================================
      // FAULT DETECTION
      //========================================================

      final excessiveTemperature =
          hasActualTemperature && currentTemperature! >= heaterFaultTemperature;

      if (heaterFault || safetyCoolingActive || excessiveTemperature) {
        _heaterFaultProcess = true;

        processStage = 'FAULT_COOLING';

        if (heaterOn ||
            c100ControllerPower ||
            !fanOn ||
            !exhaustRunning ||
            !safetyCoolingActive) {
          await _ensureFaultCooling();
        }
      }
      //========================================================
      // RETRY REQUESTED STOP IF NEEDED
      //========================================================
      else if (_stopRequested &&
          !normalCoolingActive &&
          !_finalCoolingCommandInProgress) {
        try {
          await _startFinalCoolingStage();
        } catch (e) {
          debugPrint('Final cooling request unconfirmed: $e');
        }
      }

      //========================================================
      // SENSOR HISTORY AND CHARTS
      //========================================================

      _addChartPoint();

      unawaited(_saveCurrentSensorReading());

      //========================================================
      // COOLING COMPLETE CHECK
      //========================================================

      if (normalCoolingActive || safetyCoolingActive || _heaterFaultProcess) {
        await _checkCoolingAndShutdown();
      }

      notifyListeners();
    } catch (e) {
      debugPrint('ESP32 status check failed: $e');

      _markConnectionLost();
    } finally {
      _checkingEsp32 = false;
    }
  }

  //============================================================
  // START ESP32 POLLING
  //============================================================

  void startEsp32Polling() {
    if (_disposed) {
      return;
    }

    esp32PollingTimer?.cancel();

    unawaited(checkEsp32Status());

    esp32PollingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(checkEsp32Status());
    });
  }

  //============================================================
  // SAVE MAX6675 AND HX711 SENSOR READINGS
  //============================================================

  Future<void> _saveCurrentSensorReading() async {
    if (!machineRunning ||
        !esp32Connected ||
        _currentProcessId == null ||
        _savingSensorReading ||
        _finishingProcess) {
      return;
    }

    final temperature = hasActualTemperature ? currentTemperature : null;
    final weight = hasActualWeight ? currentWeight : null;

    if (temperature == null && weight == null) {
      return;
    }

    final now = DateTime.now();

    if (_lastSensorSaveTime != null &&
        now.difference(_lastSensorSaveTime!) < const Duration(seconds: 2)) {
      return;
    }

    final processId = _currentProcessId!;

    _lastSensorSaveTime = now;

    _savingSensorReading = true;

    try {
      await _supabaseService.addSensorReading(
        processId: processId,

        temperature: temperature,

        weight: weight,

        recordedAt: now,
      );

      debugPrint(
        'SENSOR SAVED: '
        'Temperature=${temperature?.toStringAsFixed(2) ?? 'null'} C, '
        'Weight=${weight?.toStringAsFixed(3) ?? 'null'} kg',
      );
    } catch (e) {
      debugPrint('Failed to save sensor reading: $e');
    } finally {
      _savingSensorReading = false;
    }
  }

  //============================================================
  // FAN CONTROL
  //============================================================

  Future<void> setFan(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Machine controls are unavailable.');
    }

    if (_esp32AutomaticProcessActive) {
      throw Exception('Fan is locked during Automatic Mode.');
    }

    if (!turnOn &&
        (normalCoolingActive || safetyCoolingActive || _heaterFaultProcess)) {
      throw Exception('Fan cannot be turned OFF during cooling.');
    }

    await _sendRelayCommand(turnOn ? 'fan_on' : 'fan_off');
  }

  //============================================================
  // EXHAUST CONTROL
  //============================================================

  Future<void> setExhaust(bool turnOn) async {
    if (!relayControlsEnabled) {
      throw Exception('Machine controls are unavailable.');
    }

    if (_esp32AutomaticProcessActive) {
      throw Exception('Exhaust is locked during Automatic Mode.');
    }

    if (!turnOn &&
        (normalCoolingActive || safetyCoolingActive || _heaterFaultProcess)) {
      throw Exception('Exhaust cannot be turned OFF during cooling.');
    }

    await _sendRelayCommand(turnOn ? 'exhaust_on' : 'exhaust_off');
  }

  //============================================================
  // HEATER CONTROL
  //============================================================

  Future<void> setHeater(bool turnOn) async {
    if (!esp32Connected) {
      throw Exception('ESP32 is not connected.');
    }

    //==========================================================
    // HEATER OFF
    //==========================================================

    if (!turnOn) {
      if (_esp32AutomaticProcessActive) {
        _stopRequested = true;
      }

      await _sendRelayCommand('heater_off');

      return;
    }

    //==========================================================
    // HEATER ON
    //==========================================================

    if (!relayControlsEnabled) {
      throw Exception('Turn ON the main machine first.');
    }

    if (heaterFault || _heaterFaultProcess || safetyCoolingActive) {
      throw Exception('Heater fault is latched.');
    }

    if (_esp32AutomaticProcessActive ||
        (machineRunning && isAutomaticMode) ||
        preparing) {
      throw Exception(
        'Heater is automatically controlled '
        'in Automatic Mode.',
      );
    }

    if (coolingMode || faultCoolingMode || normalCoolingActive) {
      throw Exception('Heater cannot start during cooling.');
    }

    if (!hasActualTemperature) {
      throw Exception('Waiting for valid chamber temperature.');
    }

    if (currentTemperature! >= heaterFaultTemperature) {
      throw Exception('Chamber temperature is too high.');
    }

    // Master starts the fifteen-minute timer.
    // Flutter does not start its own countdown.

    await _sendRelayCommand('heater_on');
  }

  //============================================================
  // HEATER TOGGLE
  //============================================================

  Future<void> toggleHeater() async {
    if (!machineRunning) {
      return;
    }

    await setHeater(!heaterOn);
  }

  //============================================================
  // FAN TOGGLE
  //============================================================

  Future<void> toggleFan() async {
    if (!machineRunning) {
      return;
    }

    await setFan(!fanOn);
  }

  //============================================================
  // EXHAUST TOGGLE
  //============================================================

  Future<void> toggleExhaust() async {
    if (!machineRunning) {
      return;
    }

    await setExhaust(!exhaustRunning);
  }

  //============================================================
  // RELAY COMMAND HANDLER
  //============================================================

  Future<void> _sendRelayCommand(String command) async {
    if (_relayCommandInProgress) {
      throw Exception('Another relay command is in progress.');
    }

    if (_shutdownCommandInProgress) {
      throw Exception('Shutdown is in progress.');
    }

    _relayCommandInProgress = true;

    notifyListeners();

    try {
      // Avoid conflicting status snapshots
      // during an existing poll.

      while (_checkingEsp32 && !_disposed) {
        await Future.delayed(const Duration(milliseconds: 50));
      }

      if (_disposed) {
        return;
      }

      await _esp32Service.sendCommand(command);

      final status = await _esp32Service.getStatus();

      _applyStatus(status);

      _syncProcessStage();

      //========================================================
      // VERIFY ACTUAL REPORTED RELAY STATE
      //========================================================

      switch (command) {
        case 'fan_on':
          if (!fanOn) {
            throw Exception('Fan ON is not confirmed.');
          }
          break;

        case 'fan_off':
          if (fanOn) {
            throw Exception('Fan OFF is not confirmed.');
          }
          break;

        case 'exhaust_on':
          if (!exhaustRunning) {
            throw Exception('Exhaust ON is not confirmed.');
          }
          break;

        case 'exhaust_off':
          if (exhaustRunning) {
            throw Exception('Exhaust OFF is not confirmed.');
          }
          break;

        case 'heater_on':
          if (!heaterOn || !manualHeaterTimerActive || !hasActualHeaterTimer) {
            throw Exception('Manual heater timer is not confirmed.');
          }
          break;

        case 'heater_off':
          if (heaterOn || c100ControllerPower) {
            throw Exception('Heater cutoff is not confirmed.');
          }
          break;
      }

      debugPrint('ESP32 COMMAND CONFIRMED: $command');
    } finally {
      _relayCommandInProgress = false;

      notifyListeners();

      if (!_disposed) {
        unawaited(checkEsp32Status());
      }
    }
  }

  //============================================================
  // ADD LIVE CHART DATA
  //============================================================

  void _addChartPoint() {
    if (!physicalSystemOn || !esp32Connected) return;

    // Each live sensor is independent. NaN represents missing data, not zero.
    // Signed stable weight is retained for diagnostics (e.g. tare drift).
    final temperature =
        hasActualTemperature &&
            _lastTemperatureReceivedAt != null &&
            DateTime.now().difference(_lastTemperatureReceivedAt!) <
                temperatureTimeout
        ? currentTemperature!
        : double.nan;
    final weight = hasActualWeight ? currentWeight! : double.nan;
    if (!temperature.isFinite && !weight.isFinite) return;

    final now = DateTime.now();

    final label =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';

    if (chartLabels.isNotEmpty && chartLabels.last == label) {
      return;
    }

    chartLabels.add(label);

    temperatureData.add(temperature);

    weightData.add(weight);

    // Keep the latest 30 live graph points.

    if (chartLabels.length > 30) {
      chartLabels.removeAt(0);

      temperatureData.removeAt(0);

      weightData.removeAt(0);
    }
  }

  //============================================================
  // PUBLIC FINISH PROCESS METHOD
  //============================================================

  Future<ProcessRecord?> finishProcess(String status) async {
    if (!machineRunning || _finishingProcess) {
      return null;
    }

    final confirmedStatus = await _esp32Service.getStatus();

    _applyStatus(confirmedStatus);

    if (confirmedStatus['systemRunning'] != false) {
      throw Exception('Cannot finish while the ESP32 is running.');
    }

    // Use the actual Master shutdown reason.
    // Do not mark COMPLETED based solely on
    // a locally requested status.

    return _finishFromMasterStatus(confirmedStatus);
  }

  //============================================================
  // FINALIZE LOCAL PROCESS AND SUPABASE RECORD
  //============================================================

  Future<ProcessRecord?> _finalizeProcess(String status) async {
    if (!machineRunning || _finishingProcess || _creatingProcessRecord) {
      return null;
    }

    _finishingProcess = true;

    try {
      final endTime = DateTime.now();

      final startTime = processStartTime ?? endTime;

      elapsedSeconds = max(0, endTime.difference(startTime).inSeconds);

      final processId = _currentProcessId;

      // Existing database model requires
      // numeric final temperature and weight.

      final finalTemperature = _lastValidTemperature ?? 0.0;

      final hasFinalWeight =
          _lastStableWeight != null &&
          _lastStableWeight!.isFinite &&
          _lastStableWeight! > 0;

      final finalWeight = hasFinalWeight ? _lastStableWeight! : initialWeight;

      final finalWeightLoss = hasFinalWeight
          ? max(0.0, initialWeight - finalWeight)
          : 0.0;

      if (!hasFinalWeight) {
        debugPrint(
          'No final stable weight was available. '
          'Using legacy initial-weight fallback.',
        );
      }

      if (_lastValidTemperature == null) {
        debugPrint(
          'No final temperature was available. '
          'Using legacy numeric fallback.',
        );
      }

      //========================================================
      // BUILD PROCESS HISTORY RECORD
      //========================================================

      final record = ProcessRecord(
        processId: processId ?? 0,

        date: startTime,

        startTime: startTime,

        endTime: endTime,

        actualDurationSeconds: elapsedSeconds,

        // UPDATED: Preserve configured drying duration.
        dryingDurationSeconds: isAutomaticMode ? heaterIntervalDuration : 0,

        targetTemperature: targetTemperature,

        initialWeight: initialWeight,

        finalWeight: finalWeight,

        finalTemperature: finalTemperature,

        mode: machineMode,

        status: status,
      );

      //========================================================
      // STOP LOCAL ELAPSED TIMER
      //========================================================

      processTimer?.cancel();

      sensorTimer?.cancel();

      processTimer = null;

      sensorTimer = null;

      //========================================================
      // UPDATE SUPABASE PROCESS RECORD
      //========================================================

      // UPDATED: Track successful database synchronization.

      bool databaseUpdateSuccessful = false;

      if (processId != null && processId > 0) {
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

          databaseUpdateSuccessful = true;

          debugPrint(
            'SUPABASE PROCESS UPDATED: '
            'ID=$processId, Status=$status',
          );
        } catch (e) {
          debugPrint(
            'Local process finished, '
            'but Supabase update failed: $e',
          );
        }
      } else {
        debugPrint(
          'SUPABASE PROCESS UPDATE SKIPPED: '
          'No valid database process ID.',
        );
      }

      //========================================================
      // ADD PROCESS TO LOCAL HISTORY
      //========================================================

      // UPDATED: Only display successfully saved records
      // in the local process history.

      if (databaseUpdateSuccessful) {
        // Prevent duplicate records with the same process ID.

        history.removeWhere(
          (existingRecord) => existingRecord.processId == record.processId,
        );

        history.insert(0, record);

        debugPrint(
          'LOCAL HISTORY UPDATED: '
          'Process=${record.processId}',
        );
      } else {
        // Keep the final summary even if cloud creation or completion failed.
        // A local negative ID never addresses a Supabase row.
        ProcessRecord recovered;
        try {
          recovered = await _localProcessBackup.save(
            record,
            finalWeightAvailable: hasFinalWeight,
            finalTemperatureAvailable: _lastValidTemperature != null,
          );
          historyBackupWarning = 'Cloud save failed. Final summary saved on this phone. Sensor graph may be incomplete.';
        } catch (e) {
          recovered = ProcessRecord.fromMap({
            ...record.toMap(),
            'id': -record.startTime.microsecondsSinceEpoch,
          });
          historyBackupWarning = 'Cloud and local backup failed. Export history before closing the app.';
          debugPrint('Local backup failed: $e');
        }
        history.removeWhere((item) => item.processId == recovered.processId);
        history.insert(0, recovered);
      }

      //========================================================
      // PRESERVE FINAL SENSOR SNAPSHOTS
      //========================================================

      currentTemperature = _lastValidTemperature;

      currentWeight = _lastStableWeight;

      _hasReceivedTemperature = currentTemperature != null;

      _hasReceivedWeight = currentWeight != null;

      if (_hasReceivedTemperature) {
        _lastTemperatureReceivedAt = endTime;
      }

      weightStatus = _hasReceivedWeight ? 'STABLE' : 'NO_DATA';

      //========================================================
      // RESET MACHINE STATE
      //========================================================

      _currentProcessId = null;

      _resetAfterProcess(status);

      notifyListeners();

      //========================================================
      // PROCESS NOTIFICATIONS
      //========================================================

      try {
        _notificationService.cancelProcessDone();

        if (status == 'COMPLETED') {
          _notificationService.showProcessDone(
            endTime: endTime,

            durationSeconds: elapsedSeconds,

            finalTemperature: finalTemperature,

            finalWeight: finalWeight,

            weightLoss: finalWeightLoss,
          );
        } else if (status == 'STOPPED') {
          _notificationService.showProcessStopped(
            stopTime: endTime,

            durationSeconds: elapsedSeconds,

            finalTemperature: finalTemperature,

            finalWeight: finalWeight,

            weightLoss: finalWeightLoss,
          );
        } else if (status == 'FAULT') {
          _notificationService.showHeaterFault(
            detectedTime: endTime,

            temperature: finalTemperature,
          );
        }
      } catch (e) {
        debugPrint('Process notification failed: $e');
      }

      debugPrint('PROCESS FINISHED: $status');

      return record;
    } finally {
      _finishingProcess = false;

      notifyListeners();
    }
  }

  //============================================================
  // RESET AFTER PROCESS
  //============================================================

  void _resetAfterProcess(String finalStatus) {
    machineRunning = false;

    heaterOn = false;

    c100ControllerPower = false;

    fanOn = false;

    exhaustRunning = false;

    exhaustIN1Active = false;

    heaterAutoMode = false;

    heaterFault = finalStatus == 'FAULT';

    normalCoolingActive = false;

    safetyCoolingActive = false;

    normalCoolingTargetReached = false;

    safetyCoolingTargetReached = false;

    _heaterFaultProcess = false;

    _esp32AutomaticProcessActive = false;

    _stopRequested = false;

    _faultCommandInProgress = false;

    _finalCoolingCommandInProgress = false;

    heaterTimerMode = 'STANDBY';

    heaterRemainingSeconds = 0;

    manualHeaterTimerActive = false;

    manualHeaterTimerFinished = false;

    manualHeaterRemainingSeconds = 0;

    dryingTimerReceived = false;

    _lastTimerReceivedAt = null;

    //==========================================================
    // FINAL PROCESS STATUS
    //==========================================================

    switch (finalStatus) {
      case 'COMPLETED':
        processStage = 'COMPLETED';

        heaterIntervalFinished = true;

        heaterIntervalRemaining = 0;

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

    _savingSensorReading = false;

    _lastSensorSaveTime = null;

    // Retain completed charts and sensor snapshots
    // until the next process starts.
  }

  //============================================================
  // DELETE HISTORY RECORD - UPDATED
  //============================================================

  Future<void> deleteHistoryRecord(int processId) async {
    try {
      //========================================================
      // VALIDATE PROCESS ID
      //========================================================

      if (processId <= 0) {
        throw Exception(
          'Cannot delete history record with an invalid process ID.',
        );
      }

      //========================================================
      // DELETE PROCESS FROM SUPABASE
      //========================================================

      await _supabaseService.deleteProcess(processId);

      //========================================================
      // REMOVE PROCESS FROM LOCAL HISTORY
      //========================================================

      history.removeWhere((record) => record.processId == processId);

      //========================================================
      // REFRESH HISTORY PAGE
      //========================================================

      notifyListeners();

      debugPrint(
        'LOCAL HISTORY DELETE SUCCESS: '
        'Process=$processId',
      );
    } catch (e) {
      debugPrint('Failed to delete process record: $e');

      rethrow;
    }
  }

  //============================================================
  // RESET SETTINGS
  //============================================================

  void resetSettings() {
    if (poweredOrBusy) {
      return;
    }

    targetTemperature = automaticTargetTemperature;

    processDuration = 0;

    heaterIntervalDuration = defaultDryingDuration;

    heaterIntervalRemaining = defaultDryingDuration;

    heaterIntervalFinished = false;

    dryingTargetReached = false;

    machineMode = 'Manual';

    processStage = 'IDLE';

    elapsedSeconds = 0;

    initialWeight = 0.0;

    _resetHeaterTimer();

    _resetLiveSensors();

    temperatureData.clear();

    weightData.clear();

    chartLabels.clear();

    // Do not clear an actual ESP32 heater fault.
    // Fault state must come from the Master.

    notifyListeners();
  }

  //============================================================
  // DISPOSE
  //============================================================

  @override
  void dispose() {
    _disposed = true;

    processTimer?.cancel();

    sensorTimer?.cancel();

    esp32PollingTimer?.cancel();

    processTimer = null;

    sensorTimer = null;

    esp32PollingTimer = null;

    super.dispose();
  }
}
