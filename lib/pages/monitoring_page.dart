import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import '../services/machine_state.dart';

class MonitoringPage extends StatelessWidget {
  final MachineState machine;

  const MonitoringPage({super.key, required this.machine});

  //============================================================
  // TEMPERATURE DISPLAY
  //============================================================

  String get temperatureDisplay {
    if (!machine.esp32Connected) {
      return 'Disconnected';
    }

    if (!machine.physicalSystemOn) return 'Machine OFF';

    if (!machine.hasActualTemperature || machine.currentTemperature == null) {
      return 'No data';
    }

    return '${machine.currentTemperature!.toStringAsFixed(2)} °C';
  }

  //============================================================
  // FISH WEIGHT DISPLAY
  //============================================================

  String get weightDisplay {
    if (!machine.esp32Connected) {
      return 'Disconnected';
    }

    if (!machine.physicalSystemOn) return 'Machine OFF';

    if (machine.weightUnstable) {
      return 'Unstable';
    }

    if (machine.weightTaring) {
      return 'Taring...';
    }

    if (machine.weightSensorError) {
      return 'Sensor error';
    }

    if (!machine.hasActualWeight || machine.currentWeight == null) {
      return 'No data';
    }

    final grams = machine.currentWeight! * 1000.0;

    return '${grams.toStringAsFixed(2)} g';
  }

  //============================================================
  // BUILD MONITORING PAGE
  //============================================================

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: machine,

      builder: (context, child) {
        return Scaffold(
          appBar: AppBar(title: const Text('Monitoring'), centerTitle: true),

          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                //==============================================
                // MACHINE STATUS
                //==============================================

                _machineStatusCard(),

                const SizedBox(height: 20),

                //==============================================
                // LIVE SENSOR READINGS
                //==============================================
                _sectionTitle('Live Sensor Readings'),

                const SizedBox(height: 12),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Expanded(
                      child: _sensorCard(
                        title: 'Chamber Temperature',

                        value: temperatureDisplay,

                        sensor: 'MAX6675',

                        icon: Icons.thermostat,

                        color: Colors.orange,
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: _sensorCard(
                        title: 'Fish Weight',

                        value: weightDisplay,

                        sensor: 'HX711 Load Cell',

                        icon: Icons.scale,

                        color: Colors.blue,
                      ),
                    ),
                  ],
                ),

                //==============================================
                // LOAD CELL STATUS
                //==============================================
                if (machine.machineRunning &&
                    machine.esp32Connected &&
                    !machine.hasActualWeight) ...[
                  const SizedBox(height: 12),

                  _weightStatusCard(),
                ],

                const SizedBox(height: 20),

                //==============================================
                // COMPONENT STATUS
                //==============================================
                _sectionTitle('Component Status'),

                const SizedBox(height: 12),

                _componentStatusCard(),

                const SizedBox(height: 20),

                //==============================================
                // WEIGHT LOSS MONITORING
                //==============================================
                _sectionTitle('Weight Loss Monitoring'),

                const SizedBox(height: 12),

                _weightLossCard(),

                const SizedBox(height: 20),

                //==============================================
                // TIME MONITORING
                //==============================================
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
                        title: 'Drying Timer',

                        value: machine.isManualMode
                            ? 'Manual'
                            : machine.formattedHeaterInterval,

                        subtitle: _heaterIntervalSubtitle(),

                        icon: Icons.hourglass_bottom,

                        color: Colors.deepOrange,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                //==============================================
                // PROCESS PROGRESS
                //==============================================
                _sectionTitle('Process Progress'),

                const SizedBox(height: 12),

                _progressCard(),

                const SizedBox(height: 20),

                //==============================================
                // TEMPERATURE MONITORING GRAPH
                //==============================================
                _sectionTitle('Temperature Monitoring'),

                const SizedBox(height: 12),

                _chartCard(
                  title: 'Chamber Temperature History',

                  values: machine.temperatureData,

                  labels: machine.chartLabels,

                  color: Colors.orange,

                  unit: '°C',
                ),

                const SizedBox(height: 20),

                //==============================================
                // WEIGHT MONITORING GRAPH
                //==============================================
                _sectionTitle('Weight Monitoring'),

                if (machine.physicalSystemOn && machine.esp32Connected &&
                    machine.hasActualWeight && machine.currentWeight! < 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Negative weight: inspect the weighing platform and tare the empty tray when idle. This is a sensor reading, not a valid fish mass.',
                      style: TextStyle(color: Colors.orange)),
                  ),

