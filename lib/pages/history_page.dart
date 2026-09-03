import 'package:flutter/material.dart';

import '../models/process_record.dart';
import '../services/machine_state.dart';

class HistoryPage extends StatelessWidget {
  final MachineState machine;

  const HistoryPage({
    super.key,
    required this.machine,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Process History',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            'Records of previous tinapa processing.',
            style: TextStyle(
              color: Colors.grey.shade600,
            ),
          ),

          const SizedBox(height: 20),

          Row(
            children: [
              Expanded(
                child: _summaryCard(
                  'Total Processes',
                  '${machine.history.length}',
                  Icons.analytics,
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: _summaryCard(
                  'Last Weight',
                  machine.history.isEmpty
                      ? '--'
                      : '${machine.history.first.finalWeight.toStringAsFixed(2)} kg',
                  Icons.scale,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          if (machine.history.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  machine.clearHistory();

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Processing history cleared.',
                      ),
                    ),
                  );
                },
                icon: const Icon(
                  Icons.delete,
                  color: Colors.red,
                ),
                label: const Text(
                  'Clear History',
                  style: TextStyle(
                    color: Colors.red,
                  ),
                ),
              ),
            ),

          const SizedBox(height: 8),

          if (machine.history.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.history,
                    size: 50,
                    color: Colors.grey.shade400,
                  ),

                  const SizedBox(height: 12),

                  Text(
                    'No processing history yet.',
                    style: TextStyle(
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            )
          else
            ...machine.history.map(
              (record) => _historyCard(record),
            ),
        ],
      ),
    );
  }

  Widget _summaryCard(
    String title,
    String value,
    IconData icon,
  ) {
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
          ),

          const SizedBox(height: 8),

          Text(
            title,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 11,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            value,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyCard(ProcessRecord record) {
    final completed = record.status == 'COMPLETED';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(17),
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
              Expanded(
                child: Text(
                  _formatDate(record.date),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: completed
                      ? Colors.green.shade100
                      : Colors.red.shade100,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  record.status,
                  style: TextStyle(
                    color: completed
                        ? Colors.green.shade800
                        : Colors.red.shade800,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const Divider(height: 20),

          _historyRow(
            'Start',
            _formatClock(record.startTime),
          ),

          _historyRow(
            'End',
            _formatClock(record.endTime),
          ),

          _historyRow(
            'Duration',
            record.durationText,
          ),

          _historyRow(
            'Target Temperature',
            '${record.targetTemperature.toStringAsFixed(0)}°C',
          ),

          _historyRow(
            'Final Temperature',
            '${record.finalTemperature.toStringAsFixed(1)}°C',
          ),

          _historyRow(
            'Initial Weight',
            '${record.initialWeight.toStringAsFixed(2)} kg',
          ),

          _historyRow(
            'Final Weight',
            '${record.finalWeight.toStringAsFixed(2)} kg',
          ),

          _historyRow(
            'Weight Loss',
            '${record.weightLoss.toStringAsFixed(2)} kg',
          ),

          _historyRow(
            'Mode',
            record.mode,
          ),
        ],
      ),
    );
  }

  Widget _historyRow(
    String title,
    String value,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 12,
              ),
            ),
          ),

          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String _formatClock(DateTime time) {
    final hour = time.hour % 12 == 0
        ? 12
        : time.hour % 12;

    final minute = time.minute.toString().padLeft(2, '0');

    final period = time.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }
}