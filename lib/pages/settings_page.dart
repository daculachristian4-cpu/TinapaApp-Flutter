import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/machine_state.dart';

class SettingsPage extends StatefulWidget {
  final MachineState machine;
  final VoidCallback onResetSettings;

  final bool isDarkMode;
  final ValueChanged<bool> onThemeChanged;

  const SettingsPage({
    super.key,
    required this.machine,
    required this.onResetSettings,
    required this.isDarkMode,
    required this.onThemeChanged,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _vendorName = 'Loading...';

  bool _loadingVendorName = true;

  bool _supabaseConnected = false;

  bool _checkingSupabase = false;

  DateTime? _lastSupabaseCheck;

  Timer? _supabaseTimer;

  MachineState get machine => widget.machine;

  SupabaseClient get _supabase => Supabase.instance.client;

  //============================================================
  // INITIALIZATION
  //============================================================

  @override
  void initState() {
    super.initState();

    _loadVendorProfile();

    _checkSupabaseConnection();

    _supabaseTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkSupabaseConnection(),
    );
  }

  //============================================================
  // DISPOSE
  //============================================================

  @override
  void dispose() {
    _supabaseTimer?.cancel();

    super.dispose();
  }

  //============================================================
  // LOAD VENDOR PROFILE
  //============================================================

  Future<void> _loadVendorProfile() async {
    try {
      final user = _supabase.auth.currentUser;

      if (user == null) {
        if (!mounted) return;

        setState(() {
          _vendorName = 'No vendor';
          _loadingVendorName = false;
        });

        return;
      }

      final response = await _supabase
          .from('vendor_profiles')
          .select('vendor_name')
          .eq('user_id', user.id)
          .maybeSingle();

      final metadataName = user.userMetadata?['vendor_name']?.toString();

      final profileName = response?['vendor_name']?.toString().trim();

      if (!mounted) return;

      setState(() {
        if (profileName != null && profileName.isNotEmpty) {
          _vendorName = profileName;
        } else if (metadataName != null && metadataName.trim().isNotEmpty) {
          _vendorName = metadataName.trim();
        } else {
          _vendorName = 'Vendor';
        }

        _loadingVendorName = false;
      });
    } catch (e) {
      debugPrint('VENDOR PROFILE ERROR: $e');

      final user = _supabase.auth.currentUser;

      final metadataName = user?.userMetadata?['vendor_name']?.toString();

      if (!mounted) return;

      setState(() {
        _vendorName = metadataName?.trim().isNotEmpty == true
            ? metadataName!.trim()
            : 'Vendor';

        _loadingVendorName = false;
      });
    }
  }

  //============================================================
  // CHECK SUPABASE CONNECTION
  //============================================================

  Future<void> _checkSupabaseConnection() async {
    if (_checkingSupabase || !mounted) return;

    setState(() {
      _checkingSupabase = true;
    });

    bool connected = false;

    try {
      final user = _supabase.auth.currentUser;

      if (user == null) {
        throw Exception('No logged-in user.');
      }

      await _supabase
          .from('processes')
          .select('id')
          .limit(1)
          .timeout(const Duration(seconds: 5));

      connected = true;

      debugPrint('SUPABASE STATUS: CONNECTED');
    } catch (e) {
      connected = false;

      debugPrint('SUPABASE STATUS: DISCONNECTED - $e');
    }

    if (!mounted) return;

    setState(() {
      _supabaseConnected = connected;

      _checkingSupabase = false;

      _lastSupabaseCheck = DateTime.now();
    });
  }

  //============================================================
  // LOGOUT
  //============================================================

  Future<void> _logout(BuildContext context) async {
    if (machine.machineRunning || !machine.esp32Connected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cannot logout while the machine is running '
            'or its status cannot be confirmed.',
          ),
        ),
      );

