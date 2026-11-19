class ProcessRecord {
  final int processId;

  final DateTime date;
  final DateTime startTime;
  final DateTime endTime;

  final int actualDurationSeconds;

  final double targetTemperature;

  final double initialWeight;
  final double finalWeight;

  final double finalTemperature;

  final String mode;
  final String status;

  // Actual smoking timestamps and duration
  final DateTime? smokingStartTime;
  final DateTime? smokingEndTime;
  final int? actualSmokingDurationSeconds;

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
    this.smokingStartTime,
    this.smokingEndTime,
    this.actualSmokingDurationSeconds,
  });

  //============================================================
  // SUPABASE MAP TO PROCESS RECORD
  //============================================================

  factory ProcessRecord.fromMap(Map<String, dynamic> map) {
    final start = DateTime.parse(map['start_time'].toString()).toLocal();

    final endValue = map['stop_time'];

    final end = endValue != null
        ? DateTime.parse(endValue.toString()).toLocal()
        : start;

    final smokingStartValue = map['smoking_start_time'];
    final smokingEndValue = map['smoking_end_time'];

    return ProcessRecord(
      processId: (map['id'] as num).toInt(),

      date: start,
      startTime: start,
      endTime: end,

      actualDurationSeconds: (map['duration'] as num?)?.toInt() ?? 0,

      targetTemperature: (map['target_temperature'] as num?)?.toDouble() ?? 0.0,

      initialWeight: (map['initial_weight'] as num?)?.toDouble() ?? 0.0,

      finalWeight: (map['final_weight'] as num?)?.toDouble() ?? 0.0,

      finalTemperature: (map['final_temperature'] as num?)?.toDouble() ?? 0.0,

      mode: map['mode']?.toString() ?? 'Unknown',

      status: map['status']?.toString() ?? 'UNKNOWN',

      smokingStartTime: smokingStartValue != null
          ? DateTime.parse(smokingStartValue.toString()).toLocal()
          : null,

      smokingEndTime: smokingEndValue != null
          ? DateTime.parse(smokingEndValue.toString()).toLocal()
          : null,

      actualSmokingDurationSeconds:
          (map['actual_smoking_duration_seconds'] as num?)?.toInt(),
    );
  }

  //============================================================
  // PROCESS RECORD TO MAP
  //============================================================

  Map<String, dynamic> toMap() {
    return {
      'id': processId,
      'start_time': startTime.toUtc().toIso8601String(),
      'stop_time': endTime.toUtc().toIso8601String(),
      'duration': actualDurationSeconds,
      'target_temperature': targetTemperature,
      'initial_weight': initialWeight,
      'final_weight': finalWeight,
      'final_temperature': finalTemperature,
      'mode': mode,
      'status': status,
      'smoking_start_time': smokingStartTime?.toUtc().toIso8601String(),
      'smoking_end_time': smokingEndTime?.toUtc().toIso8601String(),
      'actual_smoking_duration_seconds': actualSmokingDurationSeconds,
    };
  }

  //============================================================
  // WEIGHT LOSS
  //============================================================

  double get weightLoss {
    final loss = initialWeight - finalWeight;
    return loss < 0 ? 0 : loss;
  }

  //============================================================
  // WEIGHT LOSS PERCENTAGE
  //============================================================

  double get weightLossPercentage {
    if (initialWeight <= 0) return 0;

    return (weightLoss / initialWeight) * 100;
  }

  //============================================================
  // DURATION TEXT
  //============================================================

  String get durationText {
    final minutes = actualDurationSeconds ~/ 60;
    final seconds = actualDurationSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  //============================================================
  // SMOKING DURATION TEXT
  //============================================================

  String get smokingDurationText {
    final seconds = actualSmokingDurationSeconds ?? 0;
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${remainingSeconds.toString().padLeft(2, '0')}';
  }

  //============================================================
  // STATUS HELPERS
  //============================================================

  bool get isCompleted => status.toUpperCase() == 'COMPLETED';

  bool get isStopped => status.toUpperCase() == 'STOPPED';

  bool get isFault => status.toUpperCase() == 'FAULT';
}
