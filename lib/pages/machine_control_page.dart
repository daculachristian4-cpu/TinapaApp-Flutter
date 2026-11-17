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
  late final TextEditingController weightController;

  String selectedMode = 'Automatic';

  MachineState get machine => widget.machine;

  bool get isAutomatic => selectedMode == 'Automatic';
  bool get isManual => selectedMode == 'Manual';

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
    setState(() {});
  }

  @override
  void dispose() {
    machine.removeListener(_refresh);

    targetController.dispose();
    heaterMinutesController.dispose();
    heaterSecondsController.dispose();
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
                    ? 'Automatic Mode uses a fixed target of 90°C.'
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
                      'Drying conditions satisfied. '
                      'Waiting for temperature to reach 45°C.',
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
                            'The HX711 will monitor the actual weight after the machine turns ON.',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  machine.hasActualWeight && machine.currentWeight! > 0
                      ? 'Weight sensor is receiving live data.'
                      : 'Weight monitoring will start automatically when the machine is ON and HX711 sends a valid reading.',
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
                              'The Fan activates during Cooling and '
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
              label: const Text('STOP PROCESS'),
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
        ? 'Automatic sequence:\n'
              '1. Drying at 90°C\n'
              '2. Wait until temperature reaches 45°C or below\n'
              '3. Smoking for 8 minutes\n'
              '4. Cooling until temperature reaches 25°C or below\n'
              '5. Automatically stop the machine'
        : 'Manual operation:\n'
              '• Independently control the Heater and Fan\n'
              '• Control the Humidifier and Exhaust\n'
              '• Heater safety protection remains active';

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
            machine.currentTemperature != null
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
            _statusRow('Drying Timer', machine.formattedHeaterInterval),

            if (machine.processStage == 'SMOKING')
              _statusRow('Smoking Timer', machine.formattedSmokingTime),
          ],

          if (machine.heaterFault)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'WARNING: Heater fault detected.',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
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

    // Operator-entered initial fish weight.
    // HX711 reading is NOT required to start.
    final startingWeight = double.tryParse(weightController.text.trim());

    if (startingWeight == null ||
        !startingWeight.isFinite ||
        startingWeight <= 0 ||
        startingWeight > 100) {
      _showMessage('Enter a valid initial fish weight between 0 and 100 kg.');
      return;
    }

    final processTarget = isAutomatic ? 90.0 : target;

    try {
      await machine.startProcess(
        target: processTarget,
        duration: 0,
        heaterInterval: isAutomatic
            ? totalHeaterSeconds
            : machine.heaterIntervalDuration,
        mode: selectedMode,
        startingWeight: startingWeight,
      );

      if (!mounted) return;

      _showMessage(
        'Process started successfully!\n'
        'Mode: $selectedMode\n'
        'Target Temperature: ${processTarget.toStringAsFixed(0)}°C\n'
        'Initial Weight: ${machine.initialWeight.toStringAsFixed(2)} kg\n'
        'Current Weight: ${machine.currentWeight != null && machine.currentWeight! > 0 ? '${machine.currentWeight!.toStringAsFixed(2)} kg' : 'Waiting for HX711'}\n'
        '${isAutomatic ? 'Drying Duration: ${heaterMinutes}m ${heaterSeconds.toString().padLeft(2, '0')}s' : 'Manual Operation Enabled'}',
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

    final shouldStop = await showDialog<bool>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);

        return AlertDialog(
          backgroundColor:
              theme.dialogTheme.backgroundColor ?? theme.colorScheme.surface,
          title: Text(
            'Stop Process?',
            style: TextStyle(color: theme.colorScheme.onSurface),
          ),
          content: Text(
            'Are you sure you want to stop the tinapa processing machine?',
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
              child: const Text('Stop Process'),
            ),
          ],
        );
      },
    );

    if (shouldStop != true || !mounted) return;

    try {
      final record = await machine.stopProcess();

      if (!mounted) return;

      if (record != null) {
        _showMessage('Process stopped and saved to history.');
      } else {
        _showMessage('Process stopped.');
      }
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
