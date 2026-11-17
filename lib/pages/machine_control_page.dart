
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
  late final TextEditingController durationController;
  late final TextEditingController secondsController;
  late final TextEditingController heaterMinutesController;
  late final TextEditingController heaterSecondsController;
  late final TextEditingController weightController;

  String selectedMode = 'Automatic';

  MachineState get machine => widget.machine;

  @override
  void initState() {
    super.initState();

    targetController = TextEditingController(
      text: machine.targetTemperature.toStringAsFixed(0),
    );

    durationController = TextEditingController(
      text: (machine.processDuration ~/ 60).toString(),
    );

    secondsController = TextEditingController(
      text: (machine.processDuration % 60).toString(),
    );

    heaterMinutesController = TextEditingController(
      text: (machine.heaterIntervalDuration ~/ 60).toString(),
    );

    heaterSecondsController = TextEditingController(
      text: (machine.heaterIntervalDuration % 60).toString(),
    );

    weightController = TextEditingController(
      text: machine.initialWeight.toStringAsFixed(2),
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
    durationController.dispose();
    secondsController.dispose();
    heaterMinutesController.dispose();
    heaterSecondsController.dispose();
    weightController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
            'Configure the tinapa processing machine.',
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 12),

          // ESP32 CONNECTION STATUS
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: theme.dividerColor.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 12,
                  color: machine.esp32Connected
                      ? Colors.green
                      : Colors.red,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    machine.esp32Connected
                        ? 'ESP32 Connected'
                        : 'ESP32 Not Connected',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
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
          ),

          const SizedBox(height: 20),

          // TARGET TEMPERATURE
          _controlCard(
            context: context,
            title: 'Target Temperature',
            child: TextField(
              controller: targetController,
              enabled: !machine.machineRunning,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                suffixText: '°C',
                border: OutlineInputBorder(),
                labelText: 'Temperature',
              ),
            ),
          ),

          // PROCESSING TIME
          _controlCard(
            context: context,
            title: 'Processing Time',
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: durationController,
                    enabled: !machine.machineRunning,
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
                    controller: secondsController,
                    enabled: !machine.machineRunning,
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
          ),

          // HEATER INTERVAL
          _controlCard(
            context: context,
            title: 'Heater Interval',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: heaterMinutesController,
                        enabled: !machine.machineRunning,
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
                        enabled: !machine.machineRunning,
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.timer_outlined,
                      color: Color(0xFF0F766E),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        machine.machineRunning
                            ? 'Remaining: ${machine.formattedHeaterInterval}'
                            : 'Set the duration of heater operation.',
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
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Heater interval finished. Cooling phase activated.',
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
            child: TextField(
              controller: weightController,
              enabled: !machine.machineRunning,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                suffixText: 'kg',
                border: OutlineInputBorder(),
                labelText: 'Initial Weight',
              ),
            ),
          ),

          // MACHINE MODE
          _controlCard(
            context: context,
            title: 'Machine Mode',
            child: DropdownButtonFormField<String>(
              initialValue: selectedMode,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'Automatic',
                  child: Text('Automatic'),
                ),
                DropdownMenuItem(
                  value: 'Manual',
                  child: Text('Manual'),
                ),
              ],
              onChanged: machine.machineRunning
                  ? null
                  : (value) {
                      if (value == null) return;

                      setState(() {
                        selectedMode = value;
                      });
                    },
            ),
          ),

          // HEATER AND FAN
          _controlCard(
            context: context,
            title: 'Manual Controls',
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed:
                            machine.machineMode == 'Automatic' &&
                                    machine.machineRunning
                                ? null
                                : machine.toggleHeater,
                        icon: const Icon(
                          Icons.local_fire_department,
                        ),
                        label: Text(
                          machine.heaterOn
                              ? 'Heater ON'
                              : 'Heater OFF',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed:
                            machine.machineMode == 'Automatic' &&
                                    machine.machineRunning &&
                                    !machine.heaterIntervalFinished
                                ? null
                                : machine.toggleFan,
                        icon: const Icon(Icons.air),
                        label: Text(
                          machine.fanOn ? 'Fan ON' : 'Fan OFF',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'In Automatic Mode, the Fan activates automatically '
                  'after the Heater Interval. You can manually control '
                  'the Fan during the cooling phase.',
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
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
                  onChanged: machine.relayControlsEnabled
                      ? (value) => _setHumidifier(value)
                      : null,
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
                  onChanged: machine.relayControlsEnabled
                      ? (value) => _setExhaust(value)
                      : null,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    machine.machineRunning
                        ? 'Relay controls available.'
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

          const SizedBox(height: 8),

          // START PROCESS
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed:
                  machine.machineRunning || !machine.esp32Connected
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
        ],
      ),
    );
  }

  // ==========================================================
  // HUMIDIFIER COMMAND
  // ==========================================================

  Future<void> _setHumidifier(bool value) async {
    try {
      await machine.setHumidifier(value);
    } catch (e) {
      if (!mounted) return;
      _showMessage('Humidifier command failed: $e');
    }
  }

  // ==========================================================
  // EXHAUST COMMAND
  // ==========================================================

  Future<void> _setExhaust(bool value) async {
    try {
      await machine.setExhaust(value);
    } catch (e) {
      if (!mounted) return;
      _showMessage('Exhaust command failed: $e');
    }
  }

  // ==========================================================
  // START PROCESS
  // ==========================================================

  Future<void> _startProcess() async {
    final target = double.tryParse(targetController.text.trim());

    final minutes =
        int.tryParse(durationController.text.trim()) ?? 0;

    final seconds =
        int.tryParse(secondsController.text.trim());

    final heaterMinutes =
        int.tryParse(heaterMinutesController.text.trim()) ?? 0;

    final heaterSeconds =
        int.tryParse(heaterSecondsController.text.trim());

    final weight =
        double.tryParse(weightController.text.trim());

    if (target == null || target < 30 || target > 120) {
      _showMessage(
        'Temperature must be between 30°C and 120°C.',
      );
      return;
    }

    if (minutes < 0 || minutes > 300) {
      _showMessage('Minutes must be between 0 and 300.');
      return;
    }

    if (seconds == null || seconds < 0 || seconds > 59) {
      _showMessage(
        'Seconds must be between 0 and 59.',
      );
      return;
    }

    final totalSeconds = minutes * 60 + seconds;

    if (totalSeconds < 1) {
      _showMessage(
        'Processing Time must be at least 1 second.',
      );
      return;
    }

    if (heaterMinutes < 0 || heaterMinutes > 300) {
      _showMessage(
        'Heater Interval minutes must be between 0 and 300.',
      );
      return;
    }

    if (heaterSeconds == null ||
        heaterSeconds < 0 ||
        heaterSeconds > 59) {
      _showMessage(
        'Heater Interval seconds must be between 0 and 59.',
      );
      return;
    }

    final totalHeaterSeconds =
        heaterMinutes * 60 + heaterSeconds;

    if (totalHeaterSeconds < 1) {
      _showMessage(
        'Heater Interval must be at least 1 second.',
      );
      return;
    }

    if (weight == null || weight <= 0 || weight > 100) {
      _showMessage(
        'Please enter a valid fish weight.',
      );
      return;
    }

    try {
      await machine.startProcess(
        target: target,
        duration: totalSeconds,
        heaterInterval: totalHeaterSeconds,
        mode: selectedMode,
        startingWeight: weight,
      );

      if (!mounted) return;

      _showMessage(
        'Process started!\n'
        'Target: ${target.toStringAsFixed(0)}°C\n'
        'Processing Time: ${minutes}m '
        '${seconds.toString().padLeft(2, '0')}s\n'
        'Heater Interval: ${heaterMinutes}m '
        '${heaterSeconds.toString().padLeft(2, '0')}s\n'
        'Initial Weight: ${weight.toStringAsFixed(2)} kg\n'
        'Mode: $selectedMode',
      );

      widget.onProcessStarted?.call();
    } catch (e) {
      if (!mounted) return;
      _showMessage('Failed to start process: $e');
    }
  }

  // ==========================================================
  // STOP PROCESS
  // ==========================================================

  Future<void> _stopProcess() async {
    if (!machine.machineRunning) return;

    final shouldStop = await showDialog<bool>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);

        return AlertDialog(
          backgroundColor:
              theme.dialogTheme.backgroundColor ??
                  theme.colorScheme.surface,
          title: Text(
            'Stop Process?',
            style: TextStyle(
              color: theme.colorScheme.onSurface,
            ),
          ),
          content: Text(
            'Cancel/Stop the Process Tinapa?',
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context, false);
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context, true);
              },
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
        _showMessage(
          'Process stopped and saved to history.',
        );
      } else {
        _showMessage('Process stopped.');
      }
    } catch (e) {
      if (!mounted) return;
      _showMessage('Failed to stop machine: $e');
    }
  }

  // ==========================================================
  // CONTROL CARD
  // ==========================================================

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
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.15),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark
                  ? 0.20
                  : 0.05,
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

  // ==========================================================
  // MESSAGE
  // ==========================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
      ),
    );
  }
}
