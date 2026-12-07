class ProcessRecord {
  final int processId;

  final DateTime date;
  final DateTime startTime;
  final DateTime endTime;

  // Total process duration and configured drying duration.
  final int actualDurationSeconds;
  final int dryingDurationSeconds;

  // Temperature values in Celsius.
  final double targetTemperature;
  final double finalTemperature;

  // Weight values in kilograms.
  final double initialWeight;
  final double finalWeight;

  final String mode;
  final String status;

  ProcessRecord({
    required this.processId,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.actualDurationSeconds,
    required this.targetTemperature,
    required this.initialWeight,
    required this.finalWeight,
    required this.finalTemperature,
    required this.mode,
    required this.status,
    this.dryingDurationSeconds = 0,
  });

  //============================================================
  // DATABASE VALUE HELPERS
  //============================================================

  static double _asDouble(dynamic value, {double fallback = 0.0}) {
    final number = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '');

    if (number == null || !number.isFinite) {
      return fallback;
    }

    return number;
  }

  static int _asInt(dynamic value, {int fallback = 0}) {
    final number = value is num ? value : num.tryParse(value?.toString() ?? '');

    if (number == null || !number.isFinite) {
      return fallback;
    }

    return number.toInt();
  }

  //============================================================
  // SUPABASE MAP TO PROCESS RECORD
  //============================================================

  factory ProcessRecord.fromMap(Map<String, dynamic> map) {
    final start = DateTime.parse(map['start_time'].toString()).toLocal();

    final end =
        DateTime.tryParse(map['stop_time']?.toString() ?? '')?.toLocal() ??
        start;

    final initial = _asDouble(map['initial_weight']);

    return ProcessRecord(
      processId: _asInt(map['id']),

      date: start,

      startTime: start,

      endTime: end,

      // Actual total process duration.
      actualDurationSeconds: _asInt(map['duration']),

      // Configured automatic heater countdown.
      dryingDurationSeconds: _asInt(map['drying_duration_seconds']),

      targetTemperature: _asDouble(map['target_temperature']),

      initialWeight: initial,

      finalWeight: _asDouble(map['final_weight'], fallback: initial),

      finalTemperature: _asDouble(map['final_temperature']),

      mode: map['mode']?.toString() ?? 'Unknown',

      status: map['status']?.toString() ?? 'UNKNOWN',
    );
  }

  //============================================================
  // PROCESS RECORD TO SUPABASE MAP
  //============================================================

  Map<String, dynamic> toMap() {
    return {
      'id': processId,

      'start_time': startTime.toUtc().toIso8601String(),

      'stop_time': endTime.toUtc().toIso8601String(),

      'duration': actualDurationSeconds,

      'drying_duration_seconds': isManual ? 0 : dryingDurationSeconds,

      'target_temperature': targetTemperature,

      'final_temperature': finalTemperature,

      'initial_weight': initialWeight,

      'final_weight': finalWeight,

      'weight_loss': weightLoss,

      'mode': mode,

      'status': status,
    };
  }

  //============================================================
  // WEIGHT LOSS - KILOGRAMS
  //============================================================

  double get weightLoss {
    if (!initialWeight.isFinite ||
        !finalWeight.isFinite ||
        initialWeight <= 0 ||
        finalWeight < 0) {
      return 0.0;
    }

    final loss = initialWeight - finalWeight;

    return loss < 0 ? 0.0 : loss;
  }

  //============================================================
  // WEIGHT LOSS PERCENTAGE
  //============================================================

  double get weightLossPercentage {
    if (!initialWeight.isFinite || initialWeight <= 0) {
      return 0.0;
    }

    return ((weightLoss / initialWeight) * 100).clamp(0.0, 100.0).toDouble();
  }

  //============================================================
  // WEIGHT CONVERSION - KILOGRAMS TO GRAMS
  //============================================================

  double get initialWeightGrams => initialWeight * 1000.0;

  double get finalWeightGrams => finalWeight * 1000.0;

  double get weightLossGrams => weightLoss * 1000.0;

  //============================================================
  // FORMATTED WEIGHT VALUES
  //============================================================

  String get formattedInitialWeight =>
      '${initialWeightGrams.toStringAsFixed(2)} g';

  String get formattedFinalWeight => '${finalWeightGrams.toStringAsFixed(2)} g';

  String get formattedWeightLoss => '${weightLossGrams.toStringAsFixed(2)} g';

  String get formattedWeightLossPercentage =>
      '${weightLossPercentage.toStringAsFixed(2)}%';

  //============================================================
  // FORMATTED TEMPERATURE VALUES
  //============================================================

  String get formattedTargetTemperature =>
      '${targetTemperature.toStringAsFixed(2)}°C';

  String get formattedFinalTemperature =>
      '${finalTemperature.toStringAsFixed(2)}°C';

  //============================================================
  // DURATION FORMAT HELPER
  //============================================================

  String _formatDuration(int totalSeconds) {
    final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;

    final minutes = safeSeconds ~/ 60;

    final seconds = safeSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  //============================================================
  // ACTUAL TOTAL PROCESS DURATION
  //============================================================

  String get durationText => _formatDuration(actualDurationSeconds);

  //============================================================
  // CONFIGURED AUTOMATIC DRYING DURATION
  //============================================================

  String get dryingDurationText {
    if (isManual) {
      return 'Manual';
    }

    if (dryingDurationSeconds <= 0) {
      return 'No data';
    }

    return _formatDuration(dryingDurationSeconds);
  }

  //============================================================
  // PROCESS MODE HELPERS
  //============================================================

  bool get isAutomatic => mode.trim().toUpperCase() == 'AUTOMATIC';

  bool get isManual => mode.trim().toUpperCase() == 'MANUAL';

  //============================================================
  // PROCESS STATUS HELPERS
  //============================================================

  bool get isCompleted => status.trim().toUpperCase() == 'COMPLETED';

  bool get isStopped => status.trim().toUpperCase() == 'STOPPED';

  bool get isFault => status.trim().toUpperCase() == 'FAULT';

  bool get isRunning => status.trim().toUpperCase() == 'RUNNING';

  //============================================================
  // FORMATTED PROCESS STATUS
  //============================================================

  String get statusText {
    switch (status.trim().toUpperCase()) {
      case 'COMPLETED':
        return 'Completed';

      case 'STOPPED':
        return 'Stopped';

      case 'FAULT':
        return 'Heater Fault';

      case 'RUNNING':
        return 'Running';

      default:
        return 'Unknown';
    }
  }
}
