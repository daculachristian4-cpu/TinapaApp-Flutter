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
  //============================================================
  // CONTROLLERS
  //============================================================

  late final TextEditingController targetController;

  late final TextEditingController heaterMinutesController;

  late final TextEditingController heaterSecondsController;

  late final TextEditingController weightController;

  String selectedMode = 'Automatic';

  bool _startingProcess = false;

  bool _stoppingProcess = false;

  bool _relayCommandInProgress = false;

  MachineState get machine => widget.machine;

  bool get isAutomatic => selectedMode == 'Automatic';

  bool get isManual => selectedMode == 'Manual';

  bool get isBusy =>
      _startingProcess || _stoppingProcess || _relayCommandInProgress;

  //============================================================
  // INITIALIZATION
  //============================================================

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
          ? machine.initialWeight.toStringAsFixed(4)
          : '',
    );

    selectedMode = machine.machineMode;

    machine.addListener(_refresh);
  }

  //============================================================
  // REFRESH PAGE
  //============================================================

  void _refresh() {
    if (!mounted) return;

    setState(() {
      if (machine.machineRunning || machine.preparing) {
        selectedMode = machine.machineMode;
      }
    });
  }

  //============================================================
  // DISPOSE
  //============================================================

  @override
  void dispose() {
    machine.removeListener(_refresh);

    targetController.dispose();

    heaterMinutesController.dispose();

    heaterSecondsController.dispose();

    weightController.dispose();

    super.dispose();
  }

  //============================================================
  // TEMPERATURE DISPLAY
  //============================================================

  bool get _validStartInputs {
    final target = double.tryParse(targetController.text.trim());
    if (target == null || !target.isFinite || target < 30 ||
        target >= MachineState.heaterFaultTemperature) return false;
    if (isAutomatic) {
      final minutes = int.tryParse(heaterMinutesController.text.trim());
      final seconds = int.tryParse(heaterSecondsController.text.trim());
      if (minutes == null || seconds == null || minutes < 0 ||
          minutes > 300 || seconds < 0 || seconds > 59) return false;
      final total = minutes * 60 + seconds;
      return total >= MachineState.minimumDryingDuration &&
          total <= MachineState.maximumDryingDuration;
    }
    final weight = double.tryParse(weightController.text.trim());
    return weight != null && weight.isFinite && weight > 0 && weight <= 100;
  }

  Future<void> _changeMachinePower(bool on) async {
    if (isBusy) return;
    setState(() => _relayCommandInProgress = true);
    try {
      await machine.setMachinePower(on);
      if (mounted) _showMessage(on ? 'Machine ON confirmed.' :
          'OFF requested. Cooling may continue until safe shutdown.');
    } catch (e) {
      if (mounted) _showMessage('Power command unconfirmed: $e');
    } finally {
      if (mounted) setState(() => _relayCommandInProgress = false);
    }
  }

  String get temperatureDisplay {
    if (!machine.esp32Connected) {
      return 'Disconnected';
    }

    if (!machine.hasActualTemperature || machine.currentTemperature == null) {
      return 'No data';
    }

    return '${machine.currentTemperature!.toStringAsFixed(2)}°C';
  }

  //============================================================
  // WEIGHT DISPLAY
  //============================================================

  String get weightDisplay {
    if (!machine.esp32Connected) {
      return 'Disconnected';
    }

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
      return 'Waiting for sensor...';
    }

    // MachineState stores kilograms.
    // Display live fish weight in grams.

    final grams = machine.currentWeight! * 1000.0;

    return '${grams.toStringAsFixed(2)} g';
  }

  //============================================================
  // RELAY STATUS
  //============================================================

  String _relayStatus(bool running) {
    if (!machine.esp32Connected) {
      return 'Unknown';
    }

    return running ? 'ON' : 'OFF';
  }

  //============================================================
  // BUILD PAGE
  //============================================================

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final bool controlsEnabled = machine.relayControlsEnabled && !isBusy;

    final bool manualModeActive =
        machine.isManualMode && machine.machineRunning;

    final bool normalManualOperation =
        ((manualModeActive && machine.processStage == 'MANUAL') ||
          (machine.physicalSystemOn && !machine.machineRunning && !machine.preparing)) &&
        !machine.normalCoolingActive &&
        !machine.heaterFault &&
        !machine.faultCoolingMode &&
        !machine.safetyCoolingActive;

    final bool heaterControlEnabled =
        controlsEnabled &&
        (machine.heaterOn ||
            (normalManualOperation &&
                machine.hasActualTemperature &&
                machine.currentTemperature! <
                    MachineState.heaterFaultTemperature));

    final bool fanControlEnabled = controlsEnabled && normalManualOperation;

    final bool exhaustControlEnabled = controlsEnabled && normalManualOperation;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          //====================================================
          // PAGE TITLE
          //====================================================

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

          //====================================================
          // MACHINE POWER
          //====================================================
          _controlCard(
            context: context,
            title: 'Machine Power',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(!machine.esp32Connected ? 'Unknown - disconnected' :
                    machine.safetyCoolingActive || machine.normalCoolingActive ? 'Cooling' :
                    machine.physicalSystemOn ? 'SYSTEM ON' : 'SYSTEM OFF'),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: ElevatedButton(
                    onPressed: !machine.esp32Connected || isBusy ||
                        machine.physicalSystemOn || machine.heaterFault ||
                        machine.normalCoolingActive || machine.safetyCoolingActive
                        ? null : () => _changeMachinePower(true),
                    child: const Text('MACHINE ON'),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(
                    onPressed: !machine.esp32Connected || isBusy ||
                        !machine.physicalSystemOn || machine.heaterFault ||
                        machine.normalCoolingActive || machine.safetyCoolingActive
                        ? null : () => _changeMachinePower(false),
                    child: const Text('MACHINE OFF'),
                  )),
                ]),
                if (!machine.physicalSystemOn)
                  const Text('Turn ON the machine to configure processing.'),
              ],
            ),
          ),
          if (machine.physicalSystemOn && machine.esp32Connected) ...[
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

                  onChanged: machine.machineRunning || machine.preparing || isBusy
                      ? null
                      : (value) {
                          if (value == null) return;

                          setState(() {
                            selectedMode = value;


                          });
                        },
                ),

                const SizedBox(height: 12),

                _buildModeInformation(context),
              ],
            ),
          ),

          //====================================================
          // TARGET TEMPERATURE
          //====================================================
          _controlCard(
            context: context,

            title: 'Operating / Monitoring Target',

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                TextField(
                  controller: targetController,
                  readOnly: isAutomatic,
                  onChanged: (_) => setState(() {}),

                  enabled: !machine.machineRunning && !machine.preparing && !isBusy,

                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),

                  decoration: InputDecoration(
                    suffixText: '°C',

                    border: const OutlineInputBorder(),

                    labelText: 'Temperature',

                    helperText: isAutomatic
                        ? 'Operating reference: 65 C. Minimum start: 55 C.'
                        : 'Manual monitoring target.',

                    helperMaxLines: 2,
                  ),
                ),

                const SizedBox(height: 10),

                Text(
                  'Start requires actual chamber temperature of at least 55 C. '
                  'The actual heater temperature is regulated '
                  'by the external C100FK02 controller.',

                  style: TextStyle(
                    fontSize: 12,

                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          //====================================================
          // DRYING DURATION
          //====================================================
          if (isAutomatic)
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
                  onChanged: (_) => setState(() {}),

                          enabled: !machine.machineRunning && !machine.preparing && !isBusy,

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
                  onChanged: (_) => setState(() {}),

                          enabled: !machine.machineRunning && !machine.preparing && !isBusy,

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
                      const Icon(
                        Icons.timer_outlined,

                        color: Color(0xFF0F766E),
                      ),

                      const SizedBox(width: 8),

                      Expanded(
                        child: Text(
                          machine.machineRunning
                              ? 'Remaining: '
                                    '${machine.formattedHeaterInterval}'
                              : 'Default drying duration: 05:00',

                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,

                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  Text(
                    'Confirm tare and stable fish weight. Start is available at 55 C. '
                    'The Master controls the actual countdown.',

                    style: TextStyle(
                      fontSize: 12,

                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),

                  if (machine.heaterIntervalFinished)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),

                      child: Text(
                        'Drying timer finished. '
                        'Final cooling is required until '
                        'the chamber reaches 35°C.',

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

          //====================================================
          ],
          // LIVE SENSOR MONITORING
          //====================================================
          _controlCard(
            context: context,

            title: 'Live Sensor Monitoring',

            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _sensorCard(
                        context: context,

                        icon: Icons.thermostat,

                        title: 'Chamber Temperature',

                        sensor: 'MAX6675',

                        value: temperatureDisplay,

                        available:
                            machine.esp32Connected &&
                            machine.hasActualTemperature,
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: _sensorCard(
                        context: context,

                        icon: Icons.scale,

                        title: 'Fish Weight',

                        sensor: 'HX711 Load Cell',

                        value: weightDisplay,

                        available:
                            machine.esp32Connected && machine.hasActualWeight,
                      ),
                    ),
                  ],
                ),

                if (machine.weightUnstable) ...[
                  const SizedBox(height: 12),

                  const Text(
                    'The weighing platform is unstable. '
                    'Wait for the load cell reading to stabilize.',

                    style: TextStyle(
                      color: Colors.orange,

                      fontSize: 12,

                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],

                if (machine.weightTaring) ...[
                  const SizedBox(height: 12),

                  const Text(
                    'Tare operation in progress. '
                    'Keep the weighing platform empty and still.',

                    style: TextStyle(color: Colors.orange, fontSize: 12),
                  ),
                ],

                if (machine.weightSensorError) ...[
                  const SizedBox(height: 12),

                  const Text(
                    'Load cell data is unavailable. '
                    'Check the HX711 connection.',

                    style: TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),

          //====================================================
          // INITIAL FISH WEIGHT
          //====================================================
          if (machine.physicalSystemOn && machine.esp32Connected)
          _controlCard(
            context: context,

            title: 'Initial Fish Weight',

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                if (isManual) TextField(
                  controller: weightController,
                  onChanged: (_) => setState(() {}),

                  enabled: !machine.machineRunning && !machine.preparing && !isBusy,

                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),

                  decoration: const InputDecoration(
                    suffixText: 'kg',

                    border: OutlineInputBorder(),

                    labelText: 'Initial Fish Weight',

                    helperText: 'Enter starting fish weight in kilograms.',

                    helperMaxLines: 2,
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
                              weightDisplay,

                              style: const TextStyle(
                                fontSize: 20,

                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),

                          Icon(
                            machine.esp32Connected && machine.hasActualWeight
                                ? Icons.check_circle
                                : Icons.warning_amber_rounded,

                            color:
                                machine.esp32Connected &&
                                    machine.hasActualWeight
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
                      : isAutomatic ? 'The Master captures the measured initial fish weight after tare and stable loading.'
                          : 'Enter starting weight for manual operation.',

                  style: TextStyle(
                    fontSize: 12,

                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  machine.esp32Connected && machine.hasActualWeight
                      ? 'Valid weight reading available.'
                      : 'Waiting for a valid stable weight.',

                  style: TextStyle(
                    fontSize: 12,

                    fontWeight: FontWeight.w600,

                    color: machine.esp32Connected && machine.hasActualWeight
                        ? Colors.green
                        : Colors.orange,
                  ),
                ),

                const SizedBox(height: 8),

                // Example: 227.60 g = 0.22760 kg.
                Text(
                  'Example: 227.60 grams = 0.22760 kg.',

                  style: TextStyle(
                    fontSize: 12,

                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          //====================================================
          // MANUAL CONTROLS
          //====================================================
          _controlCard(
            context: context,

            title: 'Manual Controls',

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                //================================================
                // FAN CONTROL
                //================================================

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,

                  secondary: Icon(
                    Icons.air,

                    color: machine.fanOn
                        ? Colors.teal
                        : theme.colorScheme.onSurfaceVariant,
                  ),

                  title: const Text(
                    'Fan',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  subtitle: Text(_relayStatus(machine.fanOn)),

                  value: machine.fanOn,

                  onChanged: fanControlEnabled ? _setFan : null,
                ),

                const Divider(),

                //================================================
                // EXHAUST CONTROL
                //================================================
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,

                  secondary: Icon(
                    Icons.wind_power,

                    color: machine.exhaustRunning
                        ? Colors.teal
                        : theme.colorScheme.onSurfaceVariant,
                  ),

                  title: const Text(
                    'Exhaust',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  subtitle: Text(_relayStatus(machine.exhaustRunning)),

                  value: machine.exhaustRunning,

                  onChanged: exhaustControlEnabled ? _setExhaust : null,
                ),

                const SizedBox(height: 12),

                Text(
                  !machine.esp32Connected
                      ? 'Connect to the ESP32 to enable controls.'
                      : !machine.machineRunning
                      ? 'Turn ON the machine to enable controls.'
                      : machine.faultCoolingMode || machine.safetyCoolingActive
                      ? 'Fan and Exhaust controls are locked '
                            'during safety cooling.'
                      : machine.coolingMode
                      ? 'Fan and Exhaust must remain ON '
                            'during final cooling.'
                      : machine.isAutomaticMode
                      ? 'Fan and Exhaust are controlled '
                            'by the automatic process.'
                      : 'Manual Mode allows independent '
                            'Fan and Exhaust control.',

                  style: TextStyle(
                    fontSize: 12,

                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          //====================================================
          // HEATER CONTROL
          //====================================================
          _controlCard(
            context: context,

            title: 'Heater Control',

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,

                  secondary: Icon(
                    Icons.local_fire_department,

                    color: machine.heaterFault
                        ? Colors.red
                        : machine.heaterOn
                        ? Colors.orange
                        : theme.colorScheme.onSurfaceVariant,
                  ),

                  title: const Text(
                    'Heater',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  subtitle: Text(
                    machine.heaterFault
                        ? 'FAULT'
                        : _relayStatus(machine.heaterOn),
                  ),

                  value: machine.heaterOn,

                  onChanged: heaterControlEnabled ? _setHeater : null,
                ),

                const SizedBox(height: 8),

                Text(
                  machine.heaterFault
                      ? 'Heater safety fault detected. '
                            'Do not restart the heater.'
                      : machine.coolingMode || machine.faultCoolingMode
                      ? 'The heater must remain OFF during cooling.'
                      : machine.isAutomaticMode && machine.machineRunning
                      ? 'The heater is controlled by '
                            'the automatic drying process.'
                      : 'Manual heater activation uses the '
                            'five-minute ESP32 timer.',

                  style: TextStyle(
                    fontSize: 12,

                    color: machine.heaterFault
                        ? Colors.red
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),

                const SizedBox(height: 10),

                const Text(
                  'Heater status represents the C100FK02 power relay. '
                  'It does not confirm the actual heating-element output.',

                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),

          //====================================================
          // PROCESS STATUS
          //====================================================
          if (machine.machineRunning ||
              machine.processStage == 'COMPLETED' ||
              machine.processStage == 'STOPPED' ||
              machine.processStage == 'FAULT')
            _buildProcessStatus(context),

          const SizedBox(height: 8),

          //====================================================
          // START PROCESS
          //====================================================
          if (machine.physicalSystemOn && machine.esp32Connected && !machine.machineRunning)
            _controlCard(context: context, title: 'Start Readiness', child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Chamber: $temperatureDisplay / minimum 55 C'),
                Text(machine.chamberReady ? 'Temperature ready' : 'Waiting for valid temperature and safe status'),
                Text(machine.hasActualWeight && machine.currentWeight! >= 0.005
                    ? 'Fish weight stable' : 'Waiting for stable fish weight'),
                Text(_validStartInputs ? 'Inputs complete' : 'Complete required inputs'),
                if (isAutomatic && !machine.chamberStartFirmwareSupported)
                  const Text('Upload the revised 55 C Master firmware to enable automatic start.'),
                if (machine.preparing) Text(machine.preparationMessage),
              ],
            )),
          if (machine.physicalSystemOn && machine.esp32Connected)
          SizedBox(
            width: double.infinity,

            child: ElevatedButton.icon(
              onPressed:
                  isBusy || !machine.canStartFromChamber || !_validStartInputs ||
                      (isAutomatic && !machine.chamberStartFirmwareSupported)
                  ? null : _startProcess,

              icon: _startingProcess
                  ? const SizedBox(
                      width: 20,
                      height: 20,

                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.play_arrow),

              label: Text(
                _startingProcess ? 'PLEASE WAIT...' : 'START PROCESS',
              ),

              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,

                foregroundColor: Colors.white,

                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),

          if (machine.preparing)
            OutlinedButton.icon(
              onPressed: isBusy || !machine.esp32Connected ? null : () async {
                try { await machine.cancelPreparation(); }
                catch (e) { if (mounted) _showMessage('Cancellation unconfirmed: $e'); }
              },
              icon: const Icon(Icons.stop),
              label: const Text('CANCEL PREPARATION / COOL DOWN'),
            ),
          const SizedBox(height: 12),

          //====================================================
          // STOP PROCESS
          //====================================================
          SizedBox(
            width: double.infinity,

            child: ElevatedButton.icon(
              onPressed:
                  machine.machineRunning &&
                      machine.esp32Connected &&
                      !machine.faultCoolingMode &&
                      !machine.safetyCoolingActive &&
                      !isBusy
                  ? _stopProcess
                  : null,

              icon: _stoppingProcess
                  ? const SizedBox(
                      width: 20,
                      height: 20,

                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.stop),

              label: Text(
                _stoppingProcess
                    ? 'STOPPING...'
                    : machine.processStage == 'COOLING'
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

          if (!machine.esp32Connected && machine.machineRunning) ...[
            const SizedBox(height: 12),

            const Text(
              'Connection lost while the machine is running. '
              'Check the physical machine immediately. '
              'App controls cannot confirm shutdown.',

              style: TextStyle(
                color: Colors.red,

                fontWeight: FontWeight.bold,

                fontSize: 12,
              ),
            ),
          ],

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  //============================================================
  // SENSOR CARD
  //============================================================

  Widget _sensorCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String sensor,
    required String value,
    required bool available,
  }) {
    final theme = Theme.of(context);

    return Container(
      constraints: const BoxConstraints(minHeight: 150),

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
          Icon(icon, color: const Color(0xFF0F766E), size: 30),

          const SizedBox(height: 10),

          Text(
            title,

            style: TextStyle(
              fontSize: 12,

              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            value,

            maxLines: 2,

            overflow: TextOverflow.ellipsis,

            style: TextStyle(
              fontSize: 20,

              fontWeight: FontWeight.bold,

              color: available ? theme.colorScheme.onSurface : Colors.orange,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            sensor,

            style: TextStyle(
              fontSize: 11,

              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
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
            machine.esp32Connected ? machine.esp32StartSource : 'OFFLINE',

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

    final dryingTarget = machine.targetTemperature.toStringAsFixed(0);

    final coolingTarget = MachineState.coolingTargetTemperature.toStringAsFixed(
      0,
    );

    final description = isAutomatic
        ? 'Automatic Processing Sequence:\n'
              '1. Start the machine and validate the sensors.\n'
              '2. Heat to the selected MAX6675 readiness target (currently $dryingTarget°C).\n'
              '3. Wait for stable empty-tray weight, press physical tare, load fish, confirm Start Drying.\n'
              '4. Turn OFF the heater after drying.\n'
              '5. Keep Fan and Exhaust ON during cooling.\n'
              '6. Confirm cooling at $coolingTarget°C or below.\n'
              '7. Shut down and save the process history.'
        : 'Manual Operation:\n'
              '• Independently control the Fan and Exhaust.\n'
              '• Monitor actual chamber temperature.\n'
              '• Monitor stable fish weight.\n'
              '• Manually control the heater when permitted.\n'
              '• Heater operation uses a five-minute timer.\n'
              '• Normal stop requests final cooling.';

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
      case 'FAULT_COOLING':
        statusColor = Colors.red;
        break;

      case 'STOPPED':
      case 'DRYING':
        statusColor = Colors.orange;
        break;

      case 'COOLING':
        statusColor = Colors.blue;
        break;

      default:
        statusColor = Colors.teal;
    }

    if (!machine.esp32Connected && machine.machineRunning) {
      statusColor = Colors.red;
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
                  !machine.esp32Connected && machine.machineRunning
                      ? 'Connection Lost'
                      : machine.stageDescription,

                  style: TextStyle(
                    fontWeight: FontWeight.bold,

                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          //====================================================
          // PROCESS INFORMATION
          //====================================================
          _statusRow('Machine Mode', machine.machineMode),

          _statusRow('Elapsed Time', machine.formattedTime),

          const Divider(),

          //====================================================
          // TEMPERATURE
          //====================================================
          _statusRow('Chamber Temperature', temperatureDisplay),

          _statusRow(
            'Target Temperature',
            '${machine.targetTemperature.toStringAsFixed(0)}°C',
          ),

          //====================================================
          // WEIGHT INFORMATION
          //====================================================
          _statusRow(
            'Initial Weight',

            machine.initialWeight > 0
                ? '${(machine.initialWeight * 1000).toStringAsFixed(2)} g'
                : 'No data',
          ),

          _statusRow('Current Weight', weightDisplay),

          _statusRow(
            'Weight Loss',

            machine.hasWeightLossData && machine.esp32Connected
                ? '${(machine.weightLoss * 1000).toStringAsFixed(2)} g'
                : 'No data',
          ),

          _statusRow(
            'Weight Loss Percentage',

            machine.hasWeightLossData && machine.esp32Connected
                ? '${machine.weightLossPercent.toStringAsFixed(2)}%'
                : 'No data',
          ),

          const Divider(),

          //====================================================
          // RELAY STATUS
          //====================================================
          _statusRow(
            'Heater',

            machine.heaterFault ? 'FAULT' : _relayStatus(machine.heaterOn),
          ),

          _statusRow('Fan', _relayStatus(machine.fanOn)),

          _statusRow('Exhaust', _relayStatus(machine.exhaustRunning)),

          //====================================================
          // DRYING TIMER
          //====================================================
          if (machine.isAutomaticMode && machine.processStage == 'DRYING') ...[
            const Divider(),

            _statusRow('Drying Timer', machine.formattedHeaterInterval),

            _statusRow(
              'Drying Target',

              '${machine.targetTemperature.toStringAsFixed(0)}°C',
            ),

            _statusRow(
              'Target Reached',

              machine.dryingTargetReached ? 'YES' : 'NO',
            ),

            const SizedBox(height: 10),

            Text(
              machine.dryingTargetReached
                  ? 'Drying countdown is in progress.'
                  : 'Waiting for confirmed drying countdown.',

              style: TextStyle(
                fontSize: 12,

                color: machine.dryingTargetReached
                    ? Colors.green
                    : Colors.orange,

                fontWeight: FontWeight.w600,
              ),
            ),
          ],

          //====================================================
          // FINAL COOLING
          //====================================================
          if (machine.processStage == 'COOLING') ...[
            const Divider(),

            _statusRow(
              'Final Cooling Target',

              '${MachineState.coolingTargetTemperature.toStringAsFixed(0)}°C',
            ),

            _statusRow(
              'Cooling Status',

              machine.heaterOn
                  ? 'Waiting for heater OFF'
                  : machine.fanOn && machine.exhaustRunning
                  ? 'Cooling'
                  : 'Waiting for relays',
            ),

            const SizedBox(height: 10),

            const Text(
              'Final cooling requires the heater to remain OFF '
              'and the Fan and Exhaust to remain ON. '
              'Shutdown follows confirmation of the 35°C target.',

              style: TextStyle(
                color: Colors.orange,

                fontSize: 12,

                fontWeight: FontWeight.w600,
              ),
            ),
          ],

          //====================================================
          // SAFETY COOLING
          //====================================================
          if (machine.processStage == 'FAULT_COOLING') ...[
            const Divider(),

            _statusRow(
              'Safety Cooling Target',

              '${MachineState.safetyCoolingTargetTemperature.toStringAsFixed(0)}°C',
            ),

            const SizedBox(height: 10),

            const Text(
              'Heater fault detected. '
              'Keep the heater OFF and check the physical '
              'machine while cooling is in progress.',

              style: TextStyle(
                color: Colors.red,

                fontSize: 12,

                fontWeight: FontWeight.bold,
              ),
            ),
          ],

          //====================================================
          // HEATER FAULT WARNING
          //====================================================
          if (machine.heaterFault && machine.processStage != 'FAULT_COOLING')
            const Padding(
              padding: EdgeInsets.only(top: 10),

              child: Text(
                'WARNING: Heater safety fault detected. '
                'Check and reset the physical machine '
                'before restarting.',

                style: TextStyle(
                  color: Colors.red,

                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

          //====================================================
          // COMPLETED PROCESS
          //====================================================
          if (machine.processStage == 'COMPLETED')
            const Padding(
              padding: EdgeInsets.only(top: 10),

              child: Text(
                'Processing completed. '
                'The machine has shut down.',

                style: TextStyle(
                  color: Colors.green,

                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }

  //============================================================
  // STATUS ROW
  //============================================================

  Widget _statusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),

      child: Row(
        children: [
          Expanded(child: Text(label)),

          const SizedBox(width: 12),

          Flexible(
            child: Text(
              value,

              textAlign: TextAlign.right,

              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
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

  Future<void> _setHeater(bool value) async {
    if (isBusy) return;

    if (!machine.esp32Connected) {
      _showMessage('ESP32 is not connected.');
      return;
    }

    setState(() {
      _relayCommandInProgress = true;
    });

    try {
      await machine.setHeater(value);

      if (!mounted) return;

      _showMessage(
        machine.heaterOn == value
            ? 'Heater is ${value ? 'ON' : 'OFF'}.'
            : 'Heater command sent. State is unconfirmed.',
      );
    } catch (e) {
      if (!mounted) return;

      _showMessage('Heater command failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _relayCommandInProgress = false;
        });
      }
    }
  }

  //============================================================
  // FAN COMMAND
  //============================================================

  Future<void> _setFan(bool value) async {
    if (isBusy) return;

    if (!machine.esp32Connected) {
      _showMessage('ESP32 is not connected.');
      return;
    }

    setState(() {
      _relayCommandInProgress = true;
    });

    try {
      await machine.setFan(value);

      if (!mounted) return;

      _showMessage(
        machine.fanOn == value
            ? 'Fan is ${value ? 'ON' : 'OFF'}.'
            : 'Fan command sent. State is unconfirmed.',
      );
    } catch (e) {
      if (!mounted) return;

      _showMessage('Fan command failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _relayCommandInProgress = false;
        });
      }
    }
  }

  //============================================================
  // EXHAUST COMMAND
  //============================================================

  Future<void> _setExhaust(bool value) async {
    if (isBusy) return;

    if (!machine.esp32Connected) {
      _showMessage('ESP32 is not connected.');
      return;
    }

    setState(() {
      _relayCommandInProgress = true;
    });

    try {
      await machine.setExhaust(value);

      if (!mounted) return;

      _showMessage(
        machine.exhaustRunning == value
            ? 'Exhaust is ${value ? 'ON' : 'OFF'}.'
            : 'Exhaust command sent. State is unconfirmed.',
      );
    } catch (e) {
      if (!mounted) return;

      _showMessage('Exhaust command failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _relayCommandInProgress = false;
        });
      }
    }
  }

  //============================================================
  // START PROCESS
  //============================================================

  Future<void> _startProcess() async {
    if (isBusy || machine.machineRunning) {
      return;
    }

    if (!machine.esp32Connected) {
      _showMessage('ESP32 is not connected.');

      return;
    }

    if (machine.heaterFault) {
      _showMessage(
        'Heater fault is still latched. '
        'Check and reset the physical machine.',
      );

      return;
    }

    if (!machine.canStartFromChamber || !_validStartInputs ||
        (isAutomatic && !machine.chamberStartFirmwareSupported)) {
      _showMessage('Wait for 55 C, stable fish weight and complete inputs.');
      return;
    }

    //==========================================================

    // VALIDATE TARGET TEMPERATURE
    //==========================================================

    final double? target = double.tryParse(targetController.text.trim());

    if (target == null ||
        !target.isFinite ||
        target < 30 ||
        target >= MachineState.heaterFaultTemperature) {
      _showMessage(
        'Temperature must be at least 30°C '
        'and below the heater fault threshold.',
      );

      return;
    }

    //==========================================================
    // VALIDATE DRYING DURATION
    //==========================================================

    int totalHeaterSeconds = machine.heaterIntervalDuration;

    if (isAutomatic) {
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

      totalHeaterSeconds = heaterMinutes * 60 + heaterSeconds;

      if (totalHeaterSeconds <= 0 || totalHeaterSeconds > 300 * 60) {
        _showMessage(
          'Drying duration must be between '
          '1 second and 300 minutes.',
        );

        return;
      }
    }

    //==========================================================

    // VALIDATE INITIAL FISH WEIGHT
    //==========================================================

    final startingWeight = isAutomatic
        ? machine.currentWeight
        : double.tryParse(weightController.text.trim());

    if (startingWeight == null ||
        !startingWeight.isFinite ||
        startingWeight <= 0 ||
        startingWeight > 100) {
      _showMessage(
        'Enter a valid initial fish weight '
        'greater than 0 and up to 100 kg.',
      );

      return;
    }

    //==========================================================
    // START MACHINE
    //==========================================================

    setState(() {
      _startingProcess = true;
    });

    final processMode = selectedMode;

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirm processing start'),
          content: const Text('Confirm empty-tray tare was completed, fish is loaded, doors are closed, C100FK02 is configured, and machine is supervised.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Start')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await machine.startProcess(
        target: target,

        duration: 0,

        heaterInterval: totalHeaterSeconds,

        mode: processMode,

        startingWeight: startingWeight,
      );

      if (!mounted) return;

      if (!machine.machineRunning) {
        _showMessage('Machine startup was not confirmed.');

        return;
      }

      final minutes = totalHeaterSeconds ~/ 60;

      final seconds = totalHeaterSeconds % 60;

      _showMessage(
        'Process started successfully!\n'
        'Mode: $processMode\n'
        'Target Temperature: '
        '${target.toStringAsFixed(0)}°C\n'
        'Initial Weight: '
        '${(machine.initialWeight * 1000).toStringAsFixed(2)} g\n'
        'Current Weight: $weightDisplay'
        '${processMode == 'Automatic' ? '\nDrying Duration: ${minutes}m ${seconds.toString().padLeft(2, '0')}s' : ''}',
      );

      widget.onProcessStarted?.call();
    } catch (e) {
      if (!mounted) return;

      _showMessage('Failed to start process: $e');
    } finally {
      if (mounted) {
        setState(() {
          _startingProcess = false;
        });
      }
    }
  }

  //============================================================
  // STOP PROCESS
  //============================================================

  Future<void> _stopProcess() async {
    if (!machine.machineRunning || isBusy) {
      return;
    }

    if (!machine.esp32Connected) {
      _showMessage(
        'ESP32 is disconnected. '
        'Check the physical machine.',
      );

      return;
    }

    if (machine.faultCoolingMode || machine.safetyCoolingActive) {
      _showMessage(
        'Safety cooling is active. '
        'Check the machine before shutdown.',
      );

      return;
    }

    final bool alreadyCooling = machine.processStage == 'COOLING';

    final coolingTarget = MachineState.coolingTargetTemperature.toStringAsFixed(
      0,
    );

    final shouldStop = await showDialog<bool>(
      context: context,

      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);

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
                      'The process will be recorded as STOPPED '
                      'after the chamber reaches $coolingTarget°C '
                      'and shutdown is confirmed.'
                : 'The machine will request heater shutdown '
                      'and begin final cooling. '
                      'Fan and Exhaust must remain ON until the '
                      'chamber reaches $coolingTarget°C. '
                      'The process will then be recorded as STOPPED.',

            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },

              child: const Text('Cancel'),
            ),

            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },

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

    if (shouldStop != true || !mounted) {
      return;
    }

    if (isBusy || !machine.machineRunning) {
      return;
    }

    setState(() {
      _stoppingProcess = true;
    });

    try {
      await machine.stopProcess();

      if (!mounted) return;

      if (machine.processStage == 'COOLING') {
        _showMessage(
          'Final cooling requested. '
          'Monitor the actual heater, Fan and Exhaust status. '
          'The process will be saved as STOPPED after '
          'cooling and shutdown are confirmed.',
        );
      } else if (!machine.machineRunning) {
        _showMessage('The machine has stopped.');
      } else {
        _showMessage('Stop requested. Waiting for machine confirmation.');
      }
    } catch (e) {
      if (!mounted) return;

      _showMessage('Failed to stop machine: $e');
    } finally {
      if (mounted) {
        setState(() {
          _stoppingProcess = false;
        });
      }
    }
  }

  //============================================================
  // SHOW MESSAGE
  //============================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }
}
