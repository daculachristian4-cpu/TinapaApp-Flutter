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

    const settings = InitializationSettings(
      android: androidSettings,
    );

    // Initialize notifications
    await _notifications.initialize(
      settings: settings,
    );

    // Request Android notification permission
    final androidPlugin = _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    await androidPlugin?.requestNotificationsPermission();
  }

  // Notification appearance/settings
  NotificationDetails get _notificationDetails {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        'TINAPA Process Notifications',
        channelDescription:
            'Notifications for TINAPA processing machine',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
      ),
    );
  }

  // Schedule "Process Done"
  Future<void> scheduleProcessDone({
    required DateTime startTime,
    required int durationMinutes,
  }) async {
    final scheduledTime = startTime.add(
      Duration(minutes: durationMinutes),
    );

    final scheduledDate = tz.TZDateTime.from(
      scheduledTime,
      tz.local,
    );

    await _notifications.zonedSchedule(
      id: 1001,
      title: 'Process Done',
      body: 'Your tinapa processing process is complete.',
      scheduledDate: scheduledDate,
      notificationDetails: _notificationDetails,
      androidScheduleMode:
          AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  // Cancel scheduled "Process Done"
  Future<void> cancelProcessDone() async {
    await _notifications.cancel(
      id: 1001,
    );
  }

  // Show "Process Stopped"
  Future<void> showProcessStopped() async {
    await _notifications.show(
      id: 1002,
      title: 'Process Stopped',
      body: 'The tinapa processing process was stopped.',
      notificationDetails: _notificationDetails,
    );
  }

  // Show "Process Done" immediately
  Future<void> showProcessDone() async {
    await _notifications.show(
      id: 1001,
      title: 'Process Done',
      body: 'Your tinapa processing process is complete.',
      notificationDetails: _notificationDetails,
    );
  }
}