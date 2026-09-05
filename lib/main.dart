import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'services/machine_state.dart';
import 'pages/history_page.dart';
import 'services/notification_service.dart';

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
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),
        ),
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

  // ----------------------------------------------------------
  // FORM CONTROLLERS
  // ----------------------------------------------------------

  late final TextEditingController targetController;
  late final TextEditingController durationController;
  late final TextEditingController weightController;

  String selectedMode = 'Automatic';

  final List<String> pageTitles = [
    'Dashboard',
    'Machine Control',
    'Monitoring',
    'Process History',
    'Settings',
  ];

  @override
  void initState() {
    super.initState();

    targetController = TextEditingController(
      text: machine.targetTemperature.toStringAsFixed(0),
    );

    durationController = TextEditingController(
      text: machine.processDuration.toString(),
    );

    weightController = TextEditingController(
      text: machine.initialWeight.toStringAsFixed(2),
    );

    selectedMode = machine.machineMode;

    
    machine.addListener(_refresh);
    machine.loadHistory();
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
    weightController.dispose();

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
            _buildControlPage(),
            _buildMonitoringPage(),
            HistoryPage(machine: machine),
            _buildSettingsPage(),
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
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Overview of the Tinapa IoT Processing Machine.',
            style: TextStyle(
              color: Colors.grey.shade600,
            ),
          ),

          const SizedBox(height: 20),

          Row(
            children: [
              Expanded(
                child: _statusCard(
                  icon: Icons.thermostat,
                  title: 'Temperature',
                  value:
                      '${machine.currentTemperature.toStringAsFixed(1)}°C',
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _statusCard(
                  icon: Icons.scale,
                  title: 'Weight',
                  value:
                      '${machine.currentWeight.toStringAsFixed(2)} kg',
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
                  value: machine.machineRunning
                      ? 'RUNNING'
                      : 'STOPPED',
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
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                    ),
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
        ? _stopProcess
        : null,
    icon: const Icon(Icons.stop),
    label: const Text('STOP'),
    style: ElevatedButton.styleFrom(
      backgroundColor: Colors.red,
      foregroundColor: Colors.white,
      padding: const EdgeInsets.symmetric(
        vertical: 14,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    ),
  ),
),
            ],
          ),

          const SizedBox(height: 20),

          _systemInformationCard(),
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
          Icon(
            icon,
            color: const Color(0xFF0F766E),
            size: 30,
          ),

          const SizedBox(height: 10),

          Text(
            title,
            style: TextStyle(
              color: Colors.grey.shade600,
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
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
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
            '${machine.processDuration} minutes',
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
  // MACHINE CONTROL
  // ==========================================================

  Widget _buildControlPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Machine Control',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Configure the tinapa processing machine.',
            style: TextStyle(
              color: Colors.grey.shade600,
            ),
          ),

          const SizedBox(height: 20),

          _controlCard(
            title: 'Target Temperature',
            child: TextField(
              controller: targetController,
              enabled: !machine.machineRunning,
              keyboardType:
                  const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                suffixText: '°C',
                border: OutlineInputBorder(),
                labelText: 'Temperature',
              ),
            ),
          ),

          _controlCard(
            title: 'Process Duration',
            child: TextField(
              controller: durationController,
              enabled: !machine.machineRunning,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                suffixText: 'minutes',
                border: OutlineInputBorder(),
                labelText: 'Duration',
              ),
            ),
          ),

          _controlCard(
            title: 'Initial Fish Weight',
            child: TextField(
              controller: weightController,
              enabled: !machine.machineRunning,
              keyboardType:
                  const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                suffixText: 'kg',
                border: OutlineInputBorder(),
                labelText: 'Initial Weight',
              ),
            ),
          ),

          _controlCard(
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

          _controlCard(
            title: 'Manual Controls',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed:
                            machine.machineMode == 'Automatic' &&
                                    machine.machineRunning
                                ? null
                                : () {
                                    machine.toggleHeater();
                                  },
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
                                    machine.machineRunning
                                ? null
                                : () {
                                    machine.toggleFan();
                                  },
                        icon: const Icon(Icons.air),
                        label: Text(
                          machine.fanOn
                              ? 'Fan ON'
                              : 'Fan OFF',
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                Text(
                  'In Automatic Mode, heater and fan '
                  'are controlled automatically.',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // ----------------------------------------------------
          // START PROCESS
          // ----------------------------------------------------

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: machine.machineRunning
                  ? null
                  : _startProcess,
              icon: const Icon(Icons.play_arrow),
              label: const Text('START PROCESS'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ----------------------------------------------------
          // STOP PROCESS
          // ----------------------------------------------------

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: machine.machineRunning
                  ? _stopProcess
                  : null,
              icon: const Icon(Icons.stop),
              label: const Text('STOP PROCESS'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

// ==========================================================
// START PROCESS
// ==========================================================


Future<void> _startProcess() async {
  final target = double.tryParse(
    targetController.text.trim(),
  );

  final duration = int.tryParse(
    durationController.text.trim(),
  );

  final weight = double.tryParse(
    weightController.text.trim(),
  );

  // Temperature validation
  if (target == null || target < 30 || target > 120) {
    _showMessage(
      'Temperature must be between 30°C and 120°C.',
    );
    return;
  }

  // Duration validation
  if (duration == null || duration < 1 || duration > 300) {
    _showMessage(
      'Duration must be between 1 and 300 minutes.',
    );
    return;
  }

  // Weight validation
  if (weight == null || weight <= 0 || weight > 100) {
    _showMessage(
      'Please enter a valid fish weight.',
    );
    return;
  }

  // Start machine
  await machine.startProcess(
    target: target,
    duration: duration,
    mode: selectedMode,
    startingWeight: weight,
  );

  // Check if widget is still mounted
  if (!mounted) return;

  // Automatically return to Dashboard
  setState(() {
    selectedPage = 0;
  });

  _showMessage(
    'Process started!\n'
    'Target: ${target.toStringAsFixed(0)}°C\n'
    'Duration: $duration minutes\n'
    'Initial Weight: ${weight.toStringAsFixed(2)} kg\n'
    'Mode: $selectedMode',
  );
}


  // ==========================================================
  // STOP PROCESS
  // ==========================================================

  Future<void> _stopProcess() async {
  if (!machine.machineRunning) return;

  final shouldStop = await showDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: const Text('Stop Process?'),
        content: const Text(
          'Cancel/Stop the Process Tinapa?',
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

  final record = machine.finishProcess('STOPPED');

  if (record != null) {
    _showMessage(
      'Process stopped and saved to history.',
    );
  } else {
    _showMessage('Process stopped.');
  }
}

  // ==========================================================
  // CONTROL CARD
  // ==========================================================

  Widget _controlCard({
    required String title,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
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
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          child,
        ],
      ),
    );
  }

// ==========================================================
// MONITORING
// ==========================================================


Widget _buildMonitoringPage() {
  final weightLoss =
      (machine.initialWeight - machine.currentWeight)
          .clamp(0.0, double.infinity);

  // --------------------------------------------------------
  // LOCAL GRAPH CARD
  // --------------------------------------------------------

  Widget graphCard({
    required String title,
    required IconData icon,
    required List<double> values,
    required String suffix,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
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
          Row(
            children: [
              Icon(
                icon,
                color: const Color(0xFF0F766E),
              ),

              const SizedBox(width: 10),

              Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          SizedBox(
            height: 180,
            width: double.infinity,
            child: values.length < 2
                ? Center(
                    child: Text(
                      'Waiting for sensor data...',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 13,
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: LineChartPainter(
                      values: values,
                    ),
                    child: const SizedBox.expand(),
                  ),
          ),

          const SizedBox(height: 12),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Live sensor data',
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 12,
                ),
              ),

              Text(
                values.isEmpty
                    ? '--'
                    : '${values.last.toStringAsFixed(2)}$suffix',
                style: const TextStyle(
                  color: Color(0xFF0F766E),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  return SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ----------------------------------------------------
        // PAGE TITLE
        // ----------------------------------------------------

        const Text(
          'Monitoring',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 5),

        Text(
          'Real-time processing information.',
          style: TextStyle(
            color: Colors.grey.shade600,
          ),
        ),

        const SizedBox(height: 20),

        // ----------------------------------------------------
        // MACHINE STATUS
        // ----------------------------------------------------

        _machineStatusCard(),

        const SizedBox(height: 14),

        // ----------------------------------------------------
        // LIVE SENSOR CARDS
        // ----------------------------------------------------

        Row(
          children: [
            Expanded(
              child: _liveSensorCard(
                icon: Icons.thermostat,
                title: 'Temperature',
                value:
                    '${machine.currentTemperature.toStringAsFixed(1)}°C',
                subtitle:
                    'Target ${machine.targetTemperature.toStringAsFixed(0)}°C',
              ),
            ),

            const SizedBox(width: 10),

            Expanded(
              child: _liveSensorCard(
                icon: Icons.scale,
                title: 'Weight',
                value:
                    '${machine.currentWeight.toStringAsFixed(2)} kg',
                subtitle:
                    'Loss ${weightLoss.toStringAsFixed(2)} kg',
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // ----------------------------------------------------
        // PROCESS TIME
        // ----------------------------------------------------

        _informationCard(
          icon: Icons.timer_outlined,
          title: 'Processing Time',
          value: machine.formattedTime,
          subtitle: machine.machineRunning
              ? 'Process currently running'
              : 'No active process',
        ),

        const SizedBox(height: 18),

        // ----------------------------------------------------
        // PROCESS PROGRESS
        // ----------------------------------------------------

        _progressCard(),

        const SizedBox(height: 18),

        // ----------------------------------------------------
        // TEMPERATURE GRAPH
        // ----------------------------------------------------

        graphCard(
          title: 'Temperature Monitoring',
          icon: Icons.thermostat,
          values: machine.temperatureData,
          suffix: '°C',
        ),

        const SizedBox(height: 18),

        // ----------------------------------------------------
        // WEIGHT GRAPH
        // ----------------------------------------------------

        graphCard(
          title: 'Weight Monitoring',
          icon: Icons.scale,
          values: machine.weightData,
          suffix: ' kg',
        ),

        const SizedBox(height: 18),

        // ----------------------------------------------------
        // COMPONENT STATUS
        // ----------------------------------------------------

        _componentStatusCard(),

        const SizedBox(height: 18),

        // ----------------------------------------------------
        // PROCESS INFORMATION
        // ----------------------------------------------------

        _processInformationCard(),
      ],
    ),
  );
}

// ==========================================================
// MACHINE STATUS CARD
// ==========================================================

Widget _machineStatusCard() {
  final bool running = machine.machineRunning;

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: running
                ? Colors.green.withValues(alpha: 0.12)
                : Colors.grey.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            running ? Icons.play_arrow_rounded : Icons.pause_rounded,
            color: running ? Colors.green : Colors.grey.shade600,
            size: 30,
          ),
        ),

        const SizedBox(width: 14),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                running ? 'MACHINE RUNNING' : 'MACHINE IDLE',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: running
                      ? Colors.green.shade700
                      : Colors.grey.shade700,
                ),
              ),

              const SizedBox(height: 4),

              Text(
                running
                    ? '${machine.machineMode} Mode'
                    : 'Ready for the next process',
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),

        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: running
                ? Colors.green.withValues(alpha: 0.10)
                : Colors.grey.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: running
                      ? Colors.green
                      : Colors.grey.shade500,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                running ? 'ACTIVE' : 'IDLE',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: running
                      ? Colors.green.shade700
                      : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

// ==========================================================
// LIVE SENSOR CARD
// ==========================================================

Widget _liveSensorCard({
  required IconData icon,
  required String title,
  required String value,
  required String subtitle,
}) {
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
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
        Icon(
          icon,
          color: const Color(0xFF0F766E),
          size: 30,
        ),

        const SizedBox(height: 10),

        Text(
          title,
          style: TextStyle(
            color: Colors.grey.shade600,
            fontSize: 12,
          ),
        ),

        const SizedBox(height: 4),

        Text(
          value,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 4),

        Text(
          subtitle,
          style: TextStyle(
            color: Colors.grey.shade500,
            fontSize: 11,
          ),
        ),
      ],
    ),
  );
}

// ==========================================================
// INFORMATION CARD
// ==========================================================

Widget _informationCard({
  required IconData icon,
  required String title,
  required String value,
  required String subtitle,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: const Color(0xFF0F766E).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.timer_outlined,
            color: Color(0xFF0F766E),
          ),
        ),

        const SizedBox(width: 12),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 12,
                ),
              ),

              const SizedBox(height: 3),

              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 2),

              Text(
                subtitle,
                style: TextStyle(
                  color: Colors.grey.shade500,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

// ==========================================================
// PROCESS PROGRESS
// ==========================================================

Widget _progressCard() {
  final progressPercent =
      (machine.progress * 100).round().clamp(0, 100);

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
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
        Row(
          children: [
            const Icon(
              Icons.donut_large,
              color: Color(0xFF0F766E),
            ),

            const SizedBox(width: 8),

            const Expanded(
              child: Text(
                'Process Progress',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

            Text(
              '$progressPercent%',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F766E),
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        LinearProgressIndicator(
          value: machine.progress.clamp(0.0, 1.0),
          minHeight: 12,
          borderRadius: BorderRadius.circular(20),
          color: const Color(0xFF0F766E),
          backgroundColor: Colors.grey.shade200,
        ),

        const SizedBox(height: 10),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              machine.formattedTime,
              style: TextStyle(
                color: Colors.grey.shade600,
                fontWeight: FontWeight.bold,
              ),
            ),

            Text(
              '${machine.processDuration} min target',
              style: TextStyle(
                color: Colors.grey.shade500,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

// ==========================================================
// COMPONENT STATUS
// ==========================================================

Widget _componentStatusCard() {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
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
        const Text(
          'Component Status',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 14),

        Row(
          children: [
            Expanded(
              child: _componentStatusItem(
                icon: Icons.local_fire_department,
                label: 'Heater',
                isOn: machine.heaterOn,
              ),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: _componentStatusItem(
                icon: Icons.air,
                label: 'Fan',
                isOn: machine.fanOn,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

Widget _componentStatusItem({
  required IconData icon,
  required String label,
  required bool isOn,
}) {
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: isOn
          ? Colors.green.withValues(alpha: 0.08)
          : Colors.grey.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: isOn
            ? Colors.green.withValues(alpha: 0.20)
            : Colors.grey.withValues(alpha: 0.15),
      ),
    ),
    child: Row(
      children: [
        Icon(
          icon,
          color: isOn ? Colors.green.shade700 : Colors.grey.shade500,
          size: 24,
        ),

        const SizedBox(width: 8),

        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),

        Text(
          isOn ? 'ON' : 'OFF',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isOn
                ? Colors.green.shade700
                : Colors.grey.shade600,
          ),
        ),
      ],
    ),
  );
}

// ==========================================================
// PROCESS INFORMATION
// ==========================================================

Widget _processInformationCard() {
  final weightLoss =
      (machine.initialWeight - machine.currentWeight).clamp(0.0, double.infinity);

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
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
        const Text(
          'Process Information',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 14),

        _processInfoRow(
          'Machine Mode',
          machine.machineMode,
        ),

        _processInfoRow(
          'Target Temperature',
          '${machine.targetTemperature.toStringAsFixed(0)}°C',
        ),

        _processInfoRow(
          'Initial Weight',
          '${machine.initialWeight.toStringAsFixed(2)} kg',
        ),

        _processInfoRow(
          'Current Weight',
          '${machine.currentWeight.toStringAsFixed(2)} kg',
        ),

        _processInfoRow(
          'Weight Loss',
          '${weightLoss.toStringAsFixed(2)} kg',
        ),
      ],
    ),
  );
}

Widget _processInfoRow(
  String label,
  String value,
) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 13,
            ),
          ),
        ),

        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );
}

  // ==========================================================
  // SETTINGS
  // ==========================================================

  Widget _buildSettingsPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Settings',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Default machine configuration.',
            style: TextStyle(
              color: Colors.grey.shade600,
            ),
          ),

          const SizedBox(height: 20),

          _controlCard(
            title: 'Current Configuration',
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                _settingRow(
                  'Target Temperature',
                  '${machine.targetTemperature.toStringAsFixed(0)}°C',
                ),

                _settingRow(
                  'Process Duration',
                  '${machine.processDuration} minutes',
                ),

                _settingRow(
                  'Machine Mode',
                  machine.machineMode,
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: machine.machineRunning
                  ? null
                  : () {
                      machine.resetSettings();

                      // Update the form fields too.
                      targetController.text =
                          machine.targetTemperature
                              .toStringAsFixed(0);

                      durationController.text =
                          machine.processDuration.toString();

                      weightController.text =
                          machine.initialWeight
                              .toStringAsFixed(2);

                      setState(() {
                        selectedMode =
                            machine.machineMode;
                      });

                      _showMessage(
                        'Settings have been reset.',
                      );
                    },
              icon: const Icon(Icons.restore),
              label: const Text('RESET SETTINGS'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  vertical: 15,
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          _controlCard(
            title: 'System Information',
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: const [
                Text(
                  'TINAPA IoT Processing Machine',
                ),

                SizedBox(height: 7),

                Text(
                  'Flutter Mobile Application',
                ),

                SizedBox(height: 7),

                Text(
                  'ESP32 Connection: Not Connected',
                ),

                SizedBox(height: 7),

                Text(
                'Database: Supabase',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // SETTING ROW
  // ==========================================================

  Widget _settingRow(
    String title,
    String value,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: Colors.grey.shade600,
              ),
            ),
          ),

          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // HELPERS
  // ==========================================================


  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .hideCurrentSnackBar();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
      ),
    );
  }
}

// ============================================================
// LINE GRAPH PAINTER
// ============================================================

class LineChartPainter extends CustomPainter {
  final List<double> values;

  LineChartPainter({
    required this.values,
  });

  @override
  void paint(
    Canvas canvas,
    Size size,
  ) {
    if (values.length < 2) return;

    // --------------------------------------------------------
    // GRID
    // --------------------------------------------------------

    final gridPaint = Paint()
      ..color = Colors.grey.shade200
      ..strokeWidth = 1;

    for (int i = 1; i < 5; i++) {
      final y = size.height * i / 5;

      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        gridPaint,
      );
    }

    // --------------------------------------------------------
    // MIN / MAX
    // --------------------------------------------------------

    double minValue =
        values.reduce((a, b) => a < b ? a : b);

    double maxValue =
        values.reduce((a, b) => a > b ? a : b);

    if ((maxValue - minValue).abs() < 0.001) {
      maxValue += 1;
      minValue -= 1;
    }

    final range = maxValue - minValue;

    // --------------------------------------------------------
    // LINE
    // --------------------------------------------------------

    final linePaint = Paint()
      ..color = const Color(0xFF0F766E)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();

    for (int i = 0; i < values.length; i++) {
      final x = i == 0
          ? 0.0
          : size.width *
              i /
              (values.length - 1);

      final normalized =
          (values[i] - minValue) / range;

      final y =
          size.height -
          (normalized * size.height);

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(
      path,
      linePaint,
    );

    // --------------------------------------------------------
    // POINTS
    // --------------------------------------------------------

    final pointPaint = Paint()
      ..color = const Color(0xFF0F766E)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < values.length; i++) {
      final x = i == 0
          ? 0.0
          : size.width *
              i /
              (values.length - 1);

      final normalized =
          (values[i] - minValue) / range;

      final y =
          size.height -
          (normalized * size.height);

      canvas.drawCircle(
        Offset(x, y),
        3,
        pointPaint,
      );
    }
  }

  @override
  bool shouldRepaint(
    covariant LineChartPainter oldDelegate,
  ) {
    if (oldDelegate.values.length != values.length) {
      return true;
    }

    for (int i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) {
        return true;
      }
    }

    return false;
  }
}