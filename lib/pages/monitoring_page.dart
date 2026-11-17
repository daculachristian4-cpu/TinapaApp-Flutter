
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import '../services/machine_state.dart';

class MonitoringPage extends StatelessWidget {
  final MachineState machine;

  const MonitoringPage({
    super.key,
    required this.machine,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: machine,
      builder: (context, child) {
        final moistureAvailable =
            machine.hasActualChamberMoisture &&
            machine.currentChamberMoisture != null;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Monitoring'),
            centerTitle: true,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _machineStatusCard(),

                const SizedBox(height: 20),

                _sectionTitle('Live Sensor Readings'),

                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: _sensorCard(
                        title: 'Temperature',
                        value: machine.hasActualTemperature &&
                                machine.currentTemperature != null
                            ? '${machine.currentTemperature!.toStringAsFixed(1)} °C'
                            : 'No data',
                        icon: Icons.thermostat,
                        color: Colors.orange,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _sensorCard(
                        title: 'Fish Weight',
                        value: machine.hasActualWeight &&
                                machine.currentWeight != null
                            ? '${machine.currentWeight!.toStringAsFixed(2)} kg'
                            : 'No data',
                        icon: Icons.scale,
                        color: Colors.blue,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                _sensorCard(
                  title: 'Chamber Moisture',
                  value: moistureAvailable
                      ? '${machine.currentChamberMoisture!.toStringAsFixed(1)} %'
                      : 'No data',
                  icon: Icons.water_drop,
                  color: Colors.cyan,
                  fullWidth: true,
                ),

                const SizedBox(height: 20),

                _sectionTitle('Weight Loss Monitoring'),

                const SizedBox(height: 12),

                _weightLossCard(),

                const SizedBox(height: 20),

                _sectionTitle('Time Monitoring'),

                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: _informationCard(
                        title: 'Processing Time',
                        value: machine.formattedTime,
                        subtitle: 'Elapsed time',
                        icon: Icons.timer,
                        color: Colors.blue,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _informationCard(
                        title: 'Heater Interval',
                        value: machine.formattedHeaterInterval,
                        subtitle: _heaterIntervalSubtitle(),
                        icon: Icons.local_fire_department,
                        color: Colors.deepOrange,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                _sectionTitle('Process Progress'),

                const SizedBox(height: 12),

                _progressCard(),

                const SizedBox(height: 20),

                _sectionTitle('Temperature Monitoring'),

                const SizedBox(height: 12),

                _chartCard(
                  title: 'Temperature History',
                  values: machine.temperatureData,
                  labels: machine.chartLabels,
                  color: Colors.orange,
                  unit: '°C',
                ),

                const SizedBox(height: 20),

                _sectionTitle('Weight Monitoring'),

                const SizedBox(height: 12),

                _chartCard(
                  title: 'Fish Weight History',
                  values: machine.weightData,
                  labels: machine.chartLabels,
                  color: Colors.blue,
                  unit: 'kg',
                ),

                const SizedBox(height: 20),

                _sectionTitle('Component Status'),

                const SizedBox(height: 12),

                _componentStatusCard(),

                const SizedBox(height: 20),

                _sectionTitle('Process Information'),

                const SizedBox(height: 12),

                _processInformationCard(),

                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  // WEIGHT LOSS MONITORING CARD
  // ============================================================

  Widget _weightLossCard() {
    final hasData = machine.hasWeightLossData;

    final initial = machine.initialWeight;
    final current = machine.currentWeight ?? 0;
    final loss = machine.weightLoss;
    final percentage = machine.weightLossPercent;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.grey.withValues(alpha: 0.15),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Fish Weight Loss Summary',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: _weightMetric(
                  'Initial Weight',
                  hasData
                      ? '${initial.toStringAsFixed(2)} kg'
                      : 'No data',
                  Colors.blue,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _weightMetric(
                  'Current Weight',
                  hasData
                      ? '${current.toStringAsFixed(2)} kg'
                      : 'No data',
                  Colors.green,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          const Divider(),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _weightMetric(
                  'Total Weight Loss',
                  hasData
                      ? '${loss.toStringAsFixed(2)} kg'
                      : 'No data',
                  Colors.red,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _weightMetric(
                  'Weight Loss (%)',
                  hasData
                      ? '${percentage.toStringAsFixed(1)}%'
                      : 'No data',
                  Colors.deepOrange,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          if (hasData) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Weight Reduction',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '${percentage.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.deepOrange,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 8),

            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: (percentage / 100)
                    .clamp(0.0, 1.0)
                    .toDouble(),
                minHeight: 10,
                backgroundColor: Colors.grey.withValues(alpha: 0.2),
                valueColor:
                    const AlwaysStoppedAnimation<Color>(
                  Colors.deepOrange,
                ),
              ),
            ),
          ] else
            const Text(
              'Waiting for actual Load Cell reading...',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
        ],
      ),
    );
  }

  // ============================================================
  // WEIGHT METRIC
  // ============================================================

  Widget _weightMetric(
    String title,
    String value,
    Color color,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            color: Colors.grey,
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  // ============================================================
  // MACHINE STATUS
  // ============================================================

  Widget _machineStatusCard() {
    final isRunning = machine.machineRunning;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isRunning
            ? Colors.green.withValues(alpha: 0.10)
            : Colors.grey.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isRunning ? Colors.green : Colors.grey,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isRunning
                ? Icons.check_circle
                : Icons.power_settings_new,
            color: isRunning ? Colors.green : Colors.grey,
            size: 34,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Machine Status',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isRunning
                      ? 'MACHINE RUNNING'
                      : 'MACHINE STOPPED',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: isRunning ? Colors.green : Colors.grey,
                  ),
                ),
              ],
            ),
          ),
          if (machine.esp32Connected)
            const Icon(Icons.wifi, color: Colors.green)
          else
            const Icon(Icons.wifi_off, color: Colors.red),
        ],
      ),
    );
  }

  // ============================================================
  // SECTION TITLE
  // ============================================================

  Widget _sectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  // ============================================================
  // SENSOR CARD
  // ============================================================

  Widget _sensorCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    bool fullWidth = false,
  }) {
    return Container(
      width: fullWidth ? double.infinity : null,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.grey.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 25),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18,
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

  // ============================================================
  // INFORMATION CARD
  // ============================================================

  Widget _informationCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.grey.withValues(alpha: 0.15),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 25),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 11,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // HEATER INTERVAL SUBTITLE
  // ============================================================

  String _heaterIntervalSubtitle() {
    if (!machine.machineRunning) {
      return 'Configured countdown';
    }

    if (machine.heaterIntervalFinished) {
      return 'Heating finished - cooling phase';
    }

    return 'Remaining heating time';
  }

  // ============================================================
  // PROCESS PROGRESS
  // ============================================================

  Widget _progressCard() {
    final progress =
        machine.progress.clamp(0.0, 1.0).toDouble();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Processing Time Progress',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 10,
              backgroundColor: Colors.grey.withValues(alpha: 0.2),
              valueColor:
                  const AlwaysStoppedAnimation<Color>(
                Colors.blue,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            machine.heaterIntervalFinished
                ? 'Heating interval finished. Temperature monitoring continues until 25°C.'
                : 'Monitoring the active process.',
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // CHART CARD
  // ============================================================

  Widget _chartCard({
    required String title,
    required List<double> values,
    required List<String> labels,
    required Color color,
    required String unit,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 180,
            child: values.length < 2
                ? const Center(
                    child: Text(
                      'Waiting for sensor data...',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minY: _minimumChartValue(values),
                      maxY: _maximumChartValue(values),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 42,
                            getTitlesWidget: (value, meta) {
                              return Text(
                                value.toStringAsFixed(0),
                                style: const TextStyle(fontSize: 10),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 25,
                            interval: _chartLabelInterval(labels.length),
                            getTitlesWidget: (value, meta) {
                              final index = value.toInt();

                              if (index < 0 ||
                                  index >= labels.length) {
                                return const SizedBox.shrink();
                              }

                              return Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  labels[index],
                                  style: const TextStyle(fontSize: 9),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: List.generate(
                            values.length,
                            (index) => FlSpot(
                              index.toDouble(),
                              values[index],
                            ),
                          ),
                          isCurved: true,
                          color: color,
                          barWidth: 3,
                          dotData: const FlDotData(show: false),
                          belowBarData: BarAreaData(
                            show: true,
                            color: color.withValues(alpha: 0.10),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Text(
            'Unit: $unit',
            style: const TextStyle(
              fontSize: 11,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // CHART HELPERS
  // ============================================================

  double _minimumChartValue(List<double> values) {
    final minValue = values.reduce((a, b) => a < b ? a : b);

    return minValue - (minValue.abs() * 0.1 + 1);
  }

  double _maximumChartValue(List<double> values) {
    final maxValue = values.reduce((a, b) => a > b ? a : b);

    return maxValue + (maxValue.abs() * 0.1 + 1);
  }

  double _chartLabelInterval(int count) {
    if (count <= 5) return 1;

    return (count / 5).ceilToDouble();
  }

  // ============================================================
  // COMPONENT STATUS
  // ============================================================

  Widget _componentStatusCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          _componentStatusItem(
            'Heater',
            machine.heaterOn,
            Icons.local_fire_department,
          ),
          _componentStatusItem(
            'Fan',
            machine.fanOn,
            Icons.air,
          ),
          _componentStatusItem(
            'Exhaust',
            machine.exhaustRunning,
            Icons.wind_power,
          ),
          _componentStatusItem(
            'Humidifier',
            machine.humidifierRunning,
            Icons.water,
          ),
          _componentStatusItem(
            'Temperature Sensor',
            machine.hasActualTemperature,
            Icons.thermostat,
          ),
          _componentStatusItem(
            'Weight Sensor',
            machine.hasActualWeight,
            Icons.scale,
          ),
          _componentStatusItem(
            'Chamber Moisture Sensor',
            machine.hasActualChamberMoisture,
            Icons.water_drop,
          ),
        ],
      ),
    );
  }

  Widget _componentStatusItem(
    String title,
    bool active,
    IconData icon,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, size: 21, color: Colors.grey),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          Text(
            active ? 'ACTIVE' : 'OFF',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: active ? Colors.green : Colors.grey,
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            active ? Icons.check_circle : Icons.circle_outlined,
            size: 17,
            color: active ? Colors.green : Colors.grey,
          ),
        ],
      ),
    );
  }

  // ============================================================
  // PROCESS INFORMATION
  // ============================================================

  Widget _processInformationCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          _infoRow('Process ID', '-'),

          _infoRow('Machine Mode', machine.machineMode),

          _infoRow(
            'Target Temperature',
            '${machine.targetTemperature.toStringAsFixed(1)} °C',
          ),

          _infoRow(
            'Process Duration',
            machine.formattedProcessDuration,
          ),

          _infoRow(
            'Heater Interval',
            machine.formattedHeaterInterval,
          ),

          _infoRow(
            'Initial Fish Weight',
            '${machine.initialWeight.toStringAsFixed(2)} kg',
          ),

          _infoRow(
            'Current Fish Weight',
            machine.hasActualWeight &&
                    machine.currentWeight != null
                ? '${machine.currentWeight!.toStringAsFixed(2)} kg'
                : 'No data',
          ),

          _infoRow(
            'Weight Loss',
            machine.hasWeightLossData
                ? '${machine.weightLoss.toStringAsFixed(2)} kg'
                : 'No data',
          ),

          _infoRow(
            'Weight Loss Percentage',
            machine.hasWeightLossData
                ? '${machine.weightLossPercent.toStringAsFixed(1)}%'
                : 'No data',
          ),
        ],
      ),
    );
  }

  // ============================================================
  // INFORMATION ROW
  // ============================================================

  Widget _infoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                color: Colors.grey,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
