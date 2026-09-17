import 'package:flutter/material.dart';

import '../services/machine_state.dart';

class MonitoringPage extends StatelessWidget {
  final MachineState machine;

  const MonitoringPage({super.key, required this.machine});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final weightLoss = (machine.initialWeight - machine.currentWeight).clamp(
      0.0,
      double.infinity,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ====================================================
          // PAGE TITLE
          // ====================================================

          Text(
            'Monitoring',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Real-time processing information.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),

          const SizedBox(height: 20),

          // ====================================================
          // MACHINE STATUS
          // ====================================================
          _machineStatusCard(context),

          const SizedBox(height: 14),

          // ====================================================
          // LIVE SENSOR CARDS
          // ====================================================
          Row(
            children: [
              Expanded(
                child: _liveSensorCard(
                  context: context,
                  icon: Icons.thermostat,
                  title: 'Temperature',
                  value: '${machine.currentTemperature.toStringAsFixed(1)}°C',
                  subtitle:
                      'Target ${machine.targetTemperature.toStringAsFixed(0)}°C',
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: _liveSensorCard(
                  context: context,
                  icon: Icons.scale,
                  title: 'Weight',
                  value: '${machine.currentWeight.toStringAsFixed(2)} kg',
                  subtitle: 'Loss ${weightLoss.toStringAsFixed(2)} kg',
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // ====================================================
          // PROCESS TIME
          // ====================================================
          _informationCard(
            context: context,
            icon: Icons.timer_outlined,
            title: 'Processing Time',
            value: machine.formattedTime,
            subtitle: machine.machineRunning
                ? 'Process currently running'
                : 'No active process',
          ),

          const SizedBox(height: 18),

          // ====================================================
          // PROCESS PROGRESS
          // ====================================================
          _progressCard(context),

          const SizedBox(height: 18),

          // ====================================================
          // TEMPERATURE GRAPH
          // ====================================================
          _graphCard(
            context: context,
            title: 'Temperature Monitoring',
            icon: Icons.thermostat,
            values: machine.temperatureData,
            suffix: '°C',
          ),

          const SizedBox(height: 18),

          // ====================================================
          // WEIGHT GRAPH
          // ====================================================
          _graphCard(
            context: context,
            title: 'Weight Monitoring',
            icon: Icons.scale,
            values: machine.weightData,
            suffix: ' kg',
          ),

          const SizedBox(height: 18),

          // ====================================================
          // COMPONENT STATUS
          // ====================================================
          _componentStatusCard(context),

          const SizedBox(height: 18),

          // ====================================================
          // PROCESS INFORMATION
          // ====================================================
          _processInformationCard(context),
        ],
      ),
    );
  }

  // ==========================================================
  // MACHINE STATUS
  // ==========================================================

  Widget _machineStatusCard(BuildContext context) {
    final theme = Theme.of(context);

    final bool running = machine.machineRunning;

    final Color statusColor = running ? Colors.green : const Color(0xFF0F766E);

    final String statusText = running ? 'MACHINE RUNNING' : 'MACHINE NORMAL';

    final String description = running
        ? 'Processing is currently in progress.'
        : 'System is ready and operating normally.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: statusColor.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.20 : 0.06,
            ),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              running ? Icons.precision_manufacturing : Icons.verified,
              color: statusColor,
              size: 30,
            ),
          ),

