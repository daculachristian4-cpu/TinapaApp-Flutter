
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import 'services/machine_state.dart';
import 'pages/history_page.dart';
import 'services/notification_service.dart';
import 'pages/settings_page.dart';
import 'pages/machine_control_page.dart';
import 'pages/monitoring_page.dart';
import 'pages/login_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await dotenv.load(fileName: '.env');

  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL']!,
    publishableKey: dotenv.env['SUPABASE_PUBLISHABLE_KEY']!,
  );

  await NotificationService.instance.init();

  runApp(const TinapaApp());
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
      home: _AuthGate(
        isDarkMode: isDarkMode,
        onThemeChanged: _changeTheme,
      ),
    );
  }
}

// ============================================================
// AUTH GATE
// ============================================================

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

        final session = snapshot.data?.session;

        if (session != null) {
          return const DashboardPage();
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
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final MachineState machine = MachineState();

  int selectedPage = 0;
  bool isLoading = true;
  bool _exitDialogOpen = false;

  String _vendorName = 'Loading...';

  final Connectivity _connectivity = Connectivity();

  StreamSubscription<List<ConnectivityResult>>?
      _connectivitySubscription;

  ConnectivityResult _connectionType = ConnectivityResult.none;

  @override
  void initState() {
    super.initState();

    machine.addListener(_refresh);

    _initConnectivity();
    _loadVendorProfile();
    _loadApp();
  }

  // ==========================================================
  // LOAD VENDOR PROFILE
  // ==========================================================

  Future<void> _loadVendorProfile() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;

      if (user == null) {
        if (!mounted) return;

        setState(() {
          _vendorName = 'No vendor';
        });

        return;
      }

      final response = await Supabase.instance.client
          .from('vendor_profiles')
          .select('vendor_name')
          .eq('user_id', user.id)
          .maybeSingle();

      if (!mounted) return;

      setState(() {
        _vendorName =
            response?['vendor_name']?.toString() ?? 'Not set';
      });
    } catch (e) {
      debugPrint('DASHBOARD VENDOR PROFILE ERROR: $e');

      if (!mounted) return;

      setState(() {
        _vendorName = 'Not available';
      });
    }
  }

  // ==========================================================
  // CONNECTIVITY
  // ==========================================================

  Future<void> _initConnectivity() async {
    final results = await _connectivity.checkConnectivity();

    if (!mounted) return;

    setState(() {
      _connectionType = _getConnectionType(results);
    });

    _connectivitySubscription =
        _connectivity.onConnectivityChanged.listen((results) {
      if (!mounted) return;

      setState(() {
        _connectionType = _getConnectionType(results);
      });
    });
  }

  ConnectivityResult _getConnectionType(
    List<ConnectivityResult> results,
  ) {
    if (results.contains(ConnectivityResult.wifi)) {
      return ConnectivityResult.wifi;
    }

    if (results.contains(ConnectivityResult.mobile)) {
      return ConnectivityResult.mobile;
    }

    if (results.contains(ConnectivityResult.ethernet)) {
      return ConnectivityResult.ethernet;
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
      case ConnectivityResult.none:
        return 'Disconnected';
      default:
        return 'Connected';
    }
  }

  Color get _connectionColor {
    switch (_connectionType) {
      case ConnectivityResult.wifi:
        return Colors.green;
      case ConnectivityResult.mobile:
        return Colors.blue;
      case ConnectivityResult.ethernet:
        return Colors.green;
      case ConnectivityResult.bluetooth:
        return Colors.blue;
      case ConnectivityResult.vpn:
        return Colors.green;
      case ConnectivityResult.other:
        return Colors.green;
      case ConnectivityResult.none:
        return Colors.red;
      default:
        return Colors.green;
    }
  }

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
      case ConnectivityResult.none:
        return Icons.wifi_off;
      default:
        return Icons.public;
    }
  }

  // ==========================================================
  // LOAD APP
  // ==========================================================

  Future<void> _loadApp() async {
    await machine.loadHistory();

    if (!mounted) return;

    setState(() {
      isLoading = false;
    });
  }

  void _refresh() {
    if (!mounted) return;

    setState(() {});
  }

  void _resetSettings() {
    if (machine.machineRunning) return;

    machine.resetSettings();

    setState(() {});
  }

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
    // Kapag nasa ibang page, bumalik muna sa Dashboard.
    if (selectedPage != 0) {
      setState(() {
        selectedPage = 0;
      });
      return;
    }

    // Prevent multiple exit dialogs.
    if (_exitDialogOpen) return;

    _exitDialogOpen = true;

    final shouldExit = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(
            'Are you sure you want to exit?',
          ),
          content: const Text(
            'Do you really want to close the TINAPA IoT Application?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('No'),
            ),
            ElevatedButton(
              onPressed: () {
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

    if (shouldExit == true) {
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
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'TINAPA',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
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
        drawer: _buildDrawer(),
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
                isDarkMode:
                    Theme.of(context).brightness == Brightness.dark,
                onThemeChanged: (value) {
                  final appState =
                      context.findAncestorStateOfType<_TinapaAppState>();

                  appState?._changeTheme(value);
                },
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
            decoration: const BoxDecoration(
              color: Color(0xFF0F766E),
            ),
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
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),

          _drawerItem(
            icon: Icons.dashboard,
            title: 'Dashboard',
            index: 0,
          ),

          _drawerItem(
            icon: Icons.tune,
            title: 'Machine Control',
            index: 1,
          ),

          _drawerItem(
            icon: Icons.monitor_heart,
            title: 'Monitoring',
            index: 2,
          ),

          _drawerItem(
            icon: Icons.history,
            title: 'Process History',
            index: 3,
          ),

          _drawerItem(
            icon: Icons.settings,
            title: 'Settings',
            index: 4,
          ),
        ],
      ),
    );
  }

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
          const Text(
            'Dashboard',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Overview of the Tinapa IoT Processing Machine.',
            style: TextStyle(
              color: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.color
                  ?.withValues(alpha: 0.65),
            ),
          ),

          const SizedBox(height: 20),

          _networkStatusCard(),

          const SizedBox(height: 14),

          _userInformationCard(userEmail: userEmail),

          const SizedBox(height: 14),

          _machineConditionCard(),

          const SizedBox(height: 18),

          // TEMPERATURE AND CHAMBER MOISTURE
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.thermostat,
                  title: 'Temperature',
                  value: machine.hasActualTemperature &&
                          machine.currentTemperature != null
                      ? '${machine.currentTemperature!.toStringAsFixed(1)}°C'
                      : 'No data',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statusCard(
                  icon: Icons.water_drop,
                  title: 'Chamber Moisture',
                  value: machine.formattedChamberMoisture,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // FISH WEIGHT AND MACHINE
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.scale,
                  title: 'Fish Weight',
                  value: machine.hasActualWeight &&
                          machine.currentWeight != null
                      ? '${machine.currentWeight!.toStringAsFixed(2)} kg'
                      : 'No data',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statusCard(
                  icon: Icons.precision_manufacturing,
                  title: 'Machine',
                  value:
                      machine.machineRunning ? 'RUNNING' : 'STOPPED',
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // PROCESSING TIME AND HEATER INTERVAL
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.timer,
                  title: 'Processing Time',
                  value: machine.formattedTime,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statusCard(
                  icon: Icons.hourglass_bottom,
                  title: 'Heater Interval',
                  value: machine.formattedHeaterInterval,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // HEATER AND FAN
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.local_fire_department,
                  title: 'Heater',
                  value: machine.heaterOn ? 'ON' : 'OFF',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statusCard(
                  icon: Icons.air,
                  title: 'Fan',
                  value: machine.fanOn ? 'ON' : 'OFF',
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // EXHAUST AND COOLING
          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.wind_power,
                  title: 'Exhaust',
                  value: machine.exhaustRunning ? 'ON' : 'OFF',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statusCard(
                  icon: Icons.ac_unit,
                  title: 'Cooling',
                  value: machine.coolingMode
                      ? 'ACTIVE'
                      : machine.coolingComplete
                          ? 'COMPLETED'
                          : 'INACTIVE',
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // SMOKE / HUMIDIFIER STATUS
          SizedBox(
            width: double.infinity,
            child: _statusCard(
              icon: Icons.cloud,
              title: 'Smoke',
              value: machine.humidifierRunning ? 'ON' : 'OFF',
            ),
          ),

          const SizedBox(height: 20),

          const Text(
            'Weight Loss Monitoring',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          _weightLossDashboardCard(
            hasWeightLoss: hasWeightLoss,
          ),

          const SizedBox(height: 25),

          const Text(
            'Quick Controls',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: machine.machineRunning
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

              Expanded(
                child: ElevatedButton.icon(
                  onPressed: machine.machineRunning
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
        ],
      ),
    );
  }

  // ==========================================================
  // WEIGHT LOSS CARD
  // ==========================================================

  Widget _weightLossDashboardCard({
    required bool hasWeightLoss,
  }) {
    final initial = machine.initialWeight;
    final current = machine.currentWeight ?? 0;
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
              Icon(
                Icons.scale,
                color: Color(0xFF0F766E),
                size: 27,
              ),
              SizedBox(width: 10),
              Text(
                'Fish Weight Reduction',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          Row(
            children: [
              Expanded(
                child: _dashboardWeightMetric(
                  'Initial Weight',
                  hasWeightLoss
                      ? '${initial.toStringAsFixed(2)} kg'
                      : 'No data',
                  Colors.blue,
                ),
              ),
              Expanded(
                child: _dashboardWeightMetric(
                  'Current Weight',
                  hasWeightLoss
                      ? '${current.toStringAsFixed(2)} kg'
                      : 'No data',
                  Colors.green,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _dashboardWeightMetric(
                  'Weight Loss',
                  hasWeightLoss
                      ? '${loss.toStringAsFixed(2)} kg'
                      : 'No data',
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

          if (hasWeightLoss) ...[
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: (percentage / 100)
                    .clamp(0.0, 1.0)
                    .toDouble(),
                minHeight: 10,
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            const Text(
              'Waiting for initial weight and actual Load Cell data.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================================
  // WEIGHT METRIC
  // ==========================================================

  Widget _dashboardWeightMetric(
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
    final bool connected =
        _connectionType != ConnectivityResult.none;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _connectionColor.withValues(alpha: 0.20),
        ),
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
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 14),

          Row(
            children: [
              Icon(
                _connectionIcon,
                color: _connectionColor,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Network Connection',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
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

          Row(
            children: [
              const Icon(
                Icons.cloud_done,
                color: Colors.green,
                size: 25,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Supabase Database',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Text(
                'Connected',
                style: TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Icon(
                machine.esp32Connected
                    ? Icons.wifi
                    : Icons.wifi_off,
                color: machine.esp32Connected
                    ? Colors.green
                    : Colors.red,
                size: 25,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'ESP32',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                machine.esp32Connected
                    ? 'Connected'
                    : 'Not Connected',
                style: TextStyle(
                  color: machine.esp32Connected
                      ? Colors.green
                      : Colors.red,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // USER INFORMATION
  // ==========================================================

  Widget _userInformationCard({
    required String userEmail,
  }) {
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
            'User Information',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 14),

          _dashboardInfoRow(
            icon: Icons.store,
            title: 'Vendor Name',
            value: _vendorName,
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
            value: 'Operator',
          ),

          const SizedBox(height: 12),

          _dashboardInfoRow(
            icon: Icons.lock_outline,
            title: 'Access',
            value: 'Standard',
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // DASHBOARD INFO ROW
  // ==========================================================

  Widget _dashboardInfoRow({
    required IconData icon,
    required String title,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(
          icon,
          color: const Color(0xFF0F766E),
          size: 23,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.color
                  ?.withValues(alpha: 0.65),
            ),
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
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
    return Container(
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
          Icon(
            icon,
            color: const Color(0xFF0F766E),
            size: 30,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              color: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.color
                  ?.withValues(alpha: 0.65),
              fontSize: 12,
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
    );
  }

  // ==========================================================
  // MACHINE CONDITION
  // ==========================================================

  Widget _machineConditionCard() {
    final bool running = machine.machineRunning;

    final Color statusColor =
        running ? Colors.green : const Color(0xFF0F766E);

    final String statusText =
        running ? 'MACHINE RUNNING' : 'MACHINE NORMAL';

    final String description = running
        ? 'Processing is currently in progress.'
        : 'System is ready and operating normally.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: statusColor.withValues(alpha: 0.18),
        ),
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
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              running
                  ? Icons.precision_manufacturing
                  : Icons.verified,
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
                    color: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.color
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
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: TextStyle(
                    color: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.color
                        ?.withValues(alpha: 0.65),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),

          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 11,
              vertical: 7,
            ),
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
}

// ============================================================
// LOADING SCREEN
// ============================================================

class _TinapaLoadingScreen extends StatefulWidget {
  const _TinapaLoadingScreen();

  @override
  State<_TinapaLoadingScreen> createState() =>
      _TinapaLoadingScreenState();
}

class _TinapaLoadingScreenState
    extends State<_TinapaLoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;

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
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutBack,
      ),
    );

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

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
                      color: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.color
                          ?.withValues(alpha: 0.65),
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const SizedBox(height: 30),

                  const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                    ),
                  ),

                  const SizedBox(height: 14),

                  Text(
                    'Loading...',
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.color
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
