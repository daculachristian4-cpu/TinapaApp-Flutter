import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  static const String _channelId = 'tinapa_process_channel';

  Future<void> init() async {
    // Initialize timezone
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Manila'));

    // Android initialization
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );

    const settings = InitializationSettings(android: androidSettings);

    // Initialize notifications
    await _notifications.initialize(settings: settings);

    // Request Android notification permission
    final androidPlugin = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidPlugin?.requestNotificationsPermission();
  }

  // Notification appearance/settings
  NotificationDetails get _notificationDetails {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        'TINAPA Process Notifications',
        channelDescription: 'Notifications for TINAPA processing machine',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
      ),
    );
  }

  // Schedule "Process Done"
  Future<void> scheduleProcessDone({
    required DateTime startTime,
    required int durationSeconds,
  }) async {
    final scheduledTime = startTime.add(Duration(seconds: durationSeconds));

    final scheduledDate = tz.TZDateTime.from(scheduledTime, tz.local);

    await _notifications.zonedSchedule(
      id: 1001,
      title: 'Process Done',
      body: 'Your tinapa processing process is complete.',
      scheduledDate: scheduledDate,
      notificationDetails: _notificationDetails,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  // Cancel scheduled "Process Done"
  Future<void> cancelProcessDone() async {
    await _notifications.cancel(id: 1001);
  }

  // Show "Process Stopped"
  Future<void> showProcessStopped({
    required DateTime stopTime,
    required int durationSeconds,
    required double finalTemperature,
    required double finalWeight,
    required double weightLoss,
  }) async {
    final time = _formatTime(stopTime);
    final duration = _formatDuration(durationSeconds);

    await _notifications.show(
      id: 1002,
      title: 'Process Stopped',
      body:
          'Stopped at $time • '
          'Duration: $duration • '
          'Temp: ${finalTemperature.toStringAsFixed(1)}°C • '
          'Weight: ${finalWeight.toStringAsFixed(2)} kg • '
          'Loss: ${weightLoss.toStringAsFixed(2)} kg',
      notificationDetails: _notificationDetails,
    );
  }

  // Show "Process Done" immediately
  Future<void> showProcessDone({
    required DateTime endTime,
    required int durationSeconds,
    required double finalTemperature,
    required double finalWeight,
    required double weightLoss,
  }) async {
    final time = _formatTime(endTime);
    final duration = _formatDuration(durationSeconds);

    await _notifications.show(
      id: 1001,
      title: 'Process Done',
      body:
          'Finished at $time • '
          'Duration: $duration • '
          'Temp: ${finalTemperature.toStringAsFixed(1)}°C • '
          'Weight: ${finalWeight.toStringAsFixed(2)} kg • '
          'Loss: ${weightLoss.toStringAsFixed(2)} kg',
      notificationDetails: _notificationDetails,
    );
  }

  // Format time to 12-hour format
  String _formatTime(DateTime time) {
    final localTime = time.toLocal();

    final hour = localTime.hour % 12 == 0 ? 12 : localTime.hour % 12;

    final minute = localTime.minute.toString().padLeft(2, '0');

    final second = localTime.second.toString().padLeft(2, '0');

    final period = localTime.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute:$second $period';
  }

  // Format duration
  String _formatDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;

    return '${minutes}m '
        '${remainingSeconds.toString().padLeft(2, '0')}s';
  }
}