          const SizedBox(width: 15),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Machine Condition',
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  description,
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),

                const SizedBox(width: 6),

                Text(
                  running ? 'ACTIVE' : 'NORMAL',
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // LIVE SENSOR CARD
  // ==========================================================

  Widget _liveSensorCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String value,
    required String subtitle,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.20 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFF0F766E).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFF0F766E)),
          ),

          const SizedBox(height: 12),

          Text(
            title,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),

          const SizedBox(height: 3),

          Text(
            subtitle,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // INFORMATION CARD
  // ==========================================================

  Widget _informationCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String value,
    required String subtitle,
  }) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.20 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: const Color(0xFF0F766E).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFF0F766E)),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),

                const SizedBox(height: 2),

                Text(
                  subtitle,
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // PROCESS PROGRESS
  // ==========================================================

  Widget _progressCard(BuildContext context) {
    final theme = Theme.of(context);

    final double progress = machine.progress.clamp(0.0, 1.0);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.20 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timelapse_outlined, color: Color(0xFF0F766E)),

              const SizedBox(width: 10),

              Text(
                'Process Progress',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          LinearProgressIndicator(value: progress, minHeight: 10),

          const SizedBox(height: 10),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),

              Text(
                machine.machineRunning ? machine.formattedTime : 'Not running',
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // GRAPH CARD
  // ==========================================================

  Widget _graphCard({
    required BuildContext context,
    required String title,
    required IconData icon,
    required List<double> values,
    required String suffix,
  }) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.20 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: const Color(0xFF0F766E)),

              const SizedBox(width: 10),

              Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          SizedBox(
            height: 180,
            width: double.infinity,
            child: values.length < 2
                ? Center(
                    child: Text(
                      'Waiting for sensor data...',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: LineChartPainter(
                      values: values,
                      isDarkMode: theme.brightness == Brightness.dark,
                    ),
                    child: const SizedBox.expand(),
                  ),
          ),

          const SizedBox(height: 12),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Live sensor data',
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),

              Text(
                values.isEmpty
                    ? '--'
                    : '${values.last.toStringAsFixed(2)}$suffix',
                style: const TextStyle(
                  color: Color(0xFF0F766E),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // COMPONENT STATUS
  // ==========================================================

  Widget _componentStatusCard(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.20 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.settings_outlined, color: Color(0xFF0F766E)),

              const SizedBox(width: 10),

              Text(
                'Component Status',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          _componentStatusItem(context, 'Heater', machine.heaterOn),

          _componentStatusItem(context, 'Fan', machine.fanOn),

          _componentStatusItem(context, 'Temperature Sensor', true),

          _componentStatusItem(context, 'Weight Sensor', true),
        ],
      ),
    );
  }

  Widget _componentStatusItem(BuildContext context, String name, bool active) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(
            active ? Icons.check_circle : Icons.cancel,
            size: 20,
            color: active ? Colors.green : Colors.red,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Text(
              name,
              style: TextStyle(color: theme.colorScheme.onSurface),
            ),
          ),

          Text(
            active ? 'ACTIVE' : 'OFF',
            style: TextStyle(
              color: active ? Colors.green : Colors.red,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // PROCESS INFORMATION
  // ==========================================================

  Widget _processInformationCard(BuildContext context) {
    final theme = Theme.of(context);

    final weightLoss = (machine.initialWeight - machine.currentWeight).clamp(
      0.0,
      double.infinity,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.20 : 0.05,
            ),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, color: Color(0xFF0F766E)),

              const SizedBox(width: 10),

              Text(
                'Process Information',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          _processInfoRow(context, 'Process ID', '-'),

          _processInfoRow(context, 'Mode', machine.machineMode),

          _processInfoRow(
            context,
            'Target Temperature',
            '${machine.targetTemperature.toStringAsFixed(0)}°C',
          ),

          _processInfoRow(
            context,
            'Process Duration',
            machine.formattedProcessDuration,
          ),

          _processInfoRow(
            context,
            'Initial Weight',
            '${machine.initialWeight.toStringAsFixed(2)} kg',
          ),

          _processInfoRow(
            context,
            'Current Weight',
            '${machine.currentWeight.toStringAsFixed(2)} kg',
          ),

          _processInfoRow(
            context,
            'Weight Loss',
            '${weightLoss.toStringAsFixed(2)} kg',
          ),
        ],
      ),
    );
  }

  Widget _processInfoRow(BuildContext context, String label, String value) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),

          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// LINE GRAPH PAINTER
// ============================================================

class LineChartPainter extends CustomPainter {
  final List<double> values;
  final bool isDarkMode;

  LineChartPainter({required this.values, required this.isDarkMode});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    // --------------------------------------------------------
    // GRID
    // --------------------------------------------------------

    final gridPaint = Paint()
      ..color = isDarkMode ? Colors.grey.shade800 : Colors.grey.shade200
      ..strokeWidth = 1;

    for (int i = 1; i < 5; i++) {
      final y = size.height * i / 5;

      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // --------------------------------------------------------
    // MIN / MAX
    // --------------------------------------------------------

    double minValue = values.reduce((a, b) => a < b ? a : b);

    double maxValue = values.reduce((a, b) => a > b ? a : b);

    if ((maxValue - minValue).abs() < 0.001) {
      maxValue += 1;
      minValue -= 1;
    }

    final range = maxValue - minValue;

    // --------------------------------------------------------
    // LINE
    // --------------------------------------------------------

    final linePaint = Paint()
      ..color = const Color(0xFF0F766E)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();

    for (int i = 0; i < values.length; i++) {
      final x = i == 0 ? 0.0 : size.width * i / (values.length - 1);

      final normalized = (values[i] - minValue) / range;

      final y = size.height - (normalized * size.height);

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(path, linePaint);

    // --------------------------------------------------------
    // POINTS
    // --------------------------------------------------------

    final pointPaint = Paint()
      ..color = const Color(0xFF0F766E)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < values.length; i++) {
      final x = i == 0 ? 0.0 : size.width * i / (values.length - 1);

      final normalized = (values[i] - minValue) / range;

      final y = size.height - (normalized * size.height);

      canvas.drawCircle(Offset(x, y), 3, pointPaint);
    }
  }

  @override
  bool shouldRepaint(covariant LineChartPainter oldDelegate) {
    if (oldDelegate.values.length != values.length) {
      return true;
    }

    if (oldDelegate.isDarkMode != isDarkMode) {
      return true;
    }

    for (int i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) {
        return true;
      }
    }

    return false;
  }
}