      return;
    }

    final shouldLogout = await showDialog<bool>(
      context: context,

      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Logout'),

          content: const Text(
            'Are you sure you want to logout '
            'from this account?',
          ),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },

              child: const Text('CANCEL'),
            ),

            ElevatedButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },

              child: const Text('LOGOUT'),
            ),
          ],
        );
      },
    );

    if (shouldLogout != true || !context.mounted) {
      return;
    }

    // Recheck the machine state before signing out.

    if (machine.machineRunning || !machine.esp32Connected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Logout is disabled because the machine '
            'is running or its status is unknown.',
          ),
        ),
      );

      return;
    }

    try {
      await _supabase.auth.signOut();
    } on AuthException catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Logout failed: ${e.message}')));
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Logout failed: $e')));
    }
  }

  //============================================================
  // ESP32 STATUS
  //============================================================

  String get _esp32Status {
    return machine.esp32Connected ? 'Connected' : 'Disconnected';
  }

  //============================================================
  // SUPABASE STATUS
  //============================================================

  String get _databaseStatus {
    if (_checkingSupabase) {
      return 'Checking...';
    }

    return _supabaseConnected ? 'Connected' : 'Disconnected';
  }

  //============================================================
  // MAX6675 TEMPERATURE STATUS
  //============================================================

  String get _temperatureStatus {
    if (!machine.esp32Connected) {
      return 'Offline';
    }

    if (!machine.machineRunning) {
      return 'Idle';
    }

    return machine.hasActualTemperature ? 'Data received' : 'No data';
  }

  bool get _temperatureAvailable =>
      machine.esp32Connected &&
      machine.machineRunning &&
      machine.hasActualTemperature;

  //============================================================
  // HX711 WEIGHT STATUS
  //============================================================

  String get _weightStatus {
    if (!machine.esp32Connected) {
      return 'Offline';
    }

    if (!machine.machineRunning) {
      return 'Idle';
    }

    if (machine.weightTaring) {
      return 'Taring...';
    }

    if (machine.weightUnstable) {
      return 'Unstable';
    }

    if (machine.weightSensorError) {
      return 'Sensor error';
    }

    return machine.hasActualWeight ? 'Stable reading' : 'No data';
  }

  bool get _weightAvailable =>
      machine.esp32Connected &&
      machine.machineRunning &&
      machine.hasActualWeight &&
      !machine.weightUnstable &&
      !machine.weightTaring &&
      !machine.weightSensorError;

  //============================================================
  // CHAMBER TEMPERATURE DISPLAY
  //============================================================

  String get _temperatureDisplay {
    if (!machine.esp32Connected) {
      return 'Disconnected';
    }

    if (!machine.hasActualTemperature || machine.currentTemperature == null) {
      return 'No data';
    }

    return '${machine.currentTemperature!.toStringAsFixed(2)}°C';
  }

  //============================================================
  // FISH WEIGHT DISPLAY
  //============================================================

  String get _weightDisplay {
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
      return 'No data';
    }

    // Convert kilograms to grams for display.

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
  // MACHINE STATUS
  //============================================================

  String get _machineStatus {
    if (machine.heaterFault && !machine.faultCoolingMode) {
      return 'Heater Fault';
    }

    if (!machine.esp32Connected) {
      return 'Status Unknown';
    }

    if (machine.safetyCoolingActive ||
        machine.faultCoolingMode ||
        machine.processStage == 'FAULT_COOLING') {
      return 'Safety Cooling';
    }

    if (machine.processStage == 'COOLING' && machine.machineRunning) {
      return 'Final Cooling';
    }

    if (machine.machineRunning) {
      return 'Running';
    }

    return 'Idle';
  }

  //============================================================
  // LAST DATABASE CHECK
  //============================================================

  String get _lastSupabaseCheckText {
    if (_lastSupabaseCheck == null) {
      return 'Not checked yet';
    }

    final time = _lastSupabaseCheck!;

    final hour = time.hour.toString().padLeft(2, '0');

    final minute = time.minute.toString().padLeft(2, '0');

    final second = time.second.toString().padLeft(2, '0');

    return '$hour:$minute:$second';
  }

  //============================================================
  // BUILD SETTINGS PAGE
  //============================================================

  @override
  Widget build(BuildContext context) {
    final user = _supabase.auth.currentUser;

    final userEmail = user?.email ?? 'No logged-in user';

    return AnimatedBuilder(
      animation: machine,

      builder: (context, child) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              //================================================
              // PAGE TITLE
              //================================================

              const Text(
                'Settings',

                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 5),

              _description(
                'Machine configuration, safety information, '
                'and system details.',
              ),

              const SizedBox(height: 20),

              //================================================
              // APPEARANCE
              //================================================
              _controlCard(
                title: 'Appearance',

                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,

                  secondary: Icon(
                    widget.isDarkMode ? Icons.dark_mode : Icons.light_mode,

                    color: const Color(0xFF0F766E),
                  ),

                  title: Text(
                    widget.isDarkMode ? 'Dark Mode' : 'Light Mode',

                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),

                  subtitle: _description(
                    widget.isDarkMode
                        ? 'Dark theme is currently enabled.'
                        : 'Light theme is currently enabled.',
                  ),

                  value: widget.isDarkMode,

                  onChanged: widget.onThemeChanged,
                ),
              ),

              //================================================
              // USER INFORMATION
              //================================================
              _controlCard(
                title: 'User Information',

                child: Column(
                  children: [
                    _settingRow(
                      'Vendor Name',

                      _loadingVendorName ? 'Loading...' : _vendorName,
                    ),

                    _settingRow('Email', userEmail),

                    _settingRow('Operator', 'Machine Operator'),

                    _settingRow('Role', 'Operator'),

                    _settingRow('Access', 'Standard'),
                  ],
                ),
              ),

              //================================================
              // MACHINE SETUP
              //================================================
              _controlCard(
                title: 'Machine Setup',

                child: Column(
                  children: [
                    _settingRow('Machine Status', _machineStatus),

                    _settingRow('Processing Mode', machine.machineMode),

                    _settingRow('Process Stage', machine.stageDescription),

                    const Divider(),

                    //============================================
                    // TEMPERATURE INFORMATION
                    //============================================
                    _settingRow(
                      'MAX6675 Readiness Target',

                      '${machine.targetTemperature.toStringAsFixed(0)}°C',
                    ),

                    _settingRow('Chamber Temperature', _temperatureDisplay),

                    if (machine.isAutomaticMode)
                      _settingRow(
                        'Automatic Drying Target',

                        '${MachineState.automaticTargetTemperature.toStringAsFixed(0)}°C',
                      ),

                    _settingRow(
                      'Final Cooling Target',

                      '${MachineState.coolingTargetTemperature.toStringAsFixed(0)}°C',
                    ),

                    _settingRow(
                      'Safety Cooling Target',

                      '${MachineState.safetyCoolingTargetTemperature.toStringAsFixed(0)}°C',
                    ),

                    const Divider(),

                    //============================================
                    // PROCESS DURATION
                    //============================================
                    _settingRow(
                      'Process Duration',

                      machine.formattedProcessDuration,
                    ),

                    if (machine.isAutomaticMode)
                      _settingRow(
                        'Drying Timer',

                        machine.formattedHeaterInterval,
                      ),

                    const Divider(),

                    //============================================
                    // FISH WEIGHT
                    //============================================
                    _settingRow(
                      'Initial Weight',

                      machine.initialWeight > 0
                          ? '${(machine.initialWeight * 1000).toStringAsFixed(2)} g'
                          : 'No data',
                    ),

                    _settingRow('Current Fish Weight', _weightDisplay),

                    _settingRow(
                      'Weight Loss',

                      machine.hasWeightLossData && machine.esp32Connected
                          ? '${(machine.weightLoss * 1000).toStringAsFixed(2)} g'
                          : 'No data',
                    ),

                    _settingRow(
                      'Weight Loss Percentage',

                      machine.hasWeightLossData && machine.esp32Connected
                          ? '${machine.weightLossPercent.toStringAsFixed(1)}%'
                          : 'No data',
                    ),
                  ],
                ),
              ),

              //================================================
              // RESET SETTINGS
              //================================================
              const SizedBox(height: 10),

              SizedBox(
                width: double.infinity,

                child: ElevatedButton.icon(
                  onPressed: machine.machineRunning
                      ? null
                      : widget.onResetSettings,

                  icon: const Icon(Icons.restore),

                  label: const Text('RESET SETTINGS'),

                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                ),
              ),

              const SizedBox(height: 20),

              //================================================
              // CONNECTION AND SENSOR STATUS
              //================================================
              _controlCard(
                title: 'Connection & Sensor Status',

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    _statusItem(
                      icon: Icons.memory,

                      title: 'ESP32 Controller',

                      status: _esp32Status,

                      isActive: machine.esp32Connected,
                    ),

                    _statusItem(
                      icon: Icons.cloud_done,

                      title: 'Supabase Database',

                      status: _databaseStatus,

                      isActive: _supabaseConnected && !_checkingSupabase,
                    ),

                    const Divider(height: 24),

                    //============================================
                    // MAX6675
                    //============================================
                    _statusItem(
                      icon: Icons.thermostat,

                      title: 'MAX6675 Temperature Sensor',

                      status: _temperatureStatus,

                      isActive: _temperatureAvailable,
                    ),

                    _settingRow('Chamber Temperature', _temperatureDisplay),

                    const Divider(height: 24),

                    //============================================
                    // HX711 LOAD CELL
                    //============================================
                    _statusItem(
                      icon: Icons.scale,

                      title: 'HX711 Weight Sensor',

                      status: _weightStatus,

                      isActive: _weightAvailable,
                    ),

                    _settingRow('Fish Weight', _weightDisplay),

                    if (machine.esp32Connected &&
                        machine.machineRunning &&
                        machine.weightUnstable)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),

                        child: Text(
                          'The weighing platform is unstable. '
                          'Wait until the reading stabilizes.',

                          style: TextStyle(
                            color: Colors.orange,

                            fontSize: 12,

                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),

                    if (machine.esp32Connected &&
                        machine.machineRunning &&
                        machine.weightTaring)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),

                        child: Text(
                          'Tare operation in progress. '
                          'Keep the platform empty and still.',

                          style: TextStyle(color: Colors.orange, fontSize: 12),
                        ),
                      ),

                    const Divider(height: 24),

                    _settingRow('Last Database Check', _lastSupabaseCheckText),

                    const SizedBox(height: 8),

                    SizedBox(
                      width: double.infinity,

                      child: OutlinedButton.icon(
                        onPressed: _checkingSupabase
                            ? null
                            : _checkSupabaseConnection,

                        icon: _checkingSupabase
                            ? const SizedBox(
                                width: 16,

                                height: 16,

                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh),

                        label: const Text('REFRESH CONNECTION STATUS'),
                      ),
                    ),

                    const SizedBox(height: 8),

                    _description(
                      'Sensor status is based on readings '
                      'reported by the ESP32. '
                      'The temperature sensor monitors chamber '
                      'temperature, while the HX711 measures '
                      'stable fish weight.',
                    ),
                  ],
                ),
              ),

              //================================================
              // COMPONENT STATUS
              //================================================
              _controlCard(
                title: 'Component Status',

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    _statusItem(
                      icon: Icons.air,

                      title: 'Fan',

                      status: _relayStatus(machine.fanOn),

                      isActive: machine.esp32Connected && machine.fanOn,
                    ),

                    _statusItem(
                      icon: Icons.wind_power,

                      title: 'Exhaust',

                      status: _relayStatus(machine.exhaustRunning),

                      isActive:
                          machine.esp32Connected && machine.exhaustRunning,
                    ),

                    _statusItem(
                      icon: Icons.local_fire_department,

                      title: 'Heater / C100FK02',

                      status: machine.heaterFault
                          ? 'FAULT'
                          : _relayStatus(machine.heaterOn),

                      isActive:
                          machine.esp32Connected &&
                          machine.heaterOn &&
                          !machine.heaterFault,
                    ),

                    const Divider(),

                    _description(
                      'Fan and Exhaust are independently '
                      'controlled during permitted manual '
                      'operation. During automatic operation '
                      'and cooling, the required controls '
                      'remain locked.',
                    ),

                    const SizedBox(height: 8),

                    _description(
                      'Heater status indicates the C100FK02 '
                      'power relay state, not direct confirmation '
                      'of heating-element output.',
                    ),

                    if (machine.heaterFault) ...[
                      const SizedBox(height: 12),

                      const Text(
                        'WARNING: Heater safety fault detected. '
                        'Do not restart until the physical machine '
                        'has been inspected.',

                        style: TextStyle(
                          color: Colors.red,

                          fontWeight: FontWeight.bold,

                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              //================================================
              // GUIDE FOR USE
              //================================================
              _controlCard(
                title: 'Guide for Use',

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    _guideStep(
                      number: '1',

                      title: 'Check the Machine',

                      description:
                          'Make sure the machine is clean, '
                          'properly assembled, and safe to use. '
                          'Check the ESP32 connection and '
                          'the temperature controller.',
                    ),

                    _guideStep(
                      number: '2',

                      title: 'Prepare the Weighing Platform',

                      description:
                          'Make sure the weighing platform is '
                          'empty and stable before performing '
                          'the load cell tare operation.',
                    ),

                    _guideStep(
                      number: '3',

                      title: 'Prepare the Fish',

                      description:
                          'Prepare and weigh the fish using '
                          'an appropriate weighing method. '
                          'Place the fish securely on the '
                          'processing platform.',
                    ),

                    _guideStep(
                      number: '4',

                      title: 'Select Processing Mode',

                      description:
                          'Open Machine Control and choose '
                          'Automatic or Manual Mode. '
                          'Automatic Mode manages drying '
                          'and final cooling, while Manual Mode '
                          'allows permitted individual controls.',
                    ),

                    _guideStep(
                      number: '5',

                      title: 'Set the Temperature',

                      description:
                          'Automatic Mode uses a 65°C '
                          'app monitoring target. '
                          'Set and verify the actual operating '
                          'temperature on the external C100FK02 '
                          'controller before operation.',
                    ),

                    _guideStep(
                      number: '6',

                      title: 'Set the Drying Duration',

                      description:
                          'For Automatic Mode, enter the '
                          'desired drying duration in minutes '
                          'and seconds. The countdown begins '
                          'after the chamber reaches the '
                          'configured drying target.',
                    ),

                    _guideStep(
                      number: '7',

                      title: 'Enter the Initial Weight',

                      description:
                          'Enter the starting weight of the '
                          'fish in kilograms. '
                          'For example, 250 grams is 0.250 kg.',
                    ),

                    _guideStep(
                      number: '8',

                      title: 'Start the Process',

                      description:
                          'Press START PROCESS and wait for '
                          'the ESP32 to confirm startup. '
                          'Observe the physical machine and '
                          'check that the required sensors '
                          'and components are operating.',
                    ),

                    _guideStep(
                      number: '9',

                      title: 'Monitor the Process',

                      description:
                          'Monitor chamber temperature, '
                          'fish weight, Fan and Exhaust status, '
                          'drying duration, and weight loss '
                          'using the Monitoring page.',
                    ),

                    _guideStep(
                      number: '10',

                      title: 'Final Cooling',

                      description:
                          'After drying, the app requests '
                          'heater shutdown and keeps the '
                          'Fan and Exhaust operating until '
                          'the chamber reaches the configured '
                          '35°C final cooling target.',
                    ),

                    _guideStep(
                      number: '11',

                      title: 'Complete or Stop the Process',

                      description:
                          'The automatic process requests '
                          'shutdown after final cooling. '
                          'STOP PROCESS requests a normal '
                          'stop and cooling sequence. '
                          'Always confirm the physical machine '
                          'has safely stopped.',
                    ),

                    _guideStep(
                      number: '12',

                      title: 'Check Process History',

                      description:
                          'Open Process History to review '
                          'completed, stopped, or faulted '
                          'processing records and the saved '
                          'temperature and weight data.',
                    ),
                  ],
                ),
              ),

              //================================================
              // SAFETY PROTOCOLS
              //================================================
              _controlCard(
                title: 'Safety Protocols',

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    _safetyItem(
                      icon: Icons.warning_amber_rounded,

                      title: 'Before Operation',

                      description:
                          'Make sure the machine is clean, '
                          'properly assembled, and ready '
                          'for operation. Inspect the electrical '
                          'connections, sensors, and relays '
                          'before starting.',
                    ),

                    _safetyItem(
                      icon: Icons.thermostat,

                      title: 'Temperature Safety',

                      description:
                          'Do not touch hot surfaces during '
                          'processing. Use an independent '
                          'temperature controller and appropriate '
                          'hardware overtemperature protection.',
                    ),

                    _safetyItem(
                      icon: Icons.scale,

                      title: 'Load Cell Safety',

                      description:
                          'Do not exceed the rated capacity '
                          'of the load cell. Avoid sudden impacts, '
                          'excessive vibration, and contact '
                          'between the weighing platform '
                          'and other machine components.',
                    ),

                    _safetyItem(
                      icon: Icons.power,

                      title: 'Electrical Safety',

                      description:
                          'Keep electrical components away '
                          'from water. Do not operate the machine '
                          'if the power cable, relays, wiring, '
                          'or electrical components are damaged.',
                    ),

                    _safetyItem(
                      icon: Icons.directions_run,

                      title: 'During Operation',

                      description:
                          'Do not open, modify, or interfere '
                          'with the machine while it is running. '
                          'Do not leave the heating equipment '
                          'unattended.',
                    ),

                    _safetyItem(
                      icon: Icons.air,

                      title: 'Fan and Exhaust Safety',

                      description:
                          'Keep ventilation openings unobstructed. '
                          'Do not disable the required airflow '
                          'during heating or cooling.',
                    ),

                    _safetyItem(
                      icon: Icons.stop_circle_outlined,

                      title: 'Emergency Stop',

                      description:
                          'If overheating, electrical failure, '
                          'abnormal noise, or another dangerous '
                          'condition occurs, use the physical '
                          'emergency stop or appropriate power '
                          'isolation procedure. Do not rely '
                          'only on the application or Wi-Fi.',
                    ),

                    _safetyItem(
                      icon: Icons.wifi_off,

                      title: 'Connection Failure',

                      description:
                          'If the ESP32 disconnects while the '
                          'machine is running, check the physical '
                          'machine immediately. The application '
                          'cannot confirm live component status '
                          'without communication.',
                    ),

                    _safetyItem(
                      icon: Icons.local_fire_department,

                      title: 'Heater Fault',

                      description:
                          'If a heater fault occurs, do not '
                          'restart the heater until the cause '
                          'has been identified and corrected. '
                          'Confirm that the heating element '
                          'has been safely de-energized.',
                    ),

                    _safetyItem(
                      icon: Icons.cleaning_services,

                      title: 'After Operation',

                      description:
                          'Wait until the machine has safely '
                          'stopped and cooled before cleaning, '
                          'handling the processed fish, or '
                          'performing maintenance.',
                    ),

                    _safetyItem(
                      icon: Icons.health_and_safety,

                      title: 'General Food Safety',

                      description:
                          'Follow appropriate food-handling '
                          'practices. Chamber temperature '
                          'and weight loss alone do not confirm '
                          'that the fish is safe to consume.',
                    ),
                  ],
                ),
              ),

              //================================================
              // TROUBLESHOOTING GUIDE
              //================================================
              _controlCard(
                title: 'Troubleshooting Guide',

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    _troubleshootingItem(
                      icon: Icons.thermostat,

                      problem: 'Temperature sensor is not updating',

                      solution:
                          'Check the MAX6675 thermocouple '
                          'connection and ESP32 Slave readings. '
                          'Make sure the Master receives valid '
                          'temperature data.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.thermostat_auto,

                      problem: 'Temperature reading is inaccurate',

                      solution:
                          'Compare the MAX6675 reading '
                          'with a suitable calibrated reference '
                          'at the same measurement location. '
                          'Verify the sensor calibration '
                          'before using the heater.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.scale,

                      problem: 'Weight sensor is not updating',

                      solution:
                          'Check the HX711 connection, '
                          'load cell wiring, and ESP32 Slave. '
                          'Make sure the weighing platform '
                          'is not obstructed.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.vibration,

                      problem: 'Weight reading is unstable',

                      solution:
                          'Wait for the weighing platform '
                          'to become stable. Check for '
                          'mechanical vibration, loose mounting, '
                          'or components touching the platform. '
                          'Unstable measurements are not '
                          'accepted as live weight readings.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.balance,

                      problem: 'Weight measurement is inaccurate',

                      solution:
                          'Empty the weighing platform '
                          'and perform a tare operation. '
                          'Test using a known reference weight. '
                          'Verify the HX711 calibration factor '
                          'in the ESP32 Slave code.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.wifi_off,

                      problem: 'ESP32 is not connected',

                      solution:
                          'Check the ESP32 power supply, '
                          'Wi-Fi network, IP address, '
                          'and API token configuration. '
                          'Make sure the phone and ESP32 '
                          'can communicate on the network.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.air,

                      problem: 'Fan is not responding',

                      solution:
                          'Check the machine status and '
                          'processing mode. Fan control may '
                          'be locked during automatic operation '
                          'or cooling. Inspect the relay '
                          'and power supply safely.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.wind_power,

                      problem: 'Exhaust is not responding',

                      solution:
                          'Check whether the machine is '
                          'running in Manual Mode. '
                          'Verify the exhaust relay status '
                          'and electrical connections.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.local_fire_department,

                      problem: 'Heater does not start',

                      solution:
                          'Check for heater faults, invalid '
                          'temperature readings, active cooling, '
                          'and controller power. '
                          'Do not bypass safety protections.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.timer_off,

                      problem: 'Drying countdown is not starting',

                      solution:
                          'Automatic drying countdown begins '
                          'after the chamber reaches 65°C. '
                          'Check the MAX6675 reading and '
                          'the actual C100FK02 operating setpoint.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.ac_unit,

                      problem: 'Machine remains in cooling mode',

                      solution:
                          'Check whether the heater is OFF '
                          'and the Fan and Exhaust are ON. '
                          'The normal final cooling target '
                          'is 35°C. Safety cooling uses a '
                          '30°C target. Confirm that the '
                          'temperature sensor is updating.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.cloud_off,

                      problem: 'Supabase database is disconnected',

                      solution:
                          'Check the internet connection, '
                          'Supabase configuration, '
                          'authentication session, and '
                          'database access policies.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.play_disabled,

                      problem: 'Process will not start',

                      solution:
                          'Check the selected mode, '
                          'temperature target, drying duration, '
                          'initial weight, and ESP32 connection. '
                          'Make sure the machine is not already '
                          'running and no heater fault is active.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.stop_circle,

                      problem: 'Process stops unexpectedly',

                      solution:
                          'Check the physical machine, '
                          'power supply, heater fault status, '
                          'and communication connection. '
                          'Restart only after confirming '
                          'the machine is safe.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.show_chart,

                      problem: 'Sensor graph is not updating',

                      solution:
                          'Check whether the temperature '
                          'and weight sensors have valid '
                          'readings. The current graph logic '
                          'requires valid temperature and '
                          'stable weight samples before '
                          'adding a new data point.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.history,

                      problem: 'History records are not loading',

                      solution:
                          'Check the internet connection, '
                          'Supabase database connection, '
                          'and authenticated user session.',
                    ),

                    _troubleshootingItem(
                      icon: Icons.notifications_off,

                      problem: 'Notification is not appearing',

                      solution:
                          'Make sure notifications are enabled '
                          'for the application. Check the '
                          'device notification settings.',
                    ),
                  ],
                ),
              ),

              //================================================
              // SYSTEM STATUS
              //================================================
              _controlCard(
                title: 'System Status',

                child: Column(
                  children: [
                    _statusItem(
                      icon: Icons.memory,

                      title: 'Machine Controller',

                      status: !machine.esp32Connected
                          ? 'Offline'
                          : machine.machineRunning
                          ? 'Active'
                          : 'Standby',

                      isActive: machine.esp32Connected,
                    ),

                    _statusItem(
                      icon: Icons.thermostat,

                      title: 'Temperature Monitoring',

                      status: _temperatureStatus,

                      isActive: _temperatureAvailable,
                    ),

                    _statusItem(
                      icon: Icons.scale,

                      title: 'Weight Monitoring',

                      status: _weightStatus,

                      isActive: _weightAvailable,
                    ),

                    _statusItem(
                      icon: Icons.air,

                      title: 'Fan',

                      status: _relayStatus(machine.fanOn),

                      isActive: machine.esp32Connected && machine.fanOn,
                    ),

                    _statusItem(
                      icon: Icons.wind_power,

                      title: 'Exhaust',

                      status: _relayStatus(machine.exhaustRunning),

                      isActive:
                          machine.esp32Connected && machine.exhaustRunning,
                    ),

                    _statusItem(
                      icon: Icons.cloud_done,

                      title: 'Supabase Database',

                      status: _databaseStatus,

                      isActive: _supabaseConnected && !_checkingSupabase,
                    ),

                    _statusItem(
                      icon: Icons.memory,

                      title: 'ESP32 Connection',

                      status: _esp32Status,

                      isActive: machine.esp32Connected,
                    ),

                    _statusItem(
                      icon: Icons.notifications_active,

                      title: 'Notifications',

                      status: 'Check device settings',

                      isActive: false,
                    ),
                  ],
                ),
              ),

              //================================================
              // ABOUT THE SYSTEM
              //================================================
              _controlCard(
                title: 'About the System',

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    const Text(
                      'TINAPA IoT Processing Machine',

                      style: TextStyle(
                        fontSize: 18,

                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 8),

                    _description(
                      'An IoT-based fish processing '
                      'monitoring and control application '
                      'designed to help operators monitor '
                      'chamber temperature, fish weight, '
                      'weight loss, processing duration, '
                      'Fan and Exhaust operation, and '
                      'process history.',
                    ),

                    const SizedBox(height: 14),

                    _settingRow('Application Type', 'IoT Processing System'),

                    _settingRow('Mobile Framework', 'Flutter'),

                    _settingRow('Cloud Database', 'Supabase'),

                    _settingRow(
                      'Hardware Controller',

                      'ESP32 Master and Slave',
                    ),

                    _settingRow('Temperature Sensor', 'MAX6675'),

                    _settingRow('Weight Sensor', 'HX711 Load Cell'),

                    _settingRow('Temperature Controller', 'C100FK02'),

                    _settingRow('Ventilation', 'Fan and Exhaust'),

                    _settingRow('Communication', 'Wi-Fi / HTTP API'),

                    _settingRow('Controller Communication', 'UART Serial'),
                  ],
                ),
              ),

              //================================================
              // APPLICATION STATUS
              //================================================
              _controlCard(
                title: 'Application Status',

                child: Column(
                  children: [
                    _statusItem(
                      icon: Icons.check_circle,

                      title: 'Application',

                      status: 'Running',

                      isActive: true,
                    ),

                    _statusItem(
                      icon: Icons.memory,

                      title: 'Machine',

                      status: _machineStatus,

                      isActive: machine.esp32Connected && !machine.heaterFault,
                    ),

                    _statusItem(
                      icon: Icons.cloud_done,

                      title: 'Supabase Database',

                      status: _databaseStatus,

                      isActive: _supabaseConnected && !_checkingSupabase,
                    ),

                    _statusItem(
                      icon: Icons.thermostat,

                      title: 'MAX6675 Temperature Sensor',

                      status: _temperatureStatus,

                      isActive: _temperatureAvailable,
                    ),

                    _statusItem(
                      icon: Icons.scale,

                      title: 'HX711 Weight Sensor',

                      status: _weightStatus,

                      isActive: _weightAvailable,
                    ),

                    _statusItem(
                      icon: Icons.memory,

                      title: 'ESP32',

                      status: _esp32Status,

                      isActive: machine.esp32Connected,
                    ),

                    _statusItem(
                      icon: Icons.history,

                      title: 'Process History',

                      status: _checkingSupabase
                          ? 'Checking...'
                          : _supabaseConnected
                          ? 'Database available'
                          : 'Database unavailable',

                      isActive: _supabaseConnected && !_checkingSupabase,
                    ),
                  ],
                ),
              ),

              //================================================
              // ACCOUNT AND LOGOUT
              //================================================
              _controlCard(
                title: 'Account',

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    _settingRow(
                      'Vendor Name',

                      _loadingVendorName ? 'Loading...' : _vendorName,
                    ),

                    _settingRow('Logged-in Account', userEmail),

                    const SizedBox(height: 4),

                    _description(
                      machine.machineRunning
                          ? 'Logout is disabled while the '
                                'machine is running or cooling down.'
                          : !machine.esp32Connected
                          ? 'Reconnect to the ESP32 to confirm '
                                'the machine is stopped '
                                'before logging out.'
                          : 'You can logout when the '
                                'machine is idle.',
                    ),

                    const SizedBox(height: 14),

                    SizedBox(
                      width: double.infinity,

                      child: ElevatedButton.icon(
                        onPressed:
                            machine.machineRunning || !machine.esp32Connected
                            ? null
                            : () => _logout(context),

                        icon: const Icon(Icons.logout),

                        label: const Text('LOGOUT'),

                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  //============================================================
  // DESCRIPTION
  //============================================================

  Widget _description(String text) {
    return Text(
      text,

      style: TextStyle(
        color: Theme.of(context).textTheme.bodyMedium?.color
            ?.withValues(alpha: 0.65),

        height: 1.5,
      ),
    );
  }

  //============================================================
  // CONTROL CARD
  //============================================================

  Widget _controlCard({required String title, required Widget child}) {
    return Container(
      width: double.infinity,

      margin: const EdgeInsets.only(bottom: 14),

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,

        borderRadius: BorderRadius.circular(16),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),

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

            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          child,
        ],
      ),
    );
  }

  //============================================================
  // SETTING ROW
  //============================================================

  Widget _settingRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Expanded(
            child: Text(
              title,

              style: TextStyle(
                color: Theme.of(context).textTheme.bodyMedium?.color
                    ?.withValues(alpha: 0.65),
              ),
            ),
          ),

          const SizedBox(width: 12),

          Flexible(
            child: Text(
              value,

              textAlign: TextAlign.right,

              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // GUIDE STEP
  //============================================================

  Widget _guideStep({
    required String number,

    required String title,

    required String description,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Container(
            width: 32,

            height: 32,

            alignment: Alignment.center,

            decoration: BoxDecoration(
              color: const Color(0xFF0F766E),

              borderRadius: BorderRadius.circular(16),
            ),

            child: Text(
              number,

              style: const TextStyle(
                color: Colors.white,

                fontWeight: FontWeight.bold,
              ),
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  title,

                  style: const TextStyle(
                    fontWeight: FontWeight.bold,

                    fontSize: 15,
                  ),
                ),

                const SizedBox(height: 4),

                _description(description),
              ],
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // SAFETY ITEM
  //============================================================

  Widget _safetyItem({
    required IconData icon,

    required String title,

    required String description,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Icon(icon, color: const Color(0xFF0F766E), size: 28),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  title,

                  style: const TextStyle(
                    fontWeight: FontWeight.bold,

                    fontSize: 15,
                  ),
                ),

                const SizedBox(height: 4),

                _description(description),
              ],
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // TROUBLESHOOTING ITEM
  //============================================================

  Widget _troubleshootingItem({
    required IconData icon,

    required String problem,

    required String solution,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Icon(icon, color: const Color(0xFF0F766E), size: 28),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  problem,

                  style: const TextStyle(
                    fontWeight: FontWeight.bold,

                    fontSize: 15,
                  ),
                ),

                const SizedBox(height: 5),

                _description(solution),
              ],
            ),
          ),
        ],
      ),
    );
  }

  //============================================================
  // STATUS ITEM
  //============================================================

  Widget _statusItem({
    required IconData icon,

    required String title,

    required String status,

    required bool isActive,
  }) {
    Color statusColor = isActive ? const Color(0xFF0F766E) : Colors.grey;

    switch (status.toLowerCase()) {
      case 'fault':
      case 'heater fault':
      case 'sensor error':
      case 'disconnected':
      case 'offline':
      case 'database unavailable':
        statusColor = Colors.red;
        break;

      case 'unstable':
      case 'taring...':
      case 'checking...':
      case 'unknown':
      case 'status unknown':
      case 'safety cooling':
        statusColor = Colors.orange;
        break;

      case 'connected':
      case 'stable reading':
      case 'data received':
      case 'on':
      case 'active':
        statusColor = Colors.green;
        break;

      case 'off':
      case 'idle':
      case 'no data':
      case 'standby':
        statusColor = Colors.grey;
        break;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),

      child: Row(
        children: [
          Icon(icon, size: 27, color: statusColor),

          const SizedBox(width: 12),

          Expanded(
            child: Text(
              title,

              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),

          const SizedBox(width: 8),

          Flexible(
            child: Text(
              status,

              textAlign: TextAlign.right,

              style: TextStyle(fontWeight: FontWeight.bold, color: statusColor),
            ),
          ),
        ],
      ),
    );
  }
}
