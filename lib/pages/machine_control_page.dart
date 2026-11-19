import 'package:flutter/material.dart';

import '../services/machine_state.dart';

class MachineControlPage extends StatefulWidget {
  final MachineState machine;
  final VoidCallback? onProcessStarted;

  const MachineControlPage({
    super.key,
    required this.machine,
    this.onProcessStarted,
  });

  @override
  State<MachineControlPage> createState() => _MachineControlPageState();
}

class _MachineControlPageState extends State<MachineControlPage> {
  late final TextEditingController targetController;
  late final TextEditingController heaterMinutesController;
  late final TextEditingController heaterSecondsController;
  late final TextEditingController smokingMinutesController;
  late final TextEditingController smokingSecondsController;
  late final TextEditingController weightController;

  String selectedMode = 'Automatic';

  MachineState get machine => widget.machine;

  bool get isAutomatic => selectedMode == 'Automatic';
  bool get isManual => selectedMode == 'Manual';

  bool get isSmoking =>
      machine.machineRunning && machine.processStage == 'SMOKING';

  @override
  void initState() {
    super.initState();

    targetController = TextEditingController(
      text: machine.targetTemperature.toStringAsFixed(0),
    );

    heaterMinutesController = TextEditingController(
      text: (machine.heaterIntervalDuration ~/ 60).toString(),
    );

    heaterSecondsController = TextEditingController(
      text: (machine.heaterIntervalDuration % 60).toString(),
    );

    smokingMinutesController = TextEditingController(
      text: (machine.smokingIntervalDuration ~/ 60).toString(),
    );

    smokingSecondsController = TextEditingController(
      text: (machine.smokingIntervalDuration % 60).toString(),
    );

    weightController = TextEditingController(
      text: machine.initialWeight > 0
          ? machine.initialWeight.toStringAsFixed(2)
          : '',
    );

    selectedMode = machine.machineMode;

    machine.addListener(_refresh);
  }

  void _refresh() {
    if (!mounted) return;

    // Keep the displayed smoking interval synchronized with MachineState
    // when the fields are not currently being edited.
    if (!smokingMinutesController.selection.isValid ||
        !smokingSecondsController.selection.isValid) {
      _syncSmokingControllers();
    }

    setState(() {});
  }

  void _syncSmokingControllers() {
    final minutes = machine.smokingIntervalDuration ~/ 60;
    final seconds = machine.smokingIntervalDuration % 60;

    if (!smokingMinutesController.selection.isValid) {
      smokingMinutesController.text = minutes.toString();
    }

    if (!smokingSecondsController.selection.isValid) {
      smokingSecondsController.text = seconds.toString();
    }
  }