                const SizedBox(height: 12),

                _chartCard(
                  title: 'HX711 Weight History (signed readings)',

                  // Convert stored kilograms to grams
                  // for the monitoring graph.
                  values: machine.weightData
                      .map((weight) => weight * 1000.0)
                      .toList(),

                  labels: machine.chartLabels,

                  color: Colors.blue,

                  unit: 'g',
                ),

                const SizedBox(height: 20),

                //==============================================
                // PROCESS INFORMATION
                //==============================================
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

  //============================================================
  // LOAD CELL STATUS CARD
  //============================================================

  Widget _weightStatusCard() {
    late String message;

    late IconData icon;

    late Color color;

    if (machine.weightUnstable) {
      message =
          'The weighing platform is unstable. '
          'Weight reading will resume once the platform '
          'becomes stable.';

      icon = Icons.warning_amber_rounded;

      color = Colors.orange;
    } else if (machine.weightTaring) {
      message =
          'The load cell is currently taring. '
          'Keep the platform empty and stationary.';

      icon = Icons.hourglass_bottom;

      color = Colors.orange;
    } else if (machine.weightSensorError) {
      message =
          'Load cell data is unavailable. '
          'Check the HX711 connection.';

      icon = Icons.error_outline;

      color = Colors.red;
    } else {
      message = 'Waiting for a valid stable load cell reading.';

      icon = Icons.hourglass_empty;

      color = Colors.grey;
    }

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),

        borderRadius: BorderRadius.circular(12),

        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),

      child: Row(
        children: [
          Icon(icon, color: color),

          const SizedBox(width: 10),

          Expanded(
            child: Text(
              message,

              style: TextStyle(
                color: color,

                fontSize: 12,

                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // WEIGHT LOSS MONITORING CARD
  //============================================================

  Widget _weightLossCard() {
    final hasData = machine.hasWeightLossData && machine.esp32Connected;

    final initial = machine.initialWeight * 1000.0;

    final current = (machine.currentWeight ?? 0.0) * 1000.0;

    final loss = machine.weightLoss * 1000.0;

    final percentage = machine.weightLossPercent;

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          const Text(
            'Fish Weight Loss Summary',

            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 16),

          //====================================================
          // INITIAL AND CURRENT WEIGHT
          //====================================================
          Row(
            children: [
              Expanded(
                child: _weightMetric(
                  'Initial Weight',

                  machine.initialWeight > 0
                      ? '${initial.toStringAsFixed(2)} g'
                      : 'No data',

                  Colors.blue,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _weightMetric(
                  'Current Weight',

                  machine.esp32Connected && machine.hasActualWeight
                      ? '${current.toStringAsFixed(2)} g'
                      : weightDisplay,

                  Colors.green,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          const Divider(),

          const SizedBox(height: 12),

          //====================================================
          // WEIGHT LOSS AND PERCENTAGE
          //====================================================
          Row(
            children: [
              Expanded(
                child: _weightMetric(
                  'Total Weight Loss',

                  hasData ? '${loss.toStringAsFixed(2)} g' : 'No data',

                  Colors.red,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _weightMetric(
                  'Weight Loss (%)',

                  hasData ? '${percentage.toStringAsFixed(1)}%' : 'No data',

                  Colors.deepOrange,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          //====================================================
          // WEIGHT LOSS PROGRESS BAR
          //====================================================
          if (hasData) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,

              children: [
                const Text(
                  'Weight Reduction',

                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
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
                value: (percentage / 100).clamp(0.0, 1.0).toDouble(),

                minHeight: 10,

                backgroundColor: Colors.grey.withValues(alpha: 0.2),

                valueColor: const AlwaysStoppedAnimation<Color>(
                  Colors.deepOrange,
                ),
              ),
            ),
          ] else
            Text(
              !machine.esp32Connected
                  ? 'ESP32 connection is unavailable.'
                  : machine.weightUnstable
                  ? 'Waiting for the load cell to stabilize.'
                  : machine.weightTaring
                  ? 'Waiting for tare completion.'
                  : 'Waiting for initial weight and '
                        'a valid load cell reading.',

              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
        ],
      ),
    );
  }

  //============================================================
  // WEIGHT METRIC
  //============================================================

  Widget _weightMetric(String title, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey)),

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

  //============================================================
  // MACHINE STATUS CARD
  //============================================================

  Widget _machineStatusCard() {
    late String statusText;

    late Color statusColor;

    late IconData statusIcon;

    if (machine.heaterFault || machine.faultCoolingMode) {
      statusText = 'MACHINE FAULT';

      statusColor = Colors.red;

      statusIcon = Icons.warning_amber_rounded;
    } else if (!machine.esp32Connected) {
      statusText = 'ESP32 DISCONNECTED';

      statusColor = Colors.red;

      statusIcon = Icons.wifi_off;
    } else if (machine.normalCoolingActive || machine.safetyCoolingActive) {
      statusText = 'MACHINE COOLING';
      statusColor = Colors.orange;
      statusIcon = Icons.ac_unit;
    } else if (machine.physicalSystemOn) {
      statusText = 'MACHINE ON';

      statusColor = Colors.green;

      statusIcon = Icons.check_circle;
    } else {
      statusText = 'MACHINE STOPPED';

      statusColor = Colors.grey;

      statusIcon = Icons.power_settings_new;
    }

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.10),

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: statusColor, width: 1),
      ),

      child: Row(
        children: [
          Icon(statusIcon, color: statusColor, size: 34),

          const SizedBox(width: 14),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                const Text(
                  'Machine Status',

                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),

                const SizedBox(height: 4),

                Text(
                  statusText,

                  style: TextStyle(
                    fontSize: 17,

                    fontWeight: FontWeight.bold,

                    color: statusColor,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  machine.stageDescription,

                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),

                if (!machine.esp32Connected && machine.machineRunning) ...[
                  const SizedBox(height: 8),

                  const Text(
                    'Connection lost. Check the physical '
                    'machine immediately.',

                    style: TextStyle(
                      color: Colors.red,

                      fontSize: 12,

                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],

                if (machine.heaterFault) ...[
                  const SizedBox(height: 8),

                  const Text(
                    'Heater fault detected. '
                    'Do not restart the heater.',

                    style: TextStyle(
                      color: Colors.red,

                      fontSize: 12,

                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(width: 8),

          Icon(
            machine.esp32Connected ? Icons.wifi : Icons.wifi_off,

            color: machine.esp32Connected ? Colors.green : Colors.red,
          ),
        ],
      ),
    );
  }

  //============================================================
  // SECTION TITLE
  //============================================================

  Widget _sectionTitle(String title) {
    return Text(
      title,

      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
    );
  }

  //============================================================
  // SENSOR CARD
  //============================================================

  Widget _sensorCard({
    required String title,
    required String value,
    required String sensor,
    required IconData icon,
    required Color color,
  }) {
    Color valueColor = color;

    if (value == 'Sensor error' || value == 'Disconnected') {
      valueColor = Colors.red;
    } else if (value == 'Unstable' || value == 'Taring...') {
      valueColor = Colors.orange;
    } else if (value == 'No data') {
      valueColor = Colors.grey;
    }

    return Container(
      constraints: const BoxConstraints(minHeight: 160),

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),

        borderRadius: BorderRadius.circular(14),

        border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Container(
            padding: const EdgeInsets.all(10),

            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),

              borderRadius: BorderRadius.circular(12),
            ),

            child: Icon(icon, color: color, size: 25),
          ),

          const SizedBox(height: 12),

          Text(
            title,

            maxLines: 2,

            overflow: TextOverflow.ellipsis,

            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),

          const SizedBox(height: 5),

          FittedBox(
            fit: BoxFit.scaleDown,

            alignment: Alignment.centerLeft,

            child: Text(
              value,

              style: TextStyle(
                fontSize: 21,

                fontWeight: FontWeight.bold,

                color: valueColor,
              ),
            ),
          ),

          const SizedBox(height: 6),

          Text(
            sensor,

            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  //============================================================
  // INFORMATION CARD
  //============================================================

  Widget _informationCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 145),

      padding: const EdgeInsets.all(15),

      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.08),

        borderRadius: BorderRadius.circular(14),

        border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Icon(icon, color: color, size: 25),

          const SizedBox(height: 10),

          Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey)),

          const SizedBox(height: 5),

          FittedBox(
            fit: BoxFit.scaleDown,

            alignment: Alignment.centerLeft,

            child: Text(
              value,

              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),

          const SizedBox(height: 4),

          Text(
            subtitle,

            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  //============================================================
  // DRYING TIMER SUBTITLE
  //============================================================

  String _heaterIntervalSubtitle() {
    if (machine.isManualMode) {
      return 'Manual operation';
    }

    if (!machine.machineRunning) {
      return 'Configured countdown';
    }

    if (machine.processStage == 'FAULT_COOLING') {
      return 'Heater fault detected';
    }

    if (machine.heaterIntervalFinished || machine.processStage == 'COOLING') {
      return 'Drying finished';
    }

    if (!machine.dryingTargetReached) {
      return 'Waiting for 65°C target';
    }

    if (!machine.hasActualTemperature ||
        !machine.esp32Connected ||
        !machine.heaterOn) {
      return 'Countdown paused';
    }

    return 'Remaining drying time';
  }

  //============================================================
  // PROCESS PROGRESS
  //============================================================

  Widget _progressCard() {
    double progress = 0.0;

    if (machine.processStage == 'COMPLETED') {
      progress = 1.0;
    } else if (machine.isAutomaticMode && machine.heaterIntervalDuration > 0) {
      progress =
          (machine.heaterIntervalDuration - machine.heaterIntervalRemaining) /
          machine.heaterIntervalDuration;
    }

    progress = progress.clamp(0.0, 1.0).toDouble();

    late String description;

    if (!machine.esp32Connected && machine.machineRunning) {
      description =
          'ESP32 connection lost. '
          'Check the physical machine.';
    } else if (machine.processStage == 'FAULT_COOLING') {
      description =
          'Heater fault detected. Safety cooling '
          'target is 30°C.';
    } else if (machine.processStage == 'FAULT') {
      description = 'The process ended due to a machine fault.';
    } else if (machine.processStage == 'COMPLETED') {
      description = 'Processing and final cooling completed.';
    } else if (machine.processStage == 'STOPPED') {
      description = 'The processing operation has been stopped.';
    } else if (machine.processStage == 'COOLING') {
      description =
          'Drying finished. Fan and Exhaust '
          'must remain active until the chamber '
          'reaches 35°C.';
    } else if (!machine.machineRunning) {
      description = 'Waiting for the next processing operation.';
    } else if (machine.isManualMode) {
      description =
          'Manual operation is in progress. '
          'Elapsed processing time is being monitored.';
    } else if (!machine.dryingTargetReached) {
      description =
          'Waiting for the chamber to reach '
          'the 65°C drying target.';
    } else if (!machine.hasActualTemperature || !machine.heaterOn) {
      description =
          'Drying countdown is paused. '
          'Waiting for valid operating conditions.';
    } else {
      description = 'Drying countdown is in progress.';
    }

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
              Expanded(
                child: Text(
                  machine.isManualMode
                      ? 'Manual Processing'
                      : 'Drying Timer Progress',

                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),

              Text(
                machine.isManualMode
                    ? machine.formattedTime
                    : '${(progress * 100).toStringAsFixed(0)}%',

                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),

          const SizedBox(height: 14),

          if (machine.isAutomaticMode)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),

              child: LinearProgressIndicator(
                value: progress,

                minHeight: 10,

                backgroundColor: Colors.grey.withValues(alpha: 0.2),

                valueColor: const AlwaysStoppedAnimation<Color>(Colors.blue),
              ),
            ),

          const SizedBox(height: 12),

          Text(
            description,

            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  //============================================================
  // CHART CARD
  //============================================================

  Widget _chartCard({
    required String title,
    required List<double> values,
    required List<String> labels,
    required Color color,
    required String unit,
  }) {
    final chartCount = values.length < labels.length
        ? values.length
        : labels.length;

    final chartValues = <double>[];

    final chartLabels = <String>[];

    // Retain only valid numeric measurements.

    for (int index = 0; index < chartCount; index++) {
      if (values[index].isFinite) {
        chartValues.add(values[index]);

        chartLabels.add(labels[index]);
      }
    }

    final latestValue = chartValues.isNotEmpty ? chartValues.last : null;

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
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),

          const SizedBox(height: 8),

          Text(
            latestValue != null
                ? 'Last recorded: '
                      '${latestValue.toStringAsFixed(2)} $unit'
                : 'No recorded measurements',

            style: TextStyle(
              fontSize: 13,

              color: color,

              fontWeight: FontWeight.w600,
            ),
          ),

          const SizedBox(height: 18),

          SizedBox(
            height: 200,

            child: chartValues.length < 2
                ? const Center(
                    child: Text(
                      'Waiting for sensor data...',

                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minX: 0,

                      maxX: (chartValues.length - 1).toDouble(),

                      minY: _minimumChartValue(chartValues),

                      maxY: _maximumChartValue(chartValues),

                      //========================================
                      // GRID
                      //========================================
                      gridData: const FlGridData(
                        show: true,

                        drawVerticalLine: false,
                      ),

                      borderData: FlBorderData(show: false),

                      //========================================
                      // TOUCH INFORMATION
                      //========================================
                      lineTouchData: LineTouchData(
                        enabled: true,

                        touchTooltipData: LineTouchTooltipData(
                          getTooltipItems: (spots) {
                            return spots.map((spot) {
                              return LineTooltipItem(
                                '${spot.y.toStringAsFixed(2)} $unit',

                                TextStyle(
                                  color: color,

                                  fontWeight: FontWeight.bold,
                                ),
                              );
                            }).toList();
                          },
                        ),
                      ),

                      //========================================
                      // CHART TITLES
                      //========================================
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),

                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),

                        //======================================
                        // Y AXIS
                        //======================================
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,

                            reservedSize: 48,

                            getTitlesWidget: (value, meta) {
                              return Text(
                                value.toStringAsFixed(1),

                                style: const TextStyle(fontSize: 10),
                              );
                            },
                          ),
                        ),

                        //======================================
                        // X AXIS
                        //======================================
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,

                            reservedSize: 30,

                            interval: _chartLabelInterval(chartLabels.length),

                            getTitlesWidget: (value, meta) {
                              if (value != value.roundToDouble()) {
                                return const SizedBox.shrink();
                              }

                              final index = value.toInt();

                              if (index < 0 || index >= chartLabels.length) {
                                return const SizedBox.shrink();
                              }

                              return Padding(
                                padding: const EdgeInsets.only(top: 8),

                                child: Text(
                                  chartLabels[index],

                                  style: const TextStyle(fontSize: 9),
                                ),
                              );
                            },
                          ),
                        ),
                      ),

                      //========================================
                      // CHART DATA
                      //========================================
                      lineBarsData: [
                        LineChartBarData(
                          spots: List.generate(
                            chartValues.length,

                            (index) =>
                                FlSpot(index.toDouble(), chartValues[index]),
                          ),

                          // Straight lines prevent exaggerated
                          // curves between sensor measurements.
                          isCurved: false,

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

            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),

          const SizedBox(height: 4),

          Text(
            unit == 'g'
                ? 'Only accepted stable load cell samples '
                      'are included.'
                : 'Recorded MAX6675 chamber temperature samples.',

            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  //============================================================
  // CHART HELPERS
  //============================================================

  double _minimumChartValue(List<double> values) {
    if (values.isEmpty) {
      return 0.0;
    }

    final minValue = values.reduce((a, b) => a < b ? a : b);

    final maxValue = values.reduce((a, b) => a > b ? a : b);

    final range = maxValue - minValue;

    final padding = range > 0 ? range * 0.20 + 0.5 : 1.0;

    final lower = minValue - padding;

    return lower;
  }

  double _maximumChartValue(List<double> values) {
    if (values.isEmpty) {
      return 1.0;
    }

    final minValue = values.reduce((a, b) => a < b ? a : b);

    final maxValue = values.reduce((a, b) => a > b ? a : b);

    final range = maxValue - minValue;

    final padding = range > 0 ? range * 0.20 + 0.5 : 1.0;

    return maxValue + padding;
  }

  double _chartLabelInterval(int count) {
    if (count <= 5) {
      return 1.0;
    }

    return (count / 5).ceilToDouble();
  }

  //============================================================
  // COMPONENT STATUS CARD
  //============================================================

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
          //====================================================
          // FAN STATUS
          //====================================================

          _componentStatusItem('Fan', machine.fanOn, Icons.air),

          //====================================================
          // EXHAUST STATUS
          //====================================================
          _componentStatusItem(
            'Exhaust',

            machine.exhaustRunning,

            Icons.wind_power,
          ),

          //====================================================
          // HEATER STATUS
          //====================================================
          _componentStatusItem(
            'Heater',

            machine.heaterOn,

            Icons.local_fire_department,

            customStatus: machine.heaterFault ? 'FAULT' : null,
          ),

          const Divider(),

          //====================================================
          // TEMPERATURE SENSOR
          //====================================================
          _componentStatusItem(
            'MAX6675 Temperature Sensor',

            machine.hasActualTemperature,

            Icons.thermostat,

            availableLabel: true,
          ),

          //====================================================
          // LOAD CELL SENSOR
          //====================================================
          _componentStatusItem(
            'HX711 Weight Sensor',

            machine.hasActualWeight,

            Icons.scale,

            availableLabel: true,

            customStatus: machine.weightUnstable
                ? 'UNSTABLE'
                : machine.weightTaring
                ? 'TARING'
                : machine.weightSensorError
                ? 'NO DATA'
                : null,
          ),

          const Divider(),

          //====================================================
          // ESP32 CONNECTION
          //====================================================
          _componentStatusItem(
            'ESP32 Connection',

            machine.esp32Connected,

            Icons.memory,

            customStatus: machine.esp32Connected ? 'CONNECTED' : 'OFFLINE',
          ),
        ],
      ),
    );
  }

  //============================================================
  // COMPONENT STATUS ITEM
  //============================================================

  Widget _componentStatusItem(
    String title,
    bool active,
    IconData icon, {
    bool availableLabel = false,
    String? customStatus,
  }) {
    String statusText;

    Color statusColor;

    if (customStatus == 'FAULT') {
      statusText = 'FAULT';

      statusColor = Colors.red;
    } else if (!machine.esp32Connected) {
      statusText = 'OFFLINE';

      statusColor = Colors.red;
    } else if (customStatus != null) {
      statusText = customStatus;

      switch (customStatus) {
        case 'FAULT':
        case 'ERROR':
        case 'OFFLINE':
          statusColor = Colors.red;
          break;

        case 'UNSTABLE':
        case 'TARING':
          statusColor = Colors.orange;
          break;

        case 'CONNECTED':
          statusColor = Colors.green;
          break;

        default:
          statusColor = Colors.grey;
      }
    } else if (availableLabel) {
      if (!machine.machineRunning) {
        statusText = 'IDLE';

        statusColor = Colors.grey;
      } else {
        statusText = active ? 'AVAILABLE' : 'NO DATA';

        statusColor = active ? Colors.green : Colors.grey;
      }
    } else {
      statusText = active ? 'ON' : 'OFF';

      statusColor = active ? Colors.green : Colors.grey;
    }

    final isConfirmedActive =
        statusText == 'ON' ||
        statusText == 'AVAILABLE' ||
        statusText == 'CONNECTED';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),

      child: Row(
        children: [
          Icon(icon, size: 21, color: Colors.grey),

          const SizedBox(width: 12),

          Expanded(child: Text(title, style: const TextStyle(fontSize: 13))),

          const SizedBox(width: 8),

          Text(
            statusText,

            style: TextStyle(
              fontSize: 11,

              fontWeight: FontWeight.bold,

              color: statusColor,
            ),
          ),

          const SizedBox(width: 8),

          Icon(
            isConfirmedActive ? Icons.check_circle : Icons.circle_outlined,

            size: 17,

            color: statusColor,
          ),
        ],
      ),
    );
  }

  //============================================================
  // PROCESS INFORMATION
  //============================================================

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
          _infoRow('Process ID', machine.currentProcessId?.toString() ?? '-'),

          _infoRow('Machine Mode', machine.machineMode),

          _infoRow('Process Stage', machine.stageDescription),

          const Divider(),

          //====================================================
          // TEMPERATURE INFORMATION
          //====================================================
          _infoRow('Chamber Temperature', temperatureDisplay),

          _infoRow(
            'MAX6675 Readiness Target',

            '${machine.targetTemperature.toStringAsFixed(1)} °C',
          ),

          if (machine.processStage == 'COOLING')
            _infoRow(
              'Final Cooling Target',

              '${MachineState.coolingTargetTemperature.toStringAsFixed(0)} °C',
            ),

          if (machine.processStage == 'FAULT_COOLING')
            _infoRow(
              'Safety Cooling Target',

              '${MachineState.safetyCoolingTargetTemperature.toStringAsFixed(0)} °C',
            ),

          const Divider(),

          //====================================================
          // TIME INFORMATION
          //====================================================
          _infoRow('Process Duration', machine.formattedProcessDuration),

          if (machine.isAutomaticMode)
            _infoRow('Drying Timer', machine.formattedHeaterInterval),

          const Divider(),

          //====================================================
          // WEIGHT INFORMATION
          //====================================================
          _infoRow(
            'Initial Fish Weight',

            machine.initialWeight > 0
                ? '${(machine.initialWeight * 1000).toStringAsFixed(2)} g'
                : 'No data',
          ),

          _infoRow('Current Fish Weight', weightDisplay),

          _infoRow(
            'Weight Loss',

            machine.hasWeightLossData && machine.esp32Connected
                ? '${(machine.weightLoss * 1000).toStringAsFixed(2)} g'
                : 'No data',
          ),

          _infoRow(
            'Weight Loss Percentage',

            machine.hasWeightLossData && machine.esp32Connected
                ? '${machine.weightLossPercent.toStringAsFixed(1)}%'
                : 'No data',
          ),

          const Divider(),

          //====================================================
          // FAN AND EXHAUST INFORMATION
          //====================================================
          _infoRow(
            'Fan',

            !machine.esp32Connected
                ? 'Unknown'
                : machine.fanOn
                ? 'ON'
                : 'OFF',
          ),

          _infoRow(
            'Exhaust',

            !machine.esp32Connected
                ? 'Unknown'
                : machine.exhaustRunning
                ? 'ON'
                : 'OFF',
          ),
        ],
      ),
    );
  }

  //============================================================
  // INFORMATION ROW
  //============================================================

  Widget _infoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Expanded(
            child: Text(
              title,

              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
          ),

          const SizedBox(width: 12),

          Flexible(
            child: Text(
              value,

              textAlign: TextAlign.end,

              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
