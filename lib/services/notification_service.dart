
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();

  static final NotificationService instance =
      NotificationService._();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  static const String _channelId = 'tinapa_process_channel';

  static const String _channelName =
      'TINAPA Machine Notifications';

  static const String _channelDescription =
      'Smart processing updates and machine activity notifications.';

  static const int _processDoneId = 1001;
  static const int _processStoppedId = 1002;

  static const Color _tinapaColor = Color(0xFF0F766E);

  // ==========================================================
  // INITIALIZATION
  // ==========================================================

  Future<void> init() async {
    // Initialize timezone.
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Manila'));

    // Android initialization.
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );

    const settings = InitializationSettings(
      android: androidSettings,
    );

    await _notifications.initialize(
      settings: settings,
    );

    // Create notification channel and request permission.
    final androidPlugin = _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
    );

    await androidPlugin?.requestNotificationsPermission();
  }

  // ==========================================================
  // CUSTOM NOTIFICATION
  // ==========================================================

  NotificationDetails _buildNotification({
    required String title,
    required String body,
    required String summary,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        color: _tinapaColor,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.status,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText: summary,
          htmlFormatContentTitle: false,
          htmlFormatBigText: false,
        ),
      ),
    );
  }

  // ==========================================================
  // SCHEDULE PROCESS DONE
  // ==========================================================

  Future<void> scheduleProcessDone({
    required DateTime startTime,
    required int durationSeconds,
  }) async {
    final scheduledTime = startTime.add(
      Duration(seconds: durationSeconds),
    );

    final scheduledDate = tz.TZDateTime.from(
      scheduledTime,
      tz.local,
    );

    await _notifications.zonedSchedule(
      id: _processDoneId,
      title: 'TINAPA Processing Completed',
      body:
          'Your scheduled processing time has finished. '
          'Please check your machine and processing status.',
      scheduledDate: scheduledDate,
      notificationDetails: _buildNotification(
        title: 'TINAPA Processing Completed',
        body:
            'Your scheduled processing time has finished. '
            'Please check your machine and processing status.',
        summary: 'PROCESS UPDATE',
      ),
      androidScheduleMode:
          AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  // ==========================================================
  // CANCEL SCHEDULED PROCESS DONE
  // ==========================================================

  Future<void> cancelProcessDone() async {
    await _notifications.cancel(
      id: _processDoneId,
    );
  }

  // ==========================================================
  // PROCESS STOPPED
  // ==========================================================

  Future<void> showProcessStopped({
    required DateTime stopTime,
    required int durationSeconds,
    required double finalTemperature,
    required double finalWeight,
    required double weightLoss,
  }) async {
    final time = _formatTime(stopTime);
    final duration = _formatDuration(durationSeconds);

    final body = '''
Your TINAPA processing operation has been stopped.

TIME STOPPED
$time

PROCESSING DURATION
$duration

FINAL TEMPERATURE
${finalTemperature.toStringAsFixed(1)} °C

FINAL FISH WEIGHT
${finalWeight.toStringAsFixed(2)} kg

TOTAL WEIGHT LOSS
${weightLoss.toStringAsFixed(2)} kg

Please review the machine status before starting another process.
''';

    await _notifications.show(
      id: _processStoppedId,
      title: 'Processing Stopped',
      body: body,
      notificationDetails: _buildNotification(
        title: 'Processing Stopped',
        body: body,
        summary: 'TINAPA MACHINE UPDATE',
      ),
    );
  }

  // ==========================================================
  // PROCESS COMPLETED
  // ==========================================================

  Future<void> showProcessDone({
    required DateTime endTime,
    required int durationSeconds,
    required double finalTemperature,
    required double finalWeight,
    required double weightLoss,
  }) async {
    final time = _formatTime(endTime);
    final duration = _formatDuration(durationSeconds);

    final body = '''
Congratulations! Your TINAPA processing operation has been completed successfully.

TIME COMPLETED
$time

TOTAL PROCESSING DURATION
$duration

FINAL TEMPERATURE
${finalTemperature.toStringAsFixed(1)} °C

FINAL FISH WEIGHT
${finalWeight.toStringAsFixed(2)} kg

TOTAL WEIGHT LOSS
${weightLoss.toStringAsFixed(2)} kg

Your machine is ready for inspection.
''';

    await _notifications.show(
      id: _processDoneId,
      title: 'Processing Completed Successfully!',
      body: body,
      notificationDetails: _buildNotification(
        title: 'Processing Completed Successfully!',
        body: body,
        summary: 'TINAPA PROCESS COMPLETE',
      ),
    );
  }

  // ==========================================================
  // TIME FORMAT
  // ==========================================================

  String _formatTime(DateTime time) {
    final localTime = time.toLocal();

    final hour = localTime.hour % 12 == 0
        ? 12
        : localTime.hour % 12;

    final minute = localTime.minute
        .toString()
        .padLeft(2, '0');

    final second = localTime.second
        .toString()
        .padLeft(2, '0');

    final period = localTime.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute:$second $period';
  }

  // ==========================================================
  // DURATION FORMAT
  // ==========================================================

  String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remainingSeconds = seconds % 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m '
          '${remainingSeconds.toString().padLeft(2, '0')}s';
    }

    return '${minutes}m '
        '${remainingSeconds.toString().padLeft(2, '0')}s';
  }
}