  @override
  void dispose() {
    machine.removeListener(_refresh);

    targetController.dispose();
    heaterMinutesController.dispose();
    heaterSecondsController.dispose();
    smokingMinutesController.dispose();
    smokingSecondsController.dispose();
    weightController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final bool controlsEnabled = machine.relayControlsEnabled;

    final bool heaterControlEnabled = controlsEnabled && isManual;

    final bool fanControlEnabled =
        controlsEnabled && (!isAutomatic || machine.processStage != 'DRYING');

    final bool humidifierControlEnabled =
        controlsEnabled &&
        (!isAutomatic ||
            machine.processStage == 'SMOKING' ||
            machine.humidifierRunning);

    final bool exhaustControlEnabled =
        controlsEnabled && (!isAutomatic || machine.processStage != 'DRYING');

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Machine Control',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Configure and control the tinapa processing machine.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),

          const SizedBox(height: 12),

          _buildConnectionStatus(context),

          const SizedBox(height: 20),

          // MACHINE MODE
          _controlCard(
            context: context,
            title: 'Machine Mode',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedMode,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Select Mode',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'Automatic',
                      child: Text('Automatic'),
                    ),
                    DropdownMenuItem(value: 'Manual', child: Text('Manual')),
                  ],
                  onChanged: machine.machineRunning
                      ? null
                      : (value) {
                          if (value == null) return;

                          setState(() {
                            selectedMode = value;

                            if (value == 'Automatic') {
                              targetController.text = '90';
                            }
                          });
                        },
                ),

                const SizedBox(height: 12),

                _buildModeInformation(context),
              ],
            ),
          ),

          // TARGET TEMPERATURE
          _controlCard(
            context: context,
            title: 'Target Temperature',
            child: TextField(
              controller: targetController,
              enabled: !machine.machineRunning && isManual,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                suffixText: '°C',
                border: const OutlineInputBorder(),
                labelText: 'Temperature',
                helperText: isAutomatic
                    ? 'Automatic Mode uses a fixed drying target of 90°C.'
                    : 'Manual Mode temperature setting.',
              ),
            ),
          ),

          // DRYING DURATION
          _controlCard(
            context: context,
            title: 'Drying Duration',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: heaterMinutesController,
                        enabled: !machine.machineRunning && isAutomatic,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: 'min',
                          border: OutlineInputBorder(),
                          labelText: 'Minutes',
                        ),
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: TextField(
                        controller: heaterSecondsController,
                        enabled: !machine.machineRunning && isAutomatic,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: 'sec',
                          border: OutlineInputBorder(),
                          labelText: 'Seconds',
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                Row(
                  children: [
                    const Icon(Icons.timer_outlined, color: Color(0xFF0F766E)),

                    const SizedBox(width: 8),

                    Expanded(
                      child: Text(
                        machine.machineRunning && machine.isAutomaticMode
                            ? 'Remaining: ${machine.formattedHeaterInterval}'
                            : isAutomatic
                            ? 'Default drying duration: 05:00'
                            : 'Drying timer is used in Automatic Mode.',
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),

                if (machine.heaterIntervalFinished)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Drying timer finished. Heater OFF. '
                      'Waiting for chamber temperature to reach 30°C.',
                      style: TextStyle(
                        color: Colors.green,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // SMOKING DURATION
          _controlCard(
            context: context,
            title: 'Smoking Duration',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: smokingMinutesController,
                        enabled: !isSmoking,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: 'min',
                          border: OutlineInputBorder(),
                          labelText: 'Minutes',
                        ),
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: TextField(
                        controller: smokingSecondsController,
                        enabled: !isSmoking,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: 'sec',
                          border: OutlineInputBorder(),
                          labelText: 'Seconds',
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                Row(
                  children: [
                    const Icon(Icons.smoking_rooms, color: Color(0xFF0F766E)),

                    const SizedBox(width: 8),

                    Expanded(
                      child: Text(
                        isSmoking
                            ? 'Smoking remaining: ${machine.formattedSmokingTime}'
                            : 'Saved interval: ${machine.formattedSmokingTime == '00:00' ? _formatDuration(machine.smokingIntervalDuration) : _formatDuration(machine.smokingIntervalDuration)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: isSmoking ? null : _saveSmokingInterval,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('APPLY SMOKING INTERVAL'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  isSmoking
                      ? 'Smoking interval is locked while the Smoking countdown is active.'
                      : 'Default: 05:00 | Minimum: 01:00 | Maximum: 60:00. '
                            'Apply your selected interval before starting the process.',
                  style: TextStyle(
                    fontSize: 12,
                    color: isSmoking
                        ? Colors.orange
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  'The smoking countdown starts when the machine enters '
                  'the SMOKING stage. Heater remains OFF while the humidifier '
                  'produces smoke.',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          // INITIAL FISH WEIGHT
          _controlCard(
            context: context,
            title: 'Initial Fish Weight',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: weightController,
                  enabled: !machine.machineRunning,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    suffixText: 'kg',
                    border: OutlineInputBorder(),
                    labelText: 'Initial Fish Weight',
                    helperText: 'Enter the starting weight of your fish.',
                  ),
                ),

                const SizedBox(height: 12),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Live HX711 Reading',
                        style: TextStyle(fontSize: 12),
                      ),

                      const SizedBox(height: 5),

                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              machine.hasActualWeight &&
                                      machine.currentWeight! > 0
                                  ? '${machine.currentWeight!.toStringAsFixed(2)} kg'
                                  : 'Waiting for weight sensor...',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),

                          Icon(
                            machine.hasActualWeight &&
                                    machine.currentWeight! > 0
                                ? Icons.check_circle
                                : Icons.warning_amber_rounded,
                            color:
                                machine.hasActualWeight &&
                                    machine.currentWeight! > 0
                                ? Colors.green
                                : Colors.orange,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                Text(
                  machine.machineRunning
                      ? 'Initial weight is locked during processing.'
                      : 'Enter the starting weight before starting the process. '
                            'The HX711 will monitor the actual weight after '
                            'the machine turns ON.',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  machine.hasActualWeight && machine.currentWeight! > 0
                      ? 'Weight sensor is receiving live data.'
                      : 'Weight monitoring will start automatically when '
                            'the machine is ON and HX711 sends a valid reading.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: machine.hasActualWeight && machine.currentWeight! > 0
                        ? Colors.green
                        : Colors.orange,
                  ),
                ),
              ],
            ),
          ),

          // MANUAL CONTROLS
          _controlCard(
            context: context,
            title: 'Manual Controls',
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: heaterControlEnabled ? _toggleHeater : null,
                        icon: const Icon(Icons.local_fire_department),
                        label: Text(
                          machine.heaterOn ? 'Heater ON' : 'Heater OFF',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: machine.heaterOn
                              ? Colors.orange
                              : null,
                          foregroundColor: machine.heaterOn
                              ? Colors.white
                              : null,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),

                    const SizedBox(width: 10),

                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: fanControlEnabled ? _toggleFan : null,
                        icon: const Icon(Icons.air),
                        label: Text(machine.fanOn ? 'Fan ON' : 'Fan OFF'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: machine.fanOn ? Colors.teal : null,
                          foregroundColor: machine.fanOn ? Colors.white : null,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isAutomatic
                        ? 'The Heater is automatically controlled. '
                              'The Fan activates during final cooling and '
                              'can be individually controlled after Drying.'
                        : 'Manual Mode allows independent Heater '
                              'and Fan control while the machine is running.',
                    style: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ESP32 RELAY CONTROLS
          _controlCard(
            context: context,
            title: 'ESP32 Relay Controls',
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.cloud),
                  title: const Text(
                    'Smoke (Humidifier)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    machine.humidifierRunning
                        ? 'ON'
                        : machine.humidifierManualStop
                        ? 'Manually stopped'
                        : 'OFF',
                  ),
                  value: machine.humidifierRunning,
                  onChanged: humidifierControlEnabled ? _setHumidifier : null,
                ),

                const Divider(),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.air),
                  title: const Text(
                    'Exhaust',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    !machine.exhaustRunning
                        ? 'OFF'
                        : machine.exhaustIN1Active
                        ? 'IN1 active'
                        : 'IN2 active',
                  ),
                  value: machine.exhaustRunning,
                  onChanged: exhaustControlEnabled ? _setExhaust : null,
                ),

                const SizedBox(height: 8),

                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    machine.machineRunning
                        ? 'Relay controls are available.'
                        : 'Turn ON the main machine to enable relay controls.',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // PROCESS STATUS
          if (machine.machineRunning ||
              machine.processStage == 'COMPLETED' ||
              machine.processStage == 'STOPPED' ||
              machine.processStage == 'FAULT')
            _buildProcessStatus(context),

          const SizedBox(height: 8),

          // START PROCESS
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: machine.machineRunning || !machine.esp32Connected
                  ? null
                  : _startProcess,
              icon: const Icon(Icons.play_arrow),
              label: const Text('START PROCESS'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // STOP PROCESS
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: machine.machineRunning ? _stopProcess : null,
              icon: const Icon(Icons.stop),
              label: Text(
                machine.processStage == 'COOLING'
                    ? 'MARK AS STOPPED'
                    : 'STOP PROCESS',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  //============================================================
  // CONNECTION STATUS
  //============================================================

  Widget _buildConnectionStatus(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.circle,
            size: 12,
            color: machine.esp32Connected ? Colors.green : Colors.red,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Text(
              machine.esp32Connected
                  ? 'ESP32 Connected'
                  : 'ESP32 Not Connected',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),

          Text(
            machine.esp32StartSource,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // MODE INFORMATION
  //============================================================

  Widget _buildModeInformation(BuildContext context) {
    final theme = Theme.of(context);

    final description = isAutomatic
        ? 'Automatic Processing Sequence:\n'
              '1. Drying: Heater ON until 90°C.\n'
              '2. Drying countdown: Starts when 90°C is reached.\n'
              '3. Intermediate Cooling: Heater OFF until 30°C.\n'
              '4. Reheating: Heater ON until 45°C.\n'
              '5. Smoking: Heater OFF, Humidifier ON.\n'
              '6. Final Cooling: Fan and Exhaust ON until 30°C.\n'
              '7. Machine automatically shuts down.'
        : 'Manual Operation:\n'
              '• Independently control the Heater and Fan.\n'
              '• Control the Humidifier and Exhaust.\n'
              '• Start and stop Manual Smoking.\n'
              '• Configure the Smoking Duration.\n'
              '• Heater safety protection remains active.\n'
              '• Final cooling is handled by the Master.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.45,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        description,
        style: TextStyle(
          fontSize: 12,
          height: 1.6,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  //============================================================
  // PROCESS STATUS
  //============================================================

  Widget _buildProcessStatus(BuildContext context) {
    Color statusColor;

    switch (machine.processStage) {
      case 'COMPLETED':
        statusColor = Colors.green;
        break;
      case 'FAULT':
        statusColor = Colors.red;
        break;
      case 'STOPPED':
        statusColor = Colors.orange;
        break;
      case 'FAULT_COOLING':
        statusColor = Colors.red;
        break;
      case 'COOLING':
      case 'COOLING_TO_REHEAT':
        statusColor = Colors.orange;
        break;
      case 'REHEATING':
        statusColor = Colors.deepOrange;
        break;
      case 'SMOKING':
        statusColor = Colors.teal;
        break;
      default:
        statusColor = Colors.teal;
    }

    return _controlCard(
      context: context,
      title: 'Process Status',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 12, color: statusColor),

              const SizedBox(width: 8),

              Expanded(
                child: Text(
                  machine.stageDescription,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          _statusRow('Elapsed Time', machine.formattedTime),

          _statusRow(
            'Temperature',
            machine.hasActualTemperature
                ? '${machine.currentTemperature!.toStringAsFixed(1)}°C'
                : 'No data',
          ),

          _statusRow(
            'Initial Weight',
            '${machine.initialWeight.toStringAsFixed(2)} kg',
          ),

          _statusRow(
            'Current Weight',
            machine.hasActualWeight && machine.currentWeight! > 0
                ? '${machine.currentWeight!.toStringAsFixed(2)} kg'
                : 'Waiting for sensor...',
          ),

          _statusRow(
            'Weight Loss',
            machine.hasWeightLossData
                ? '${machine.weightLoss.toStringAsFixed(2)} kg'
                : 'Waiting for sensor...',
          ),

          _statusRow(
            'Weight Loss Percentage',
            machine.hasWeightLossData
                ? '${machine.weightLossPercent.toStringAsFixed(2)}%'
                : 'Waiting for sensor...',
          ),

          if (machine.isAutomaticMode) ...[
            if (machine.processStage == 'DRYING' ||
                machine.processStage == 'COOLING_TO_REHEAT')
              _statusRow('Drying Timer', machine.formattedHeaterInterval),
          ],

          if (machine.processStage == 'SMOKING')
            _statusRow('Smoking Timer', machine.formattedSmokingTime),

          if (machine.processStage == 'COOLING_TO_REHEAT')
            _statusRow('Cooling Target', '30°C'),

          if (machine.processStage == 'REHEATING')
            _statusRow('Reheating Target', '45°C'),

          if (machine.processStage == 'COOLING')
            _statusRow('Final Cooling Target', '30°C'),

          if (machine.processStage == 'FAULT_COOLING')
            _statusRow('Safety Cooling Target', '33°C'),

          if (machine.heaterFault)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'WARNING: Heater fault detected. '
                'Safety cooling is active.',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

          if (machine.processStage == 'COOLING')
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'Final cooling is in progress. '
                'Fan and Exhaust must remain active until the chamber '
                'reaches 30°C and the Master confirms shutdown.',
                style: TextStyle(
                  color: Colors.orange,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label)),

          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  //============================================================
  // CONTROL CARD
  //============================================================

  Widget _controlCard({
    required BuildContext context,
    required String title,
    required Widget child,
  }) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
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
          Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),

          const SizedBox(height: 12),

          child,
        ],
      ),
    );
  }

  //============================================================
  // SMOKING INTERVAL
  //============================================================

  String _formatDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${remainingSeconds.toString().padLeft(2, '0')}';
  }

  Future<int?> _readSmokingDuration() async {
    final minutes = int.tryParse(smokingMinutesController.text.trim());

    final seconds = int.tryParse(smokingSecondsController.text.trim());

    if (minutes == null || minutes < 0 || minutes > 60) {
      _showMessage('Smoking duration minutes must be between 0 and 60.');
      return null;
    }

    if (seconds == null || seconds < 0 || seconds > 59) {
      _showMessage('Smoking duration seconds must be between 0 and 59.');
      return null;
    }

    final totalSeconds = minutes * 60 + seconds;

    if (totalSeconds < MachineState.minimumSmokingDuration ||
        totalSeconds > MachineState.maximumSmokingDuration) {
      _showMessage('Smoking duration must be between 1 and 60 minutes.');
      return null;
    }

    return totalSeconds;
  }

  Future<void> _saveSmokingInterval() async {
    if (isSmoking) {
      _showMessage(
        'Smoking interval cannot be changed while Smoking is active.',
      );
      return;
    }

    final totalSeconds = await _readSmokingDuration();

    if (totalSeconds == null) return;

    try {
      machine.setSmokingInterval(totalSeconds);

      if (!mounted) return;

      setState(() {
        smokingMinutesController.text = (totalSeconds ~/ 60).toString();

        smokingSecondsController.text = (totalSeconds % 60).toString();
      });

      _showMessage('Smoking interval saved: ${_formatDuration(totalSeconds)}');
    } catch (e) {
      if (!mounted) return;
      _showMessage('Failed to save smoking interval: $e');
    }
  }

  //============================================================
  // HEATER COMMAND
  //============================================================

  Future<void> _toggleHeater() async {
    try {
      await machine.toggleHeater();
    } catch (e) {
      if (!mounted) return;
      _showMessage('Heater command failed: $e');
    }
  }

  //============================================================
  // FAN COMMAND
  //============================================================

  Future<void> _toggleFan() async {
    try {
      await machine.toggleFan();
    } catch (e) {
      if (!mounted) return;
      _showMessage('Fan command failed: $e');
    }
  }

  //============================================================
  // HUMIDIFIER COMMAND
  //============================================================

  Future<void> _setHumidifier(bool value) async {
    try {
      await machine.setHumidifier(value);
    } catch (e) {
      if (!mounted) return;
      _showMessage('Humidifier command failed: $e');
    }
  }

  //============================================================
  // EXHAUST COMMAND
  //============================================================

  Future<void> _setExhaust(bool value) async {
    try {
      await machine.setExhaust(value);
    } catch (e) {
      if (!mounted) return;
      _showMessage('Exhaust command failed: $e');
    }
  }

  //============================================================
  // START PROCESS
  //============================================================

  Future<void> _startProcess() async {
    if (!machine.esp32Connected) {
      _showMessage('ESP32 is not connected.');
      return;
    }

    final target = double.tryParse(targetController.text.trim());

    if (target == null || !target.isFinite || target < 30 || target > 120) {
      _showMessage('Temperature must be between 30°C and 120°C.');
      return;
    }

    final heaterMinutes = int.tryParse(heaterMinutesController.text.trim());

    final heaterSeconds = int.tryParse(heaterSecondsController.text.trim());

    if (heaterMinutes == null || heaterMinutes < 0 || heaterMinutes > 300) {
      _showMessage('Drying duration minutes must be between 0 and 300.');
      return;
    }

    if (heaterSeconds == null || heaterSeconds < 0 || heaterSeconds > 59) {
      _showMessage('Drying duration seconds must be between 0 and 59.');
      return;
    }

    final totalHeaterSeconds = heaterMinutes * 60 + heaterSeconds;

    if (isAutomatic && totalHeaterSeconds < 1) {
      _showMessage('Drying Duration must be at least 1 second.');
      return;
    }

    // VALIDATE AND SAVE SMOKING DURATION

    final totalSmokingSeconds = await _readSmokingDuration();

    if (totalSmokingSeconds == null) return;

    try {
      machine.setSmokingInterval(totalSmokingSeconds);

      final startingWeight = double.tryParse(weightController.text.trim());

      if (startingWeight == null ||
          !startingWeight.isFinite ||
          startingWeight <= 0 ||
          startingWeight > 100) {
        _showMessage('Enter a valid initial fish weight between 0 and 100 kg.');
        return;
      }

      final processTarget = isAutomatic ? 90.0 : target;

      await machine.startProcess(
        target: processTarget,
        duration: 0,
        heaterInterval: isAutomatic
            ? totalHeaterSeconds
            : machine.heaterIntervalDuration,
        mode: selectedMode,
        startingWeight: startingWeight,
        smokingInterval: totalSmokingSeconds,
      );

      if (!mounted) return;

      _showMessage(
        'Process started successfully!\n'
        'Mode: $selectedMode\n'
        'Target Temperature: ${processTarget.toStringAsFixed(0)}°C\n'
        'Initial Weight: ${machine.initialWeight.toStringAsFixed(2)} kg\n'
        'Current Weight: '
        '${machine.currentWeight != null && machine.currentWeight! > 0 ? '${machine.currentWeight!.toStringAsFixed(2)} kg' : 'Waiting for HX711'}\n'
        '${isAutomatic ? 'Drying Duration: ${heaterMinutes}m ${heaterSeconds.toString().padLeft(2, '0')}s\n' : ''}'
        'Smoking Duration: ${_formatDuration(totalSmokingSeconds)}',
      );

      widget.onProcessStarted?.call();
    } catch (e) {
      if (!mounted) return;
      _showMessage('Failed to start process: $e');
    }
  }

  //============================================================
  // STOP PROCESS
  //============================================================

  Future<void> _stopProcess() async {
    if (!machine.machineRunning) return;

    final bool alreadyCooling = machine.processStage == 'COOLING';

    final shouldStop = await showDialog<bool>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);

        return AlertDialog(
          backgroundColor:
              theme.dialogTheme.backgroundColor ?? theme.colorScheme.surface,
          title: Text(
            alreadyCooling ? 'Mark Process as Stopped?' : 'Stop Process?',
            style: TextStyle(color: theme.colorScheme.onSurface),
          ),
          content: Text(
            alreadyCooling
                ? 'The machine is already cooling. '
                      'The process will be recorded as STOPPED after '
                      'the chamber reaches 30°C and the Master confirms shutdown.'
                : 'The machine will begin its final cooling sequence. '
                      'The Fan and Exhaust will remain active until the '
                      'chamber reaches 30°C. The process will then be '
                      'recorded as STOPPED.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),

            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('Confirm'),
            ),
          ],
        );
      },
    );

    if (shouldStop != true || !mounted) return;

    try {
      await machine.stopProcess();

      if (!mounted) return;

      _showMessage(
        'Final cooling initiated or updated. '
        'The process will be saved as STOPPED after cooling is complete.',
      );
    } catch (e) {
      if (!mounted) return;
      _showMessage('Failed to stop machine: $e');
    }
  }

  //============================================================
  // MESSAGE
  //============================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }
}
