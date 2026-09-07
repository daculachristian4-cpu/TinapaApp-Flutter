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
  });

  double get weightLoss {
    final loss = initialWeight - finalWeight;
    return loss < 0 ? 0 : loss;
  }

  String get durationText {
    final minutes = actualDurationSeconds ~/ 60;
    final seconds = actualDurationSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
}