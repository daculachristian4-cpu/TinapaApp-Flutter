import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import 'services/machine_state.dart';
import 'services/admin_access.dart';
import 'pages/history_page.dart';
import 'services/notification_service.dart';
import 'pages/settings_page.dart';
import 'pages/machine_control_page.dart';
import 'pages/monitoring_page.dart';
import 'pages/login_page.dart';

// ============================================================
// APP STARTUP
// ============================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await dotenv.load(fileName: '.env');

    final supabaseUrl = dotenv.env['SUPABASE_URL'];

    final supabaseKey = dotenv.env['SUPABASE_PUBLISHABLE_KEY'];

    if (supabaseUrl == null || supabaseUrl.isEmpty) {
      throw Exception('SUPABASE_URL is missing in .env');
    }

    if (supabaseKey == null || supabaseKey.isEmpty) {
      throw Exception('SUPABASE_PUBLISHABLE_KEY is missing in .env');
    }

    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);

    // Notification initialization should not prevent
    // the app from opening.

    try {
      await NotificationService.instance.init();
    } catch (e) {
      debugPrint('NOTIFICATION INITIALIZATION ERROR: $e');
    }

    runApp(const TinapaApp());
  } catch (e, stackTrace) {
    debugPrint('APP STARTUP ERROR: $e');

    debugPrintStack(stackTrace: stackTrace);

    runApp(_StartupErrorApp(errorMessage: e.toString()));
  }
}

// ============================================================
// STARTUP ERROR SCREEN
// ============================================================

class _StartupErrorApp extends StatelessWidget {
  final String errorMessage;

  const _StartupErrorApp({required this.errorMessage});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,

      home: Scaffold(
        backgroundColor: const Color(0xFFF4F7F6),

        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),

            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,

              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 65),

                const SizedBox(height: 20),

                const Text(
                  'TINAPA APP STARTUP ERROR',
                  textAlign: TextAlign.center,

                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                    color: Colors.red,
                  ),
                ),

                const SizedBox(height: 12),

                const Text(
                  'The application could not initialize. '
                  'Please check your configuration.',
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 20),

                Container(
                  width: double.infinity,

                  padding: const EdgeInsets.all(14),

                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),

                  child: SelectableText(
                    errorMessage,

                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ),

                const SizedBox(height: 20),

                ElevatedButton.icon(
                  onPressed: () {
                    SystemNavigator.pop();
                  },

                  icon: const Icon(Icons.close),

                  label: const Text('Close Application'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// APP
// ============================================================

class TinapaApp extends StatefulWidget {
  const TinapaApp({super.key});

  @override
  State<TinapaApp> createState() => _TinapaAppState();
}

class _TinapaAppState extends State<TinapaApp> {
  bool isDarkMode = false;

  void _changeTheme(bool value) {
    if (isDarkMode == value) return;

    setState(() {
      isDarkMode = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,

      title: 'TINAPA IoT Machine',

      themeMode: isDarkMode ? ThemeMode.dark : ThemeMode.light,

      // ======================================================
      // LIGHT THEME
      // ======================================================
      theme: ThemeData(
        useMaterial3: true,

        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),

          brightness: Brightness.light,
        ),

        scaffoldBackgroundColor: const Color(0xFFF4F7F6),

        cardColor: Colors.white,

        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0F766E),

          foregroundColor: Colors.white,
        ),
      ),

      // ======================================================
      // DARK THEME
      // ======================================================
      darkTheme: ThemeData(
        useMaterial3: true,

        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),

          brightness: Brightness.dark,
        ),

        scaffoldBackgroundColor: const Color(0xFF121212),

        cardColor: const Color(0xFF1E1E1E),

        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0F766E),

          foregroundColor: Colors.white,
        ),
      ),

      home: _AuthGate(isDarkMode: isDarkMode, onThemeChanged: _changeTheme),
    );
  }
}


class _AuthGate extends StatelessWidget {
  final bool isDarkMode;
  final ValueChanged<bool> onThemeChanged;

  const _AuthGate({
    required this.isDarkMode,
    required this.onThemeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final supabase = Supabase.instance.client;

    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,

      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _TinapaLoadingScreen();
        }

        final session = supabase.auth.currentSession;

        final user = session?.user;

        if (session != null && isAuthorizedAdmin(user)) {
          return DashboardPage(
            isDarkMode: isDarkMode,
            onThemeChanged: onThemeChanged,
          );
        }

        return LoginPage(
          isDarkMode: isDarkMode,
          onThemeChanged: onThemeChanged,
        );
      },
    );
  }
}


// ============================================================
// DASHBOARD PAGE
// ============================================================

class DashboardPage extends StatefulWidget {
  final bool isDarkMode;

  final ValueChanged<bool> onThemeChanged;

  const DashboardPage({
    super.key,

    required this.isDarkMode,

    required this.onThemeChanged,
  });

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final MachineState machine = MachineState();

  int selectedPage = 0;

  bool isLoading = true;

  bool _exitDialogOpen = false;

  bool _supabaseConnected = false;

  final Connectivity _connectivity = Connectivity();

  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  ConnectivityResult _connectionType = ConnectivityResult.none;

  
  // ==========================================================
  // INITIALIZATION
  // ==========================================================

  @override
  void initState() {
    super.initState();

    machine.addListener(_refresh);

    _initConnectivity();

    _checkSupabaseConnection();

    _loadApp();
  }

  // ==========================================================
  // LOAD VENDOR PROFILE AND CHECK DATABASE CONNECTION
  // ==========================================================

 
  // ==========================================================
  // CHECK SUPABASE DATABASE CONNECTION
  // ==========================================================

  Future<void> _checkSupabaseConnection() async {
    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;

      if (!isAuthorizedAdmin(user)) {
        if (!mounted) return;

        setState(() {
          _supabaseConnected = false;
        });

        return;
      }

      await supabase
          .from('processes')
          .select('id')
          .eq('user_id', user!.id)
          .limit(1);

      if (!mounted) return;

      setState(() {
        _supabaseConnected = true;
      });
    } catch (e) {
      debugPrint('SUPABASE CONNECTION ERROR: $e');

      if (!mounted) return;

      setState(() {
        _supabaseConnected = false;
      });
    }
  }

  // ==========================================================
  // CONNECTIVITY
  // ==========================================================

  Future<void> _initConnectivity() async {
    try {
      final results = await _connectivity.checkConnectivity();

      if (!mounted) return;

      setState(() {
        _connectionType = _getConnectionType(results);
      });

      _connectivitySubscription = _connectivity.onConnectivityChanged.listen((
        results,
      ) {
        if (!mounted) return;

        setState(() {
          _connectionType = _getConnectionType(results);
        });
      });
    } catch (e) {
      debugPrint('CONNECTIVITY ERROR: $e');
    }
  }

  // ==========================================================
  // GET CONNECTION TYPE
  // ==========================================================

  ConnectivityResult _getConnectionType(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi)) {
      return ConnectivityResult.wifi;
    }

    if (results.contains(ConnectivityResult.mobile)) {
      return ConnectivityResult.mobile;
    }

    if (results.contains(ConnectivityResult.ethernet)) {
      return ConnectivityResult.ethernet;
    }

    if (results.contains(ConnectivityResult.satellite)) {
      return ConnectivityResult.satellite;
    }

    if (results.contains(ConnectivityResult.bluetooth)) {
      return ConnectivityResult.bluetooth;
    }

    if (results.contains(ConnectivityResult.vpn)) {
      return ConnectivityResult.vpn;
    }

    if (results.contains(ConnectivityResult.other)) {
      return ConnectivityResult.other;
    }

    return ConnectivityResult.none;
  }

  // ==========================================================
  // CONNECTION STATUS TEXT
  // ==========================================================

  String get _connectionStatus {
    switch (_connectionType) {
      case ConnectivityResult.wifi:
        return 'Connected — Wi-Fi';

      case ConnectivityResult.mobile:
        return 'Connected — Mobile Data';

      case ConnectivityResult.ethernet:
        return 'Connected — Ethernet';

      case ConnectivityResult.bluetooth:
        return 'Connected — Bluetooth';

      case ConnectivityResult.vpn:
        return 'Connected — VPN';

      case ConnectivityResult.other:
        return 'Connected — Other Network';

      case ConnectivityResult.satellite:
        return 'Connected — Satellite';

      case ConnectivityResult.none:
        return 'Disconnected';
    }
  }

  // ==========================================================
  // CONNECTION COLOR
  // ==========================================================

  Color get _connectionColor {
    switch (_connectionType) {
      case ConnectivityResult.wifi:
      case ConnectivityResult.ethernet:
      case ConnectivityResult.satellite:
        return Colors.green;

      case ConnectivityResult.mobile:
      case ConnectivityResult.bluetooth:
        return Colors.blue;

      case ConnectivityResult.vpn:
      case ConnectivityResult.other:
        return Colors.green;

      case ConnectivityResult.none:
        return Colors.red;
    }
  }

  // ==========================================================
  // CONNECTION ICON
  // ==========================================================

  IconData get _connectionIcon {
    switch (_connectionType) {
      case ConnectivityResult.wifi:
        return Icons.wifi;

      case ConnectivityResult.mobile:
        return Icons.signal_cellular_alt;

      case ConnectivityResult.ethernet:
        return Icons.settings_ethernet;

      case ConnectivityResult.bluetooth:
        return Icons.bluetooth;

      case ConnectivityResult.vpn:
        return Icons.vpn_lock;

      case ConnectivityResult.other:
        return Icons.public;

      case ConnectivityResult.satellite:
        return Icons.satellite_alt;

      case ConnectivityResult.none:
        return Icons.wifi_off;
    }
  }

  // ==========================================================
  // LOAD APP
  // ==========================================================

  Future<void> _loadApp() async {
    try {
      await machine.loadHistory();
    } catch (e) {
      debugPrint('LOAD HISTORY ERROR: $e');
    }

    if (!mounted) return;

    setState(() {
      isLoading = false;
    });
  }

  // ==========================================================
  // REFRESH DASHBOARD
  // ==========================================================

  void _refresh() {
    if (!mounted) return;

    setState(() {});
  }

  // ==========================================================
  // RESET SETTINGS
  // ==========================================================

  void _resetSettings() {
    if (machine.poweredOrBusy) {
      return;
    }

    machine.resetSettings();

    setState(() {});
  }

  // ==========================================================
  // DISPOSE
  // ==========================================================

  @override
  void dispose() {
    _connectivitySubscription?.cancel();

    machine.removeListener(_refresh);

    machine.dispose();

    super.dispose();
  }

  // ==========================================================
  // BACK BUTTON NAVIGATION
  // ==========================================================

  Future<void> _handleBackNavigation() async {
    if (selectedPage != 0) {
      setState(() {
        selectedPage = 0;
      });

      return;
    }

    if (_exitDialogOpen) return;

    _exitDialogOpen = true;

    final shouldExit = await showDialog<bool>(
      context: context,

      barrierDismissible: false,

      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Are you sure you want to exit?'),

          content: Text(
            machine.poweredOrBusy || !machine.esp32Connected
                ? 'The machine is still running or its state is unknown. '
                      'Stop the process safely before '
                      'closing the application.'
                : 'Do you really want to close the '
                      'TINAPA IoT Application?',
          ),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },

              child: const Text('No'),
            ),

            ElevatedButton(
              onPressed: machine.poweredOrBusy || !machine.esp32Connected
                  ? null
                  : () {
                      Navigator.pop(dialogContext, true);
                    },

              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,

                foregroundColor: Colors.white,
              ),

              child: const Text('Yes'),
            ),
          ],
        );
      },
    );

    _exitDialogOpen = false;

    if (!mounted) return;

    if (shouldExit == true && !machine.poweredOrBusy && machine.esp32Connected) {
      SystemNavigator.pop();
    }
  }

  // ==========================================================
  // PAGE SELECTION
  // ==========================================================

  void _selectPage(int index) {
    setState(() {
      selectedPage = index;
    });

    Navigator.of(context).pop();
  }

  // ==========================================================
  // BUILD
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const _TinapaLoadingScreen();
    }

    return PopScope<Object?>(
      canPop: false,

      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;

        _handleBackNavigation();
      },

      child: Scaffold(
        // ====================================================
        // APP BAR
        // ====================================================

        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              const Text(
                'TINAPA',

                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
              ),

              Text(
                'IoT Processing Machine',

                style: TextStyle(
                  fontSize: 12,

                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ),

        // ====================================================
        // NAVIGATION DRAWER
        // ====================================================
        drawer: _buildDrawer(),

        // ====================================================
        // APPLICATION PAGES
        // ====================================================
        body: SafeArea(
          child: IndexedStack(
            index: selectedPage,

            children: [
              _buildDashboard(),

              MachineControlPage(
                machine: machine,

                onProcessStarted: () {
                  setState(() {
                    selectedPage = 0;
                  });
                },
              ),

              MonitoringPage(machine: machine),

              HistoryPage(machine: machine),

              SettingsPage(
                machine: machine,

                onResetSettings: _resetSettings,

                isDarkMode: widget.isDarkMode,

                onThemeChanged: widget.onThemeChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================================
  // DRAWER
  // ==========================================================

  Widget _buildDrawer() {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,

        children: [
          DrawerHeader(
            decoration: const BoxDecoration(color: Color(0xFF0F766E)),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                const Icon(
                  Icons.settings_input_component,

                  color: Colors.white,

                  size: 45,
                ),

                const SizedBox(height: 10),

                const Text(
                  'TINAPA',

                  style: TextStyle(
                    color: Colors.white,

                    fontSize: 24,

                    fontWeight: FontWeight.bold,
                  ),
                ),

                Text(
                  'Smart Processing System',

                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
                ),
              ],
            ),
          ),

          _drawerItem(icon: Icons.dashboard, title: 'Dashboard', index: 0),

          _drawerItem(icon: Icons.tune, title: 'Machine Control', index: 1),

          _drawerItem(icon: Icons.monitor_heart, title: 'Monitoring', index: 2),

          _drawerItem(icon: Icons.history, title: 'Process History', index: 3),

          _drawerItem(icon: Icons.settings, title: 'Settings', index: 4),
        ],
      ),
    );
  }

  // ==========================================================
  // DRAWER ITEM
  // ==========================================================

  Widget _drawerItem({
    required IconData icon,

    required String title,

    required int index,
  }) {
    return Material(
      color: Colors.transparent,

      borderRadius: BorderRadius.circular(12),

      clipBehavior: Clip.antiAlias,

      child: ListTile(
        leading: Icon(icon),

        title: Text(title),

        selected: selectedPage == index,

        selectedColor: const Color(0xFF0F766E),

        onTap: () => _selectPage(index),
      ),
    );
  }

  // ==========================================================
  // CHAMBER TEMPERATURE DISPLAY
  // ==========================================================

  String get _temperatureDisplay {
    if (!machine.esp32Connected) {
      return 'Disconnected';
    }

    if (!machine.hasActualTemperature || machine.currentTemperature == null) {
      return 'No data';
    }

    return '${machine.currentTemperature!.toStringAsFixed(2)}°C';
  }

  // ==========================================================
  // FISH WEIGHT DISPLAY
  // ==========================================================

  String get _fishWeightDisplay {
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

    // MachineState stores kilograms internally.
    // Convert to grams for the dashboard display.

    final weightGrams = machine.currentWeight! * 1000.0;

    return '${weightGrams.toStringAsFixed(2)} g';
  }

  // ==========================================================
  // RELAY STATUS DISPLAY
  // ==========================================================

  String _relayStatus(bool running) {
    if (!machine.esp32Connected) {
      return 'Unknown';
    }

    return running ? 'ON' : 'OFF';
  }

  // ==========================================================
  // MAIN DASHBOARD
  // ==========================================================

  Widget _buildDashboard() {
    final user = Supabase.instance.client.auth.currentUser;

    final userEmail = user?.email ?? 'No logged-in user';

    final hasWeightLoss = machine.hasWeightLossData;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          // ==================================================
          // DASHBOARD TITLE
          // ==================================================

          const Text(
            'Dashboard',

            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 5),

          Text(
            'Overview of the Tinapa IoT Processing Machine.',

            style: TextStyle(
              color: Theme.of(context).textTheme.bodyMedium?.color
                  ?.withValues(alpha: 0.65),
            ),
          ),

          const SizedBox(height: 20),

          // ==================================================
          // NETWORK CONNECTION STATUS
          // ==================================================
          _networkStatusCard(),

          const SizedBox(height: 14),

          // ==================================================
          // USER INFORMATION
          // ==================================================
          _userInformationCard(userEmail: userEmail),

          const SizedBox(height: 14),

          // ==================================================
          // MACHINE CONDITION
          // ==================================================
          _machineConditionCard(),

          const SizedBox(height: 18),

          // ==================================================
          // SENSOR MONITORING
          // ==================================================
          const Text(
            'Sensor Monitoring',

            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          // ==================================================
          // CHAMBER TEMPERATURE AND FISH WEIGHT
          // ==================================================
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.thermostat,

                  title: 'Chamber Temperature',

                  value: _temperatureDisplay,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.scale,

                  title: 'Fish Weight',

                  value: _fishWeightDisplay,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // ==================================================
          // COMPONENT STATUS
          // ==================================================
          const Text(
            'Component Status',

            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          // ==================================================
          // FAN AND EXHAUST
          // ==================================================
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.air,

                  title: 'Fan',

                  value: _relayStatus(machine.fanOn),
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.wind_power,

                  title: 'Exhaust',

                  value: _relayStatus(machine.exhaustRunning),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // ==================================================
          // MACHINE AND HEATER STATUS
          // ==================================================
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.precision_manufacturing,

                  title: 'Machine',

                  value: !machine.esp32Connected
                      ? 'Unknown'
                      : machine.machineRunning
                      ? 'RUNNING'
                      : 'STOPPED',
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.local_fire_department,

                  title: 'Heater',

                  value: machine.heaterFault
                      ? 'FAULT'
                      : _relayStatus(machine.heaterOn),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // ==================================================
          // PROCESS INFORMATION
          // ==================================================
          const Text(
            'Process Information',

            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          // ==================================================
          // ELAPSED TIME AND DRYING TIMER
          // ==================================================
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.timer,

                  title: 'Elapsed Time',

                  value: machine.formattedTime,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.hourglass_bottom,

                  title: 'Drying Timer',

                  value: machine.isManualMode
                      ? 'Manual'
                      : machine.formattedHeaterInterval,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // ==================================================
          // MACHINE MODE AND COOLING
          // ==================================================
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.tune,

                  title: 'Mode',

                  value: machine.machineMode,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.ac_unit,

                  title: 'Cooling',

                  value: _coolingStatus,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // ==================================================
          // WEIGHT LOSS MONITORING
          // ==================================================
          const Text(
            'Weight Loss Monitoring',

            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          _weightLossDashboardCard(hasWeightLoss: hasWeightLoss),

          const SizedBox(height: 25),

          // ==================================================
          // QUICK CONTROLS
          // ==================================================
          const Text(
            'Quick Controls',

            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              // ==============================================
              // START BUTTON
              // ==============================================

              Expanded(
                child: ElevatedButton.icon(
                  onPressed:
                      machine.machineRunning ||
                          !machine.esp32Connected ||
                          machine.heaterFault
                      ? null
                      : () {
                          setState(() {
                            selectedPage = 1;
                          });
                        },

                  icon: const Icon(Icons.play_arrow),

                  label: const Text('START'),

                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,

                    foregroundColor: Colors.white,

                    padding: const EdgeInsets.symmetric(vertical: 14),

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 12),

              // ==============================================
              // STOP BUTTON
              // ==============================================
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: machine.machineRunning || machine.preparing
                      ? () {
                          setState(() {
                            selectedPage = 1;
                          });
                        }
                      : null,

                  icon: const Icon(Icons.stop),

                  label: const Text('STOP'),

                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,

                    foregroundColor: Colors.white,

                    padding: const EdgeInsets.symmetric(vertical: 14),

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ==========================================================
  // COOLING STATUS
  // ==========================================================

  String get _coolingStatus {
    if (!machine.esp32Connected) {
      return 'Unknown';
    }

    if (machine.processStage == 'FAULT_COOLING') {
      return 'SAFETY COOLING';
    }

    if (machine.processStage == 'COOLING' || machine.coolingMode) {
      return 'ACTIVE';
    }

    if (machine.coolingComplete || machine.processStage == 'COMPLETED') {
      return 'COMPLETED';
    }

    return 'INACTIVE';
  }

  // ==========================================================
  // WEIGHT LOSS CARD
  // ==========================================================

  Widget _weightLossDashboardCard({required bool hasWeightLoss}) {
    final initial = machine.initialWeight;

    final current = machine.currentWeight ?? 0.0;

    final loss = machine.weightLoss;

    final percentage = machine.weightLossPercent;

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,

        borderRadius: BorderRadius.circular(16),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),

            blurRadius: 10,

            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          const Row(
            children: [
              Icon(Icons.scale, color: Color(0xFF0F766E), size: 27),

              SizedBox(width: 10),

              Text(
                'Fish Weight Reduction',

                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // ==================================================
          // INITIAL AND CURRENT WEIGHT
          // ==================================================
          Row(
            children: [
              Expanded(
                child: _dashboardWeightMetric(
                  'Initial Weight',

                  initial > 0 ? '${initial.toStringAsFixed(3)} kg' : 'No data',

                  Colors.blue,
                ),
              ),

              Expanded(
                child: _dashboardWeightMetric(
                  'Current Weight',

                  machine.hasActualWeight
                      ? '${current.toStringAsFixed(3)} kg'
                      : machine.weightUnstable
                      ? 'Unstable'
                      : 'No data',

                  Colors.green,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          const Divider(),

          const SizedBox(height: 12),

          // ==================================================
          // WEIGHT LOSS AND PERCENTAGE
          // ==================================================
          Row(
            children: [
              Expanded(
                child: _dashboardWeightMetric(
                  'Weight Loss',

                  hasWeightLoss ? '${loss.toStringAsFixed(3)} kg' : 'No data',

                  Colors.red,
                ),
              ),

              Expanded(
                child: _dashboardWeightMetric(
                  'Weight Loss (%)',

                  hasWeightLoss
                      ? '${percentage.toStringAsFixed(1)}%'
                      : 'No data',

                  Colors.deepOrange,
                ),
              ),
            ],
          ),

          // ==================================================
          // WEIGHT LOSS PROGRESS BAR
          // ==================================================
          if (hasWeightLoss) ...[
            const SizedBox(height: 18),

            ClipRRect(
              borderRadius: BorderRadius.circular(10),

              child: LinearProgressIndicator(
                value: (percentage / 100).clamp(0.0, 1.0).toDouble(),

                minHeight: 10,
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),

            Text(
              machine.weightUnstable
                  ? 'The weighing platform is unstable. '
                        'Wait until the load cell reading stabilizes.'
                  : machine.weightTaring
                  ? 'The load cell is currently taring.'
                  : machine.weightSensorError
                  ? 'Load cell data is unavailable. '
                        'Check the sensor connection.'
                  : 'Waiting for initial weight and '
                        'actual Load Cell data.',

              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================================
  // WEIGHT METRIC
  // ==========================================================

  Widget _dashboardWeightMetric(String title, String value, Color color) {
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
              fontSize: 20,

              fontWeight: FontWeight.bold,

              color: color,
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // NETWORK STATUS
  // ==========================================================

  Widget _networkStatusCard() {
    final bool connected = _connectionType != ConnectivityResult.none;

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: _connectionColor.withValues(alpha: 0.20)),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),

            blurRadius: 10,

            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          const Text(
            'Network Status',

            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 14),

          Row(
            children: [
              Icon(_connectionIcon, color: _connectionColor, size: 28),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    const Text(
                      'Network Connection',

                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),

                    const SizedBox(height: 3),

                    Text(
                      _connectionStatus,

                      style: TextStyle(
                        color: _connectionColor,

                        fontWeight: FontWeight.bold,

                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),

              Icon(
                connected ? Icons.check_circle : Icons.cancel,

                color: _connectionColor,
              ),
            ],
          ),

          const SizedBox(height: 14),

          const Divider(),

          const SizedBox(height: 12),

          // ==================================================
          // SUPABASE CONNECTION
          // ==================================================
          _connectionInfoRow(
            icon: Icons.cloud_done,

            title: 'Supabase Database',

            connected: _supabaseConnected,
          ),

          const SizedBox(height: 12),

          // ==================================================
          // ESP32 CONNECTION
          // ==================================================
          _connectionInfoRow(
            icon: machine.esp32Connected ? Icons.wifi : Icons.wifi_off,

            title: 'ESP32',

            connected: machine.esp32Connected,
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // CONNECTION INFORMATION ROW
  // ==========================================================

  Widget _connectionInfoRow({
    required IconData icon,

    required String title,

    required bool connected,
  }) {
    final color = connected ? Colors.green : Colors.red;

    return Row(
      children: [
        Icon(icon, color: color, size: 25),

        const SizedBox(width: 12),

        Expanded(
          child: Text(
            title,

            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),

        Text(
          connected ? 'Connected' : 'Not Connected',

          style: TextStyle(
            color: color,

            fontWeight: FontWeight.bold,

            fontSize: 13,
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // USER INFORMATION
  // ==========================================================

  
  // ==========================================================
  // ADMINISTRATOR INFORMATION
  // ==========================================================

  Widget _userInformationCard({required String userEmail}) {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,

        borderRadius: BorderRadius.circular(16),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),

            blurRadius: 10,

            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          const Text(
            'Administrator Information',

            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 14),

          _dashboardInfoRow(
            icon: Icons.admin_panel_settings_outlined,

            title: 'Account',

            value: 'Administrator',
          ),

          const SizedBox(height: 12),

          _dashboardInfoRow(
            icon: Icons.email_outlined,

            title: 'Email',

            value: userEmail,
          ),

          const SizedBox(height: 12),

          _dashboardInfoRow(
            icon: Icons.badge_outlined,

            title: 'Role',

            value: 'Administrator',
          ),

          const SizedBox(height: 12),

          _dashboardInfoRow(
            icon: Icons.verified_user_outlined,

            title: 'Access',

            value: 'Full Machine Access',
          ),
        ],
      ),
    );
  }


  // ==========================================================
  // DASHBOARD INFORMATION ROW
  // ==========================================================

  Widget _dashboardInfoRow({
    required IconData icon,

    required String title,

    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,

      children: [
        const Icon(Icons.circle, color: Color(0xFF0F766E), size: 8),

        const SizedBox(width: 12),

        Expanded(
          child: Row(
            children: [
              Icon(icon, color: const Color(0xFF0F766E), size: 20),

              const SizedBox(width: 8),

              Expanded(
                child: Text(
                  title,

                  style: TextStyle(
                    color: Theme.of(context).textTheme.bodyMedium?.color
                        ?.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(width: 8),

        Flexible(
          child: Text(
            value,

            textAlign: TextAlign.right,

            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // STATUS CARD
  // ==========================================================

  Widget _statusCard({
    required IconData icon,

    required String title,

    required String value,
  }) {
    Color valueColor = Theme.of(context).colorScheme.onSurface;

    switch (value) {
      case 'ON':
      case 'RUNNING':
      case 'ACTIVE':
      case 'COMPLETED':
        valueColor = Colors.green;
        break;

      case 'FAULT':
      case 'Sensor error':
      case 'SAFETY COOLING':
      case 'Disconnected':
        valueColor = Colors.red;
        break;

      case 'Unstable':
      case 'Taring...':
      case 'Unknown':
        valueColor = Colors.orange;
        break;

      case 'OFF':
      case 'STOPPED':
      case 'No data':
      case 'INACTIVE':
        valueColor = Colors.grey;
        break;
    }

    return Container(
      constraints: const BoxConstraints(minHeight: 125),

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,

        borderRadius: BorderRadius.circular(16),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),

            blurRadius: 10,

            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Icon(icon, color: const Color(0xFF0F766E), size: 30),

          const SizedBox(height: 10),

          Text(
            title,

            maxLines: 2,

            overflow: TextOverflow.ellipsis,

            style: TextStyle(
              color: Theme.of(context).textTheme.bodyMedium?.color
                  ?.withValues(alpha: 0.65),

              fontSize: 12,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            value,

            maxLines: 2,

            overflow: TextOverflow.ellipsis,

            style: TextStyle(
              fontSize: 18,

              fontWeight: FontWeight.bold,

              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // MACHINE CONDITION
  // ==========================================================

  Widget _machineConditionCard() {
    final stage = machine.processStage;

    late Color statusColor;

    late String statusText;

    late String description;

    late IconData statusIcon;

    late String badgeText;

    // ========================================================
    // PROCESS STAGE
    // ========================================================

    switch (stage) {
      // ======================================================
      // COMPLETED
      // ======================================================

      case 'COMPLETED':
        statusColor = Colors.green;

        statusText = 'PROCESS COMPLETED';

        description = 'Tinapa processing has successfully finished.';

        statusIcon = Icons.check_circle;

        badgeText = 'DONE';

        break;

      // ======================================================
      // SAFETY COOLING
      // ======================================================

      case 'FAULT_COOLING':
        statusColor = Colors.red;

        statusText = 'SAFETY COOLING';

        description =
            'Heater fault detected. Heater must remain OFF. '
            'Fan and exhaust must continue cooling until '
            'the safe temperature of 30°C is reached.';

        statusIcon = Icons.warning_amber;

        badgeText = 'COOLING';

        break;

      // ======================================================
      // MACHINE FAULT
      // ======================================================

      case 'FAULT':
        statusColor = Colors.red;

        statusText = 'MACHINE FAULT';

        description =
            'A machine or heater safety fault was detected. '
            'Check the machine before restarting.';

        statusIcon = Icons.error;

        badgeText = 'FAULT';

        break;

      // ======================================================
      // STOPPED
      // ======================================================

      case 'STOPPED':
        statusColor = Colors.orange;

        statusText = 'PROCESS STOPPED';

        description = 'The processing operation was stopped.';

        statusIcon = Icons.stop_circle;

        badgeText = 'STOPPED';

        break;

      // ======================================================
      // DRYING
      // ======================================================

      case 'DRYING':
        statusColor = Colors.orange;

        statusText = 'DRYING';

        description = machine.dryingTargetReached
            ? 'The drying target has been reached. '
                  'The drying countdown is in progress.'
            : 'Heating the chamber to '
                  '${machine.targetTemperature.toStringAsFixed(0)}°C. '
                  'Waiting for the drying target.';

        statusIcon = Icons.local_fire_department;

        badgeText = 'ACTIVE';

        break;

      // ======================================================
      // FINAL COOLING
      // ======================================================

      case 'COOLING':
        statusColor = Colors.teal;

        statusText = 'COOLING';

        description =
            'Heater OFF is required. '
            'Fan and exhaust cool the chamber until '
            '${MachineState.coolingTargetTemperature.toStringAsFixed(0)}°C '
            'or below.';

        statusIcon = Icons.ac_unit;

        badgeText = 'ACTIVE';

        break;

      // ======================================================
      // MANUAL MODE
      // ======================================================

      case 'MANUAL':
        statusColor = Colors.blue;

        statusText = 'MANUAL OPERATION';

        description =
            'Machine is under manual operator control. '
            'Temperature and fish weight are monitored.';

        statusIcon = Icons.tune;

        badgeText = 'MANUAL';

        break;

      // ======================================================
      // DEFAULT - READY
      // ======================================================

      default:
        statusColor = const Color(0xFF0F766E);

        statusText = 'MACHINE READY';

        description =
            'System is ready for the next '
            'processing operation.';

        statusIcon = Icons.verified;

        badgeText = 'READY';
    }

    // ========================================================
    // GENERAL RUNNING STATUS
    // ========================================================

    if (machine.machineRunning &&
        stage != 'DRYING' &&
        stage != 'COOLING' &&
        stage != 'FAULT_COOLING' &&
        stage != 'FAULT' &&
        stage != 'STOPPED' &&
        stage != 'COMPLETED' &&
        stage != 'MANUAL') {
      statusColor = Colors.green;

      statusText = 'MACHINE RUNNING';

      description = 'Processing is currently in progress.';

      statusIcon = Icons.precision_manufacturing;

      badgeText = 'ACTIVE';
    }

    // ========================================================
    // DISCONNECTED STATUS
    // ========================================================

    if (!machine.esp32Connected &&
        !machine.heaterFault &&
        stage != 'FAULT' &&
        stage != 'FAULT_COOLING') {
      statusColor = Colors.red;

      statusText = 'ESP32 DISCONNECTED';

      description =
          'Unable to receive live machine status. '
          'Check the ESP32 power and Wi-Fi connection.';

      statusIcon = Icons.wifi_off;

      badgeText = 'OFFLINE';
    }

    // ========================================================
    // HEATER FAULT PRIORITY
    // ========================================================

    if (machine.heaterFault && stage != 'FAULT_COOLING') {
      statusColor = Colors.red;

      statusText = 'MACHINE FAULT';

      description =
          'A heater safety fault was detected. '
          'Check the machine before restarting.';

      statusIcon = Icons.warning_amber;

      badgeText = 'FAULT';
    }

    // ========================================================
    // MACHINE CONDITION CARD
    // ========================================================

    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(20),

      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,

        borderRadius: BorderRadius.circular(18),

        border: Border.all(color: statusColor.withValues(alpha: 0.18)),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),

            blurRadius: 12,

            offset: const Offset(0, 5),
          ),
        ],
      ),

      child: Row(
        children: [
          // ==================================================
          // STATUS ICON
          // ==================================================

          Container(
            width: 58,

            height: 58,

            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.10),

              shape: BoxShape.circle,
            ),

            child: Icon(statusIcon, color: statusColor, size: 30),
          ),

          const SizedBox(width: 15),

          // ==================================================
          // STATUS INFORMATION
          // ==================================================
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  'Machine Condition',

                  style: TextStyle(
                    color: Theme.of(context).textTheme.bodyMedium?.color
                        ?.withValues(alpha: 0.65),

                    fontSize: 12,

                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  statusText,

                  style: TextStyle(
                    color: statusColor,

                    fontSize: 17,

                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  description,

                  style: TextStyle(
                    color: Theme.of(context).textTheme.bodyMedium?.color
                        ?.withValues(alpha: 0.65),

                    fontSize: 12,
                  ),
                ),

                // ============================================
                // HEATER SAFETY WARNING
                // ============================================
                if (machine.heaterFault) ...[
                  const SizedBox(height: 6),

                  const Text(
                    'Heater safety fault detected. '
                    'Do not restart the heater.',

                    style: TextStyle(
                      color: Colors.red,

                      fontWeight: FontWeight.bold,

                      fontSize: 12,
                    ),
                  ),
                ],

                // ============================================
                // LOST CONNECTION WHILE RUNNING
                // ============================================
                if (!machine.esp32Connected && machine.machineRunning) ...[
                  const SizedBox(height: 6),

                  const Text(
                    'Live controls are unavailable. '
                    'Check the physical machine immediately.',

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

          const SizedBox(width: 8),

          // ==================================================
          // STATUS LABEL
          // ==================================================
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
                  badgeText,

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
}

// ============================================================
// LOADING SCREEN
// ============================================================

class _TinapaLoadingScreen extends StatefulWidget {
  const _TinapaLoadingScreen();

  @override
  State<_TinapaLoadingScreen> createState() => _TinapaLoadingScreenState();
}

class _TinapaLoadingScreenState extends State<_TinapaLoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  late final Animation<double> _fadeAnimation;

  late final Animation<double> _scaleAnimation;

  // ==========================================================
  // INITIALIZE LOADING ANIMATION
  // ==========================================================

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,

      duration: const Duration(milliseconds: 900),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,

      curve: Curves.easeOut,
    );

    _scaleAnimation = Tween<double>(
      begin: 0.92,

      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

    _controller.forward();
  }

  // ==========================================================
  // DISPOSE ANIMATION
  // ==========================================================

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  // ==========================================================
  // BUILD LOADING SCREEN
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,

      body: Center(
        child: FadeTransition(
          opacity: _fadeAnimation,

          child: ScaleTransition(
            scale: _scaleAnimation,

            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 30),

              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,

                children: [
                  // ==========================================
                  // APPLICATION LOGO
                  // ==========================================

                  Container(
                    width: 150,

                    height: 150,

                    padding: const EdgeInsets.all(15),

                    decoration: BoxDecoration(
                      color: Theme.of(context).cardColor,

                      borderRadius: BorderRadius.circular(30),

                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),

                          blurRadius: 20,

                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),

                    child: Image.asset(
                      'assets/images/tinapa_logo.png',

                      fit: BoxFit.contain,
                    ),
                  ),

                  const SizedBox(height: 28),

                  // ==========================================
                  // APPLICATION TITLE
                  // ==========================================
                  const Text(
                    'TINAPA-Application',

                    textAlign: TextAlign.center,

                    style: TextStyle(
                      fontSize: 27,

                      fontWeight: FontWeight.bold,

                      color: Color(0xFF0F766E),

                      letterSpacing: 0.3,
                    ),
                  ),

                  const SizedBox(height: 8),

                  Text(
                    'IoT Processing Machine',

                    textAlign: TextAlign.center,

                    style: TextStyle(
                      fontSize: 15,

                      color: Theme.of(context).textTheme.bodyMedium?.color
                          ?.withValues(alpha: 0.65),

                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const SizedBox(height: 30),

                  // ==========================================
                  // LOADING INDICATOR
                  // ==========================================
                  const SizedBox(
                    width: 32,

                    height: 32,

                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),

                  const SizedBox(height: 14),

                  Text(
                    'Loading...',

                    style: TextStyle(
                      fontSize: 13,

                      color: Theme.of(context).textTheme.bodyMedium?.color
                          ?.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
