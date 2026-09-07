import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'services/machine_state.dart';
import 'pages/history_page.dart';
import 'services/notification_service.dart';
import 'pages/settings_page.dart';
import 'pages/machine_control_page.dart';
import 'pages/monitoring_page.dart';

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

class TinapaApp extends StatelessWidget {
  const TinapaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TINAPA IoT Machine',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        scaffoldBackgroundColor: const Color(0xFFF4F7F6),
      ),
      home: const DashboardPage(),
    );
  }
}

// ============================================================
// MAIN DASHBOARD
// ============================================================

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final MachineState machine = MachineState();

  int selectedPage = 0;

  @override
  void initState() {
    super.initState();

    machine.addListener(_refresh);
    machine.loadHistory();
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
    machine.removeListener(_refresh);
    machine.dispose();

    super.dispose();
  }

  // ----------------------------------------------------------
  // PAGE SELECTION
  // ----------------------------------------------------------

  void _selectPage(int index) {
    setState(() {
      selectedPage = index;
    });

    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F766E),
        foregroundColor: Colors.white,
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

            SettingsPage(machine: machine, onResetSettings: _resetSettings),
          ],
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

  Widget _drawerItem({
    required IconData icon,
    required String title,
    required int index,
  }) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      selected: selectedPage == index,
      selectedColor: const Color(0xFF0F766E),
      onTap: () => _selectPage(index),
    );
  }

  // ==========================================================
  // MAIN DASHBOARD
  // ==========================================================

  Widget _buildDashboard() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Dashboard',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 5),

          Text(
            'Overview of the Tinapa IoT Processing Machine.',
            style: TextStyle(color: Colors.grey.shade600),
          ),

          const SizedBox(height: 20),

          _systemInformationCard(),

          const SizedBox(height: 14),

          _machineConditionCard(),

          const SizedBox(height: 18),

          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.thermostat,
                  title: 'Temperature',
                  value: '${machine.currentTemperature.toStringAsFixed(1)}°C',
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.scale,
                  title: 'Weight',
                  value: '${machine.currentWeight.toStringAsFixed(2)} kg',
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.precision_manufacturing,
                  title: 'Machine',
                  value: machine.machineRunning ? 'RUNNING' : 'STOPPED',
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.timer,
                  title: 'Processing Time',
                  value: machine.formattedTime,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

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

          const SizedBox(height: 25),

          const Text(
            'Quick Controls',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
        color: Colors.white,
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
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),

          const SizedBox(height: 5),

          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // SYSTEM INFORMATION
  // ==========================================================

  Widget _systemInformationCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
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
            'System Information',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          Text('Mode: ${machine.machineMode}'),

          const SizedBox(height: 6),

          Text(
            'Target Temperature: '
            '${machine.targetTemperature.toStringAsFixed(0)}°C',
          ),

          const SizedBox(height: 6),

          Text(
            'Process Duration: '
            '${machine.formattedProcessDuration}',
          ),

          const SizedBox(height: 6),

          Text(
            'Initial Weight: '
            '${machine.initialWeight.toStringAsFixed(2)} kg',
          ),

          const SizedBox(height: 6),

          Text(
            'Current Weight: '
            '${machine.currentWeight.toStringAsFixed(2)} kg',
          ),

          const SizedBox(height: 6),

          Text(
            'Weight Loss: '
            '${machine.weightLoss.toStringAsFixed(2)} kg',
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

    final Color statusColor = running ? Colors.green : const Color(0xFF0F766E);

    final String statusText = running ? 'MACHINE RUNNING' : 'MACHINE NORMAL';

    final String description = running
        ? 'Processing is currently in progress.'
        : 'System is ready and operating normally.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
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
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              running ? Icons.precision_manufacturing : Icons.verified,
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
                    color: Colors.grey.shade600,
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
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                ),
              ],
            ),
          ),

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
