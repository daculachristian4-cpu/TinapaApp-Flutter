import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  //============================================================
  // NOTIFICATION CONFIGURATION
  //============================================================

  static const String _channelId = 'tinapa_process_channel';

  static const String _channelName = 'TINAPA Machine Notifications';

  static const String _channelDescription =
      'Official notifications for machine operations, '
      'processing activities, and safety alerts.';

  static const int _processDoneId = 1001;
  static const int _processStoppedId = 1002;
  static const int _heaterFaultId = 1003;

  static const String _timezoneName = 'Asia/Manila';

  bool _initialized = false;

  //============================================================
  // INITIALIZATION
  //============================================================

  Future<void> init() async {
    if (_initialized) return;

    try {
      // Initialize timezone database.
      tz.initializeTimeZones();

      tz.setLocalLocation(tz.getLocation(_timezoneName));

      // Android initialization.
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );

      const settings = InitializationSettings(android: androidSettings);

      await _notifications.initialize(settings: settings);

      // Android notification channel.
      final androidPlugin = _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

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

      // Request Android notification permission.
      await androidPlugin?.requestNotificationsPermission();

      _initialized = true;
    } catch (e) {
      _initialized = false;

      throw Exception('Notification initialization failed: $e');
    }
  }

  //============================================================
  // CHECK INITIALIZATION
  //============================================================

  Future<void> _ensureInitialized() async {
    if (!_initialized) {
      await init();
    }
  }

  //============================================================
  // NOTIFICATION DETAILS
  //============================================================

  NotificationDetails _buildNotification({
    required String title,
    required String body,
    required String summary,
    Importance importance = Importance.high,
    Priority priority = Priority.high,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,

        importance: importance,
        priority: priority,

        playSound: true,
        enableVibration: true,
        showWhen: true,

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

  //============================================================
  // FORMAT TIME
  //============================================================

  String _formatTime(DateTime time) {
    final localTime = time.toLocal();

    final hour = localTime.hour % 12 == 0 ? 12 : localTime.hour % 12;

    final minute = localTime.minute.toString().padLeft(2, '0');

    final second = localTime.second.toString().padLeft(2, '0');

    final period = localTime.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute:$second $period';
  }

  //============================================================
  // FORMAT DATE
  //============================================================

  String _formatDate(DateTime date) {
    final localDate = date.toLocal();

    final month = localDate.month.toString().padLeft(2, '0');
    final day = localDate.day.toString().padLeft(2, '0');

    return '${localDate.year}-$month-$day';
  }

  //============================================================
  // FORMAT DURATION
  //============================================================

  String _formatDuration(int seconds) {
    final safeSeconds = seconds < 0 ? 0 : seconds;

    final hours = safeSeconds ~/ 3600;
    final minutes = (safeSeconds % 3600) ~/ 60;
    final remainingSeconds = safeSeconds % 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m '
          '${remainingSeconds.toString().padLeft(2, '0')}s';
    }

    if (minutes > 0) {
      return '${minutes}m '
          '${remainingSeconds.toString().padLeft(2, '0')}s';
    }

    return '${remainingSeconds}s';
  }

  //============================================================
  // FORMAT TEMPERATURE
  //============================================================

  String _formatTemperature(double temperature) {
    if (!temperature.isFinite) return 'Unavailable';

    return '${temperature.toStringAsFixed(1)} °C';
  }

  //============================================================
  // FORMAT WEIGHT
  //============================================================

  String _formatWeight(double weight) {
    if (!weight.isFinite) return 'Unavailable';

    return '${weight.toStringAsFixed(2)} kg';
  }

  //============================================================
  // CANCEL PROCESS COMPLETED NOTIFICATION
  //============================================================

  Future<void> cancelProcessDone() async {
    await _ensureInitialized();

    await _notifications.cancel(id: _processDoneId);
  }

  //============================================================
  // CANCEL PROCESS STOPPED NOTIFICATION
  //============================================================

  Future<void> cancelProcessStopped() async {
    await _ensureInitialized();

    await _notifications.cancel(id: _processStoppedId);
  }

  //============================================================
  // CANCEL HEATER FAULT NOTIFICATION
  //============================================================

  Future<void> cancelHeaterFault() async {
    await _ensureInitialized();

    await _notifications.cancel(id: _heaterFaultId);
  }

  //============================================================
  // SCHEDULE PROCESS COMPLETION
  //============================================================

  Future<void> scheduleProcessDone({
    required DateTime startTime,
    required int durationSeconds,
  }) async {
    await _ensureInitialized();

    final scheduledTime = startTime.add(Duration(seconds: durationSeconds));

    final scheduledDate = tz.TZDateTime.from(scheduledTime, tz.local);

    // Do not schedule a notification in the past.
    if (!scheduledDate.isAfter(tz.TZDateTime.now(tz.local))) {
      return;
    }

    const title = 'Processing Schedule Reached';

    const body =
        'The scheduled processing duration has elapsed. '
        'Please review the machine status and verify the '
        'current processing stage.';

    await _notifications.zonedSchedule(
      id: _processDoneId,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: _buildNotification(
        title: title,
        body: body,
        summary: 'PROCESS SCHEDULE UPDATE',
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  //============================================================
  // PROCESS COMPLETED
  //============================================================

  Future<void> showPreparationPrompt({required String title, required String body}) async {
    await _ensureInitialized();
    await _notifications.show(
      id: 1004,
      title: title,
      body: body,
      notificationDetails: _buildNotification(
        title: title, body: body, summary: 'TINAPA | PREPARATION',
      ),
    );
  }

  Future<void> showProcessDone({
    required DateTime endTime,
    required int durationSeconds,
    required double finalTemperature,
    required double finalWeight,
    required double weightLoss,
  }) async {
    await _ensureInitialized();

    await cancelProcessDone();

    final time = _formatTime(endTime);
    final date = _formatDate(endTime);
    final duration = _formatDuration(durationSeconds);

    final body =
        '''
TINAPA PROCESSING COMPLETED

The processing operation has been completed successfully.

PROCESS DETAILS
Date: $date
Completion Time: $time
Total Duration: $duration

FINAL MEASUREMENTS
Temperature: ${_formatTemperature(finalTemperature)}
Final Fish Weight: ${_formatWeight(finalWeight)}
Total Weight Loss: ${_formatWeight(weightLoss)}

STATUS
COMPLETED

The machine is ready for inspection.
''';

    const title = 'Processing Completed';

    await _notifications.show(
      id: _processDoneId,
      title: title,
      body: body,
      notificationDetails: _buildNotification(
        title: title,
        body: body,
        summary: 'TINAPA MACHINE | PROCESS COMPLETED',
        importance: Importance.max,
        priority: Priority.high,
      ),
    );
  }

  //============================================================
  // PROCESS STOPPED
  //============================================================

  Future<void> showProcessStopped({
    required DateTime stopTime,
    required int durationSeconds,
    required double finalTemperature,
    required double finalWeight,
    required double weightLoss,
  }) async {
    await _ensureInitialized();

    await cancelProcessDone();

    final time = _formatTime(stopTime);
    final date = _formatDate(stopTime);
    final duration = _formatDuration(durationSeconds);

    final body =
        '''
TINAPA PROCESSING STOPPED

The processing operation has been manually stopped.

PROCESS DETAILS
Date: $date
Stop Time: $time
Elapsed Duration: $duration

FINAL MEASUREMENTS
Temperature: ${_formatTemperature(finalTemperature)}
Final Fish Weight: ${_formatWeight(finalWeight)}
Total Weight Loss: ${_formatWeight(weightLoss)}

STATUS
STOPPED

Please inspect the machine before initiating another operation.
''';

    const title = 'Processing Stopped';

    await _notifications.show(
      id: _processStoppedId,
      title: title,
      body: body,
      notificationDetails: _buildNotification(
        title: title,
        body: body,
        summary: 'TINAPA MACHINE | PROCESS STOPPED',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
  }

  //============================================================
  // HEATER FAULT ALERT
  //============================================================

  Future<void> showHeaterFault({
    required DateTime detectedTime,
    double? temperature,
  }) async {
    await _ensureInitialized();

    final time = _formatTime(detectedTime);
    final date = _formatDate(detectedTime);

    final temperatureText = temperature != null && temperature.isFinite
        ? _formatTemperature(temperature)
        : 'Unavailable';

    final body =
        '''
HEATER SAFETY FAULT DETECTED

An abnormal heater condition has been detected by the machine monitoring system.

FAULT DETAILS
Date: $date
Detection Time: $time
Temperature: $temperatureText

SAFETY RESPONSE
Heater: OFF
Fan: ON
Exhaust: ON
Safety Cooling: ACTIVE

REQUIRED ACTION
Do not restart the heater.
Allow the machine to complete its safety cooling procedure.
Inspect the heater and control system before resetting the fault.

STATUS
FAULT - SAFETY COOLING
''';

    const title = 'Critical: Heater Safety Fault';

    await _notifications.show(
      id: _heaterFaultId,
      title: title,
      body: body,
      notificationDetails: _buildNotification(
        title: title,
        body: body,
        summary: 'TINAPA MACHINE | SAFETY ALERT',
        importance: Importance.max,
        priority: Priority.max,
      ),
    );
  }
}
