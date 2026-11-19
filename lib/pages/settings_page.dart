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

  @override
  void dispose() {
    _supabaseTimer?.cancel();
    super.dispose();
  }

  // ==============================================================
  // LOAD VENDOR PROFILE
  // ==============================================================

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

  // ==============================================================
  // CHECK SUPABASE CONNECTION
  // ==============================================================

  Future<void> _checkSupabaseConnection() async {
    if (_checkingSupabase) return;

    if (!mounted) return;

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

  // ==============================================================
  // LOGOUT
  // ==============================================================

  Future<void> _logout(BuildContext context) async {
    if (machine.machineRunning) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cannot logout while the machine is running or cooling down.',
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
            'Are you sure you want to logout from this account?',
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

    if (shouldLogout != true) return;

    if (!context.mounted) return;

    // Recheck machine state before signing out.
    if (machine.machineRunning) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Logout is disabled while the machine is running.'),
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

  // ==============================================================
  // STATUS TEXT HELPERS
  // ==============================================================

  String get _esp32Status {
    return machine.esp32Connected ? 'Connected' : 'Disconnected';
  }

  String get _temperatureStatus {
    return machine.hasActualTemperature ? 'Data received' : 'No data';
  }

  String get _weightStatus {
    return machine.hasActualWeight ? 'Data received' : 'No data';
  }

  String get _moistureStatus {
    return machine.hasActualChamberMoisture ? 'Data received' : 'No data';
  }

  String get _machineStatus {
    if (machine.safetyCoolingActive) {
      return 'Safety Cooling';
    }

    if (machine.machineRunning) {
      return 'Running';
    }

    return 'Idle';
  }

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

  // ==============================================================
  // BUILD
  // ==============================================================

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
              const Text(
                'Settings',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 5),

              _description(
                'Machine configuration, safety information, and system details.',
              ),

              const SizedBox(height: 20),

              // ====================================================
              // APPEARANCE
              // ====================================================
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

              // ====================================================
              // USER INFORMATION
              // ====================================================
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

              // ====================================================
              // MACHINE SETUP
              // ====================================================
              _controlCard(
                title: 'Machine Setup',
                child: Column(
                  children: [
                    _settingRow('Machine Status', _machineStatus),
                    _settingRow('Processing Mode', machine.machineMode),
                    _settingRow('Process Stage', machine.stageDescription),
                    _settingRow(
                      'Target Temperature',
                      '${machine.targetTemperature.toStringAsFixed(0)}°C',
                    ),
                    _settingRow(
                      'Current Temperature',
                      machine.hasActualTemperature
                          ? '${machine.currentTemperature?.toStringAsFixed(1) ?? '--'}°C'
                          : 'No data',
                    ),
                    _settingRow(
                      'Process Duration',
                      machine.formattedProcessDuration,
                    ),
                    _settingRow(
                      'Initial Weight',
                      '${machine.initialWeight.toStringAsFixed(2)} kg',
                    ),
                  ],
                ),
              ),

              // ====================================================
              // RESET SETTINGS
              // ====================================================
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

              // ====================================================
              // CONNECTION AND SENSOR STATUS
              // ====================================================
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
                      status: _checkingSupabase
                          ? 'Checking...'
                          : _supabaseConnected
                          ? 'Connected'
                          : 'Disconnected',
                      isActive: _supabaseConnected,
                    ),

                    _statusItem(
                      icon: Icons.thermostat,
                      title: 'Temperature Sensor',
                      status: _temperatureStatus,
                      isActive: machine.hasActualTemperature,
                    ),

                    _statusItem(
                      icon: Icons.scale,
                      title: 'Weight Sensor',
                      status: _weightStatus,
                      isActive: machine.hasActualWeight,
                    ),

                    _statusItem(
                      icon: Icons.water_drop,
                      title: 'Chamber Moisture Sensor',
                      status: _moistureStatus,
                      isActive: machine.hasActualChamberMoisture,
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
                      'Sensor status is based on the readings reported by the ESP32. '
                      'Data received does not guarantee that the sensor is currently updating.',
                    ),
                  ],
                ),
              ),

              // ====================================================
              // GUIDE FOR USE
              // ====================================================
              _controlCard(
                title: 'Guide for Use',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _guideStep(
                      number: '1',
                      title: 'Prepare the Fish',
                      description: 'Place the prepared tinapa fish inside the processing machine.',
                    ),
                    _guideStep(
                      number: '2',
                      title: 'Set the Temperature',
                      description: 'Set the desired target temperature for the processing cycle.',
                    ),
                    _guideStep(
                      number: '3',
                      title: 'Set the Processing Duration',
                      description:
                          'Enter the desired processing duration in minutes.',
                    ),
                    _guideStep(
                      number: '4',
                      title: 'Set the Initial Weight',
                      description: 'Enter the initial weight of the fish before processing.',
                    ),
                    _guideStep(
                      number: '5',
                      title: 'Select Processing Mode',
                      description: 'Choose the appropriate processing mode for the fish.',
                    ),
                    _guideStep(
                      number: '6',
                      title: 'Start the Process',
                      description:
                          'Press START PROCESS to begin the processing cycle.',
                    ),
                    _guideStep(
                      number: '7',
                      title: 'Monitor the Process',
                      description: 'Monitor temperature, weight, progress, and machine status while processing.',
                    ),
                    _guideStep(
                      number: '8',
                      title: 'Complete or Stop the Process',
                      description: 'The process will finish automatically, or you may press STOP PROCESS when necessary.',
                    ),
                    _guideStep(
                      number: '9',
                      title: 'Check Process History',
                      description: 'Open History to review completed or stopped processing records and sensor data.',
                    ),
                  ],
                ),
              ),

              // ====================================================
              // SAFETY PROTOCOLS
              // ====================================================
              _controlCard(
                title: 'Safety Protocols',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _safetyItem(
                      icon: Icons.warning_amber_rounded,
                      title: 'Before Operation',
                      description: 'Make sure the machine is clean, properly assembled, and ready for operation before starting the process.',
                    ),
                    _safetyItem(
                      icon: Icons.thermostat,
                      title: 'Temperature Safety',
                      description: 'Do not touch hot surfaces or components during processing. Allow the machine to cool before cleaning or maintenance.',
                    ),
                    _safetyItem(
                      icon: Icons.power,
                      title: 'Electrical Safety',
                      description: 'Keep electrical components and connections away from water. Do not operate the machine if the power cable or electrical components are damaged.',
                    ),
                    _safetyItem(
                      icon: Icons.directions_run,
                      title: 'During Operation',
                      description: 'Do not open, modify, or interfere with the machine while it is running unless it is necessary for safe operation.',
                    ),
                    _safetyItem(
                      icon: Icons.stop_circle_outlined,
                      title: 'Emergency Stop',
                      description: 'Stop the process immediately if an unsafe condition, abnormal noise, overheating, or unexpected machine behavior occurs.',
                    ),
                    _safetyItem(
                      icon: Icons.cleaning_services,
                      title: 'After Operation',
                      description: 'Wait until the machine has safely stopped and cooled down before cleaning, handling the processed fish, or performing maintenance.',
                    ),
                    _safetyItem(
                      icon: Icons.health_and_safety,
                      title: 'General Safety',
                      description: 'Follow proper food-handling practices and keep the processing area clean and free from hazards.',
                    ),
                  ],
                ),
              ),

              // ====================================================
              // TROUBLESHOOTING
              // ====================================================
              _controlCard(
                title: 'Troubleshooting Guide',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _troubleshootingItem(
                      icon: Icons.thermostat,
                      problem: 'Temperature sensor is not updating',
                      solution: 'Check the sensor status and make sure the temperature sensor is properly connected. Check the ESP32 sensor readings.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.scale,
                      problem: 'Weight sensor is not updating',
                      solution: 'Check that the fish container is properly placed on the weighing area. Make sure the weight sensor is not obstructed.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.bluetooth_disabled,
                      problem: 'ESP32 is not connected',
                      solution: 'Check the ESP32 power supply, Wi-Fi connection, IP address, and API token.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.cloud_off,
                      problem: 'Supabase database is disconnected',
                      solution: 'Check the internet connection, Supabase project configuration, authentication session, and database access policies.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.play_disabled,
                      problem: 'Process will not start',
                      solution: 'Check the target temperature, processing duration, initial weight, and processing mode. Make sure the machine is not already running.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.stop_circle,
                      problem: 'Process stops unexpectedly',
                      solution: 'Check the machine status and look for possible safety or system conditions. Restart the process only after confirming that the machine is safe to operate.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.show_chart,
                      problem: 'Sensor data is not updating',
                      solution: 'Check the machine status and sensor connection. If the problem continues, check the ESP32 connection and database connection.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.history,
                      problem: 'History records are not loading',
                      solution: 'Check the internet connection, Supabase database connection, and authenticated user session.',
                    ),
                    _troubleshootingItem(
                      icon: Icons.notifications_off,
                      problem: 'Notification is not appearing',
                      solution: 'Make sure notifications are enabled for the application. Check the device notification settings.',
                    ),
                  ],
                ),
              ),

              // ====================================================
              // SYSTEM STATUS
              // ====================================================
              _controlCard(
                title: 'System Status',
                child: Column(
                  children: [
                    _statusItem(
                      icon: Icons.memory,
                      title: 'Machine Controller',
                      status: machine.machineRunning ? 'Active' : 'Standby',
                      isActive: machine.esp32Connected,
                    ),
                    _statusItem(
                      icon: Icons.thermostat,
                      title: 'Temperature Monitoring',
                      status: _temperatureStatus,
                      isActive: machine.hasActualTemperature,
                    ),
                    _statusItem(
                      icon: Icons.scale,
                      title: 'Weight Monitoring',
                      status: _weightStatus,
                      isActive: machine.hasActualWeight,
                    ),
                    _statusItem(
                      icon: Icons.water_drop,
                      title: 'Chamber Moisture',
                      status: _moistureStatus,
                      isActive: machine.hasActualChamberMoisture,
                    ),
                    _statusItem(
                      icon: Icons.cloud_done,
                      title: 'Supabase Database',
                      status: _checkingSupabase
                          ? 'Checking...'
                          : _supabaseConnected
                          ? 'Connected'
                          : 'Disconnected',
                      isActive: _supabaseConnected,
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

              // ====================================================
              // ABOUT THE SYSTEM
              // ====================================================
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
                      'An IoT-based fish processing monitoring and control application designed to help operators manage processing temperature, duration, weight, machine status, and process history.',
                    ),
                    const SizedBox(height: 14),
                    _settingRow('Application Type', 'IoT Processing System'),
                    _settingRow('Mobile Framework', 'Flutter'),
                    _settingRow('Cloud Database', 'Supabase'),
                    _settingRow('Hardware Controller', 'ESP32'),
                    _settingRow('Communication', 'Wi-Fi / HTTP API'),
                  ],
                ),
              ),

              // ====================================================
              // APPLICATION STATUS
              // ====================================================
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
                      isActive:
                          machine.machineRunning || machine.esp32Connected,
                    ),
                    _statusItem(
                      icon: Icons.cloud_done,
                      title: 'Supabase Database',
                      status: _checkingSupabase
                          ? 'Checking...'
                          : _supabaseConnected
                          ? 'Connected'
                          : 'Disconnected',
                      isActive: _supabaseConnected,
                    ),
                    _statusItem(
                      icon: Icons.thermostat,
                      title: 'Temperature Sensor',
                      status: _temperatureStatus,
                      isActive: machine.hasActualTemperature,
                    ),
                    _statusItem(
                      icon: Icons.scale,
                      title: 'Weight Sensor',
                      status: _weightStatus,
                      isActive: machine.hasActualWeight,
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
                      status: _supabaseConnected
                          ? 'Database available'
                          : 'Database unavailable',
                      isActive: _supabaseConnected,
                    ),
                  ],
                ),
              ),

              // ====================================================
              // ACCOUNT / LOGOUT
              // ====================================================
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
                          ? 'Logout is disabled while the machine is running or cooling down.'
                          : 'You can safely logout when the machine is idle.',
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: machine.machineRunning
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

  // ==============================================================
  // DESCRIPTION
  // ==============================================================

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

  // ==============================================================
  // CONTROL CARD
  // ==============================================================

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

  // ==============================================================
  // SETTING ROW
  // ==============================================================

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

  // ==============================================================
  // GUIDE STEP
  // ==============================================================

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

  // ==============================================================
  // SAFETY ITEM
  // ==============================================================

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

  // ==============================================================
  // TROUBLESHOOTING ITEM
  // ==============================================================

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

  // ==============================================================
  // STATUS ITEM
  // ==============================================================

  Widget _statusItem({
    required IconData icon,
    required String title,
    required String status,
    required bool isActive,
  }) {
    final statusColor = isActive ? const Color(0xFF0F766E) : Colors.grey;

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
