import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class Esp32Service {
  //====================================================
  // ESP32 CONFIGURATION
  //====================================================

  static const String baseUrl = 'http://172.20.10.3';

  static const Duration requestTimeout = Duration(seconds: 5);

  //====================================================
  // HEATER TIMER CONFIGURATION
  //====================================================

  static const int defaultDryingDuration = 900;

  static const int minimumDryingDuration = 1;

  static const int maximumDryingDuration = 18000;

  static const int manualHeaterDuration = 900;

  static const double dryingTargetTemperature = 65.0;

  static const double coolingTargetTemperature = 35.0;

  static const double safetyCoolingTargetTemperature = 30.0;

  static const double heaterFaultTemperature = 110.0;

  //====================================================
  // SUPPORTED HEATER TIMER MODES
  //====================================================

  static const Set<String> supportedTimerModes = {
    'STANDBY',
    'MANUAL',
    'WAITING',
    'DRYING',
    'COOLING',
    'FAULT',
    'DONE',
  };

  //====================================================
  // API TOKEN
  //====================================================

  String get _token => dotenv.env['ESP32_API_TOKEN'] ?? '';

  Map<String, String> get _headers => {
    'X-API-Token': _token,
    'Accept': 'application/json',
  };

  //====================================================
  // TOKEN VALIDATION
  //====================================================

  void _checkToken() {
    if (_token.trim().isEmpty) {
      throw Exception('ESP32 API token is missing from .env.');
    }
  }

  //====================================================
  // URI BUILDER
  //====================================================

  Uri _buildUri(String path) {
    return Uri.parse('$baseUrl$path');
  }

  //====================================================
  // JSON RESPONSE DECODER
  //====================================================

  Map<String, dynamic> _decodeResponse(String responseBody) {
    if (responseBody.trim().isEmpty) {
      return {};
    }

    try {
      final decoded = jsonDecode(responseBody);

      if (decoded is Map<String, dynamic>) {
        return decoded;
      }

      throw const FormatException('Invalid ESP32 response format.');
    } on FormatException {
      throw Exception('ESP32 returned invalid JSON.');
    }
  }

  //====================================================
  // HTTP ERROR HANDLER
  //====================================================

  Never _throwHttpError(int statusCode, Map<String, dynamic> data) {
    final message = data['message']?.toString();

    switch (statusCode) {
      case 400:
        throw Exception(message ?? 'Bad request sent to ESP32.');

      case 401:
      case 403:
        throw Exception(message ?? 'ESP32 API authentication failed.');

      case 404:
        throw Exception('ESP32 API endpoint was not found.');

      case 409:
        throw Exception(message ?? 'ESP32 rejected the command.');

      case 500:
        throw Exception(message ?? 'ESP32 internal server error.');

      default:
        throw Exception(message ?? 'ESP32 HTTP error: $statusCode');
    }
  }

  //====================================================
  // NETWORK ERROR HANDLER
  //====================================================

  Exception _connectionError(Object error) {
    if (error is TimeoutException) {
      return Exception(
        'ESP32 connection timeout. '
        'Check Wi-Fi connection.',
      );
    }

    if (error is SocketException || error is http.ClientException) {
      return Exception(
        'Cannot connect to ESP32. '
        'Check Wi-Fi and IP address.',
      );
    }

    return Exception('ESP32 communication error: $error');
  }

  //====================================================
  // VALIDATE CORE MACHINE STATUS
  //====================================================

  void _validateMachineStatus(Map<String, dynamic> status) {
    const requiredBooleanFields = [
      'systemRunning',
      'automaticProcessActive',
      'heaterRunning',
      'heaterFault',
      'heaterStatusReceived',
      'heaterAutoMode',
      'c100ControllerPower',
      'fanRunning',
      'exhaustRunning',
      'temperatureReceived',
      'temperatureSensorError',
      'weightReceived',
      'normalCoolingActive',
      'safetyCoolingActive',
    ];

    for (final field in requiredBooleanFields) {
      if (status[field] is! bool) {
        throw Exception(
          'ESP32 returned an incomplete status '
          'response. Missing or invalid field: $field',
        );
      }
    }
  }

  //====================================================
  // GET MACHINE STATUS
  //====================================================

  Future<Map<String, dynamic>> getStatus() async {
    _checkToken();

    try {
      final response = await http
          .get(_buildUri('/api/status'), headers: _headers)
          .timeout(requestTimeout);

      Map<String, dynamic> data = {};

      try {
        data = _decodeResponse(response.body);
      } catch (_) {
        if (response.statusCode == 200) {
          rethrow;
        }
      }

      if (response.statusCode != 200) {
        _throwHttpError(response.statusCode, data);
      }

      // Validate required machine status fields.
      // Missing relay states must not be assumed OFF.

      _validateMachineStatus(data);

      return data;
    } on TimeoutException catch (e) {
      throw _connectionError(e);
    } on SocketException catch (e) {
      throw _connectionError(e);
    } on http.ClientException catch (e) {
      throw _connectionError(e);
    }
  }

  //====================================================
  // SEND COMMAND TO ESP32 MASTER
  //====================================================

  Future<Map<String, dynamic>> sendCommand(String command) async {
    _checkToken();

    final normalizedCommand = command.trim();

    if (normalizedCommand.isEmpty) {
      throw Exception('ESP32 command cannot be empty.');
    }

    try {
      final response = await http
          .post(
            _buildUri('/api/command'),

            headers: {..._headers, 'Content-Type': 'application/json'},

            body: jsonEncode({'command': normalizedCommand}),
          )
          .timeout(requestTimeout);

      Map<String, dynamic> data = {};

      try {
        data = _decodeResponse(response.body);
      } catch (_) {
        if (response.statusCode >= 200 && response.statusCode < 300) {
          rethrow;
        }
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        _throwHttpError(response.statusCode, data);
      }

      // Require explicit success confirmation.
      // An HTTP 200 response alone is insufficient.

      if (data['success'] != true) {
        throw Exception(
          data['message']?.toString() ??
              'ESP32 command execution '
                  'is unconfirmed.',
        );
      }

      return data;
    } on TimeoutException {
      throw Exception(
        'ESP32 command timeout. '
        'Command execution is unconfirmed. '
        'Check the actual machine status.',
      );
    } on SocketException catch (e) {
      throw _connectionError(e);
    } on http.ClientException catch (e) {
      throw _connectionError(e);
    }
  }

  //====================================================
  // CHECK ESP32 CONNECTION
  //====================================================

  Future<bool> checkConnection() async {
    try {
      await getStatus();

      return true;
    } catch (_) {
      return false;
    }
  }

  //====================================================
  // SYSTEM ON
  //====================================================

  Future<Map<String, dynamic>> prepareDrying(double target, int seconds) {
    if (!target.isFinite ||
        target < 30 ||
        target >= heaterFaultTemperature ||
        seconds < minimumDryingDuration ||
        seconds > maximumDryingDuration) {
      throw ArgumentError(
        'Invalid MAX6675 readiness target or drying duration.',
      );
    }
    return sendCommand('prepare_drying:$target:$seconds');
  }

  Future<Map<String, dynamic>> cancelPreparation() =>
      sendCommand('cancel_preparation');

  Future<Map<String, dynamic>> systemON() {
    return sendCommand('system_on');
  }

  //====================================================
  // SYSTEM OFF
  //====================================================

  // The updated Master may reject normal shutdown
  // if the heater is active or cooling is incomplete.
  //
  // Always retrieve status after sending this command.
  // Do not assume that all relays are OFF.

  Future<Map<String, dynamic>> systemOFF() {
    return sendCommand('system_off');
  }

  //====================================================
  // AUTOMATIC PROCESS START
  //====================================================

  Future<Map<String, dynamic>> automaticProcessStart({
    int dryingDurationSeconds = defaultDryingDuration,
  }) {
    if (dryingDurationSeconds < minimumDryingDuration ||
        dryingDurationSeconds > maximumDryingDuration) {
      throw Exception(
        'Drying duration must be between '
        '1 second and 300 minutes.',
      );
    }

    // Example:
    //
    // automatic_process_start:900
    //
    // The ESP32 Master controls the actual
    // automatic drying countdown.

    return sendCommand('automatic_process_start:$dryingDurationSeconds');
  }

  //====================================================
  // AUTOMATIC PROCESS COMPLETE
  //====================================================

  Future<Map<String, dynamic>> automaticProcessComplete() {
    // Master accepts this only after drying
    // and final cooling requirements are met.

    return sendCommand('automatic_process_complete');
  }

  //====================================================
  // START FINAL COOLING
  //====================================================

  Future<Map<String, dynamic>> startFinalCooling() {
    // Master disables heater power and enables
    // Fan and Exhaust for final cooling.

    return sendCommand('start_final_cooling');
  }

  //====================================================
  // C100FK02 POWER RELAY
  //====================================================

  Future<Map<String, dynamic>> heaterRelayON() {
    // This command cannot restart a completed
    // automatic drying or cooling session.

    return sendCommand('heater_relay_on');
  }

  Future<Map<String, dynamic>> heaterRelayOFF() {
    return sendCommand('heater_relay_off');
  }

  //====================================================
  // MANUAL HEATER CONTROL
  //====================================================

  Future<Map<String, dynamic>> heaterON() {
    // Starts the fifteen-minute manual heater timer.
    // Master controls remaining time.

    return sendCommand('heater_on');
  }

  Future<Map<String, dynamic>> heaterOFF() {
    // During Automatic Mode, the updated Master
    // turns OFF the heater and begins cooling.

    return sendCommand('heater_off');
  }

  //====================================================
  // AUTOMATIC HEATER COMPATIBILITY
  //====================================================

  Future<Map<String, dynamic>> heaterAuto65() {
    // Acknowledges an active automatic heater session.
    // Does not change the actual C100FK02 setpoint.

    return sendCommand('heater_auto_65');
  }

  // Retained for compatibility with existing code.
  // Does not set the operating temperature to 90 C.

  Future<Map<String, dynamic>> heaterAuto90() {
    return sendCommand('heater_auto_90');
  }

  //====================================================
  // FAN CONTROL
  //====================================================

  Future<Map<String, dynamic>> fanON() {
    return sendCommand('fan_on');
  }

  Future<Map<String, dynamic>> fanOFF() {
    return sendCommand('fan_off');
  }

  Future<Map<String, dynamic>> fanToggle() {
    return sendCommand('fan_toggle');
  }

  //====================================================
  // EXHAUST CONTROL
  //====================================================

  Future<Map<String, dynamic>> exhaustON() {
    return sendCommand('exhaust_on');
  }

  Future<Map<String, dynamic>> exhaustOFF() {
    return sendCommand('exhaust_off');
  }

  //====================================================
  // STATUS VALUE HELPERS
  //====================================================

  bool _boolValue(Map<String, dynamic> status, String key) {
    return status[key] == true;
  }

  double? _doubleValue(Map<String, dynamic> status, String key) {
    final value = status[key];

    if (value is num) {
      final result = value.toDouble();

      if (result.isFinite) {
        return result;
      }
    }

    return null;
  }

  int? _intValue(
    Map<String, dynamic> status,
    String key, {
    required int minimum,
    required int maximum,
  }) {
    final value = status[key];

    if (value is! num || !value.isFinite) {
      return null;
    }

    final result = value.toInt();

    // Reject non-integer timer values.

    if (result != value || result < minimum || result > maximum) {
      return null;
    }

    return result;
  }

  //====================================================
  // FORMAT TIMER VALUE
  //====================================================

  String formatSeconds(int seconds) {
    final safeSeconds = seconds < 0 ? 0 : seconds;

    final minutes = safeSeconds ~/ 60;

    final remaining = safeSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${remaining.toString().padLeft(2, '0')}';
  }

  //====================================================
  // WIFI STATUS
  //====================================================

  bool isWiFiConnected(Map<String, dynamic> status) {
    return _boolValue(status, 'wifiConnected');
  }

  String? getIpAddress(Map<String, dynamic> status) {
    final ip = status['ip'];

    if (ip is String && ip.trim().isNotEmpty) {
      return ip;
    }

    return null;
  }

  //====================================================
  // SYSTEM STATUS
  //====================================================

  bool isSystemRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'systemRunning');
  }

  bool isAutomaticProcessActive(Map<String, dynamic> status) {
    return _boolValue(status, 'automaticProcessActive');
  }

  String getStartSource(Map<String, dynamic> status) {
    return status['startSource']?.toString() ?? 'NONE';
  }

  //====================================================
  // HEATER STATUS
  //====================================================

  bool isC100ControllerPowered(Map<String, dynamic> status) {
    return _boolValue(status, 'c100ControllerPower');
  }

  bool isHeaterRunning(Map<String, dynamic> status) {
    // This represents the reported power relay state,
    // not direct heating-element feedback.

    return _boolValue(status, 'heaterRunning');
  }

  bool hasHeaterFault(Map<String, dynamic> status) {
    return _boolValue(status, 'heaterFault');
  }

  bool hasHeaterStatus(Map<String, dynamic> status) {
    return _boolValue(status, 'heaterStatusReceived');
  }

  bool isHeaterAutoMode(Map<String, dynamic> status) {
    return _boolValue(status, 'heaterAutoMode');
  }

  String getHeaterFaultReason(Map<String, dynamic> status) {
    return status['heaterFaultReason']?.toString() ?? 'UNKNOWN';
  }

  //====================================================
  // MANUAL HEATER TIMER STATUS
  //====================================================

  bool isManualHeaterTimerActive(Map<String, dynamic> status) {
    return _boolValue(status, 'manualC100TimerActive');
  }

  bool isManualHeaterTimerFinished(Map<String, dynamic> status) {
    return _boolValue(status, 'manualHeaterTimerFinished');
  }

  // Strict timer validation.
  // Returns null if the actual timer data is unavailable.

  int? getValidManualHeaterRemainingSeconds(Map<String, dynamic> status) {
    return _intValue(
      status,
      'manualC100RemainingSeconds',

      minimum: 0,

      maximum: manualHeaterDuration,
    );
  }

  // Retained for existing Flutter compatibility.
  // Use the strict nullable version for live displays.

  int getManualHeaterRemainingSeconds(Map<String, dynamic> status) {
    return getValidManualHeaterRemainingSeconds(status) ?? 0;
  }

  String getFormattedManualHeaterTime(Map<String, dynamic> status) {
    if (!isSystemRunning(status)) {
      return 'STANDBY';
    }

    final remaining = getValidManualHeaterRemainingSeconds(status);

    if (remaining == null) {
      return '--:--';
    }

    if (isManualHeaterTimerFinished(status)) {
      return '00:00';
    }

    if (!isManualHeaterTimerActive(status)) {
      return 'STANDBY';
    }

    return formatSeconds(remaining);
  }

  //====================================================
  // AUTOMATIC DRYING TIMER STATUS
  //====================================================

  bool isDryingTimerStarted(Map<String, dynamic> status) {
    return _boolValue(status, 'dryingTimerStarted');
  }

  bool isDryingTimerFinished(Map<String, dynamic> status) {
    return _boolValue(status, 'dryingTimerFinished');
  }

  //====================================================
  // CONFIGURED DRYING DURATION
  //====================================================

  int? getDryingDurationSeconds(Map<String, dynamic> status) {
    return _intValue(
      status,
      'dryingDurationSeconds',

      minimum: minimumDryingDuration,

      maximum: maximumDryingDuration,
    );
  }

  //====================================================
  // ACTUAL REMAINING DRYING SECONDS
  //====================================================

  int? getDryingRemainingSeconds(Map<String, dynamic> status) {
    final duration = getDryingDurationSeconds(status);

    final remaining = _intValue(
      status,
      'dryingRemainingSeconds',

      minimum: 0,

      maximum: maximumDryingDuration,
    );

    if (duration == null || remaining == null || remaining > duration) {
      return null;
    }

    return remaining;
  }

  //====================================================
  // VALIDATE AUTOMATIC DRYING TIMER
  //====================================================

  bool hasDryingTimerData(Map<String, dynamic> status) {
    if (!isSystemRunning(status) || !isAutomaticProcessActive(status)) {
      return false;
    }

    if (status['dryingTimerStarted'] is! bool ||
        status['dryingTimerFinished'] is! bool) {
      return false;
    }

    final duration = getDryingDurationSeconds(status);

    final remaining = getDryingRemainingSeconds(status);

    if (duration == null || remaining == null) {
      return false;
    }

    if (isDryingTimerFinished(status) &&
        (!isDryingTimerStarted(status) || remaining != 0)) {
      return false;
    }

    if (!isDryingTimerStarted(status) && remaining != duration) {
      return false;
    }

    return true;
  }

  //====================================================
  // FORMATTED AUTOMATIC DRYING TIME
  //====================================================

  String getFormattedDryingTime(Map<String, dynamic> status) {
    if (!hasDryingTimerData(status)) {
      return '--:--';
    }

    final remaining = getDryingRemainingSeconds(status);

    if (remaining == null) {
      return '--:--';
    }

    return formatSeconds(remaining);
  }

  //====================================================
  // AUTOMATIC DRYING PROGRESS
  //====================================================

  double? getDryingProgress(Map<String, dynamic> status) {
    if (!hasDryingTimerData(status)) {
      return null;
    }

    final duration = getDryingDurationSeconds(status);

    final remaining = getDryingRemainingSeconds(status);

    if (duration == null || duration <= 0 || remaining == null) {
      return null;
    }

    return ((duration - remaining) / duration).clamp(0.0, 1.0).toDouble();
  }

  //====================================================
  // DRYING TARGET TEMPERATURE
  //====================================================

  double? getDryingTargetTemperature(Map<String, dynamic> status) {
    final temperature = _doubleValue(status, 'dryingTargetTemperature');

    if (temperature == null ||
        temperature <= 0 ||
        temperature >= heaterFaultTemperature) {
      return null;
    }

    return temperature;
  }

  //====================================================
  // UNIFIED HEATER TIMER MODE
  //====================================================

  String getHeaterTimerMode(Map<String, dynamic> status) {
    final mode = status['heaterTimerMode']?.toString();

    if (mode == null || !supportedTimerModes.contains(mode)) {
      return 'UNKNOWN';
    }

    return mode;
  }

  //====================================================
  // UNIFIED HEATER REMAINING SECONDS
  //====================================================

  int? getHeaterRemainingSeconds(Map<String, dynamic> status) {
    final mode = getHeaterTimerMode(status);

    if (mode == 'UNKNOWN') {
      return null;
    }

    final remaining = _intValue(
      status,
      'heaterRemainingSeconds',

      minimum: 0,

      maximum: maximumDryingDuration,
    );

    if (remaining == null) {
      return null;
    }

    // Manual heater timer cannot exceed fifteen minutes.

    if (mode == 'MANUAL' && remaining > manualHeaterDuration) {
      return null;
    }

    // Modes without an active countdown
    // must report zero remaining seconds.

    if ((mode == 'STANDBY' ||
            mode == 'COOLING' ||
            mode == 'FAULT' ||
            mode == 'DONE') &&
        remaining != 0) {
      return null;
    }

    return remaining;
  }

  //====================================================
  // VALIDATE UNIFIED HEATER TIMER DATA
  //====================================================

  bool hasHeaterTimerData(Map<String, dynamic> status) {
    if (!isSystemRunning(status)) {
      return false;
    }

    final mode = getHeaterTimerMode(status);

    final remaining = getHeaterRemainingSeconds(status);

    if (mode == 'UNKNOWN' || remaining == null) {
      return false;
    }

    switch (mode) {
      case 'MANUAL':
        final manualRemaining = getValidManualHeaterRemainingSeconds(status);

        return isManualHeaterTimerActive(status) &&
            isHeaterRunning(status) &&
            !hasHeaterFault(status) &&
            manualRemaining != null &&
            manualRemaining == remaining;

      case 'WAITING':
        return hasDryingTimerData(status) &&
            isHeaterRunning(status) &&
            !isDryingTimerStarted(status) &&
            !hasHeaterFault(status) &&
            getDryingRemainingSeconds(status) == remaining;

      case 'DRYING':
        return hasDryingTimerData(status) &&
            isHeaterRunning(status) &&
            isDryingTimerStarted(status) &&
            !isDryingTimerFinished(status) &&
            !hasHeaterFault(status) &&
            getDryingRemainingSeconds(status) == remaining;

      case 'COOLING':
        return isNormalCooling(status) &&
            !isHeaterRunning(status) &&
            !isC100ControllerPowered(status) &&
            !hasHeaterFault(status);

      case 'FAULT':
        return hasHeaterFault(status) || isSafetyCooling(status);

      case 'DONE':
        return isManualHeaterTimerFinished(status) &&
            !isHeaterRunning(status) &&
            !isC100ControllerPowered(status);

      case 'STANDBY':
        return !isHeaterRunning(status) &&
            !isC100ControllerPowered(status) &&
            !isManualHeaterTimerActive(status) &&
            !isAutomaticProcessActive(status) &&
            !isNormalCooling(status) &&
            !isSafetyCooling(status) &&
            !hasHeaterFault(status);

      default:
        return false;
    }
  }

  //====================================================
  // UNIFIED FORMATTED HEATER TIMER
  //====================================================

  String getFormattedHeaterTimer(Map<String, dynamic> status) {
    // Prioritize fault status.

    if (hasHeaterFault(status) || isSafetyCooling(status)) {
      return 'HEATER CUTOFF';
    }

    if (!isSystemRunning(status)) {
      return 'STANDBY';
    }

    if (!hasHeaterTimerData(status)) {
      return '--:--';
    }

    final mode = getHeaterTimerMode(status);

    final remaining = getHeaterRemainingSeconds(status);

    switch (mode) {
      case 'MANUAL':
      case 'DRYING':
        if (remaining == null) {
          return '--:--';
        }

        return formatSeconds(remaining);

      case 'WAITING':
        return 'WAITING 65Â°C';

      case 'COOLING':
        return 'COOLING';

      case 'FAULT':
        return 'HEATER CUTOFF';

      case 'DONE':
        return '00:00';

      case 'STANDBY':
        return 'STANDBY';

      default:
        return '--:--';
    }
  }

  //====================================================
  // HEATER TIMER DESCRIPTION
  //====================================================

  String getHeaterTimerDescription(Map<String, dynamic> status) {
    if (hasHeaterFault(status) || isSafetyCooling(status)) {
      return 'Heater fault - safety cooling';
    }

    if (!isSystemRunning(status)) {
      return 'Heater standby';
    }

    if (!hasHeaterTimerData(status)) {
      return 'Master timer data unavailable';
    }

    switch (getHeaterTimerMode(status)) {
      case 'MANUAL':
        return 'Manual heater countdown';

      case 'WAITING':
        return 'Waiting for chamber '
            'to reach 65Â°C';

      case 'DRYING':
        return 'Automatic drying countdown';

      case 'COOLING':
        return 'Final cooling to 35Â°C';

      case 'FAULT':
        return 'Safety cooling to 30Â°C';

      case 'DONE':
        return 'Manual heater timer finished';

      case 'STANDBY':
        return 'Heater standby';

      default:
        return 'Timer status unavailable';
    }
  }

  //====================================================
  // FAN STATUS
  //====================================================

  bool isFanRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'fanRunning');
  }

  //====================================================
  // EXHAUST STATUS
  //====================================================

  bool isExhaustRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'exhaustRunning');
  }

  // Retained for existing Flutter compatibility.

  bool isExhaustIN1Active(Map<String, dynamic> status) {
    return _boolValue(status, 'exhaustIN1Active');
  }

  //====================================================
  // NORMAL FINAL COOLING STATUS
  //====================================================

  bool isNormalCooling(Map<String, dynamic> status) {
    return _boolValue(status, 'normalCoolingActive');
  }

  bool isNormalCoolingTargetReached(Map<String, dynamic> status) {
    return _boolValue(status, 'normalCoolingTargetReached');
  }

  //====================================================
  // SAFETY COOLING STATUS
  //====================================================

  bool isSafetyCooling(Map<String, dynamic> status) {
    return _boolValue(status, 'safetyCoolingActive');
  }

  bool isSafetyCoolingTargetReached(Map<String, dynamic> status) {
    return _boolValue(status, 'safetyCoolingTargetReached');
  }

  //====================================================
  // NORMAL COOLING TARGET TEMPERATURE
  //====================================================

  double? getCoolingTargetTemperature(Map<String, dynamic> status) {
    final target = _doubleValue(status, 'coolingTargetTemperature');

    if (target == null || target < 0 || target >= dryingTargetTemperature) {
      return null;
    }

    return target;
  }

  //====================================================
  // SAFETY COOLING TARGET TEMPERATURE
  //====================================================

  double? getSafetyCoolingTargetTemperature(Map<String, dynamic> status) {
    final target = _doubleValue(status, 'safetyCoolingTargetTemperature');

    if (target == null || target < 0 || target >= dryingTargetTemperature) {
      return null;
    }

    return target;
  }

  //====================================================
  // VALIDATE REPORTED HEATER OFF STATE
  //====================================================

  bool isHeaterOffConfirmed(Map<String, dynamic> status) {
    // Software-reported relay state only.

    return status['heaterStatusReceived'] == true &&
        status['heaterRunning'] == false &&
        status['c100ControllerPower'] == false;
  }

  //====================================================
  // VALIDATE REPORTED COOLING AIRFLOW STATE
  //====================================================

  bool isCoolingAirflowActive(Map<String, dynamic> status) {
    // These are relay states, not direct
    // fan speed or airflow measurements.

    return status['fanRunning'] == true && status['exhaustRunning'] == true;
  }

  //====================================================
  // VALIDATE NORMAL FINAL COOLING
  //====================================================

  bool isNormalCoolingComplete(Map<String, dynamic> status) {
    if (!isSystemRunning(status) ||
        !isNormalCooling(status) ||
        !isNormalCoolingTargetReached(status) ||
        !isHeaterOffConfirmed(status) ||
        !isCoolingAirflowActive(status) ||
        hasHeaterFault(status) ||
        isSafetyCooling(status)) {
      return false;
    }

    final temperature = getTemperature(status);

    final target = getCoolingTargetTemperature(status);

    if (temperature == null || target == null) {
      return false;
    }

    return temperature <= target && temperature <= coolingTargetTemperature;
  }

  //====================================================
  // VALIDATE SAFETY COOLING
  //====================================================

  bool isSafetyCoolingComplete(Map<String, dynamic> status) {
    if (!isSystemRunning(status) ||
        !isSafetyCooling(status) ||
        !isSafetyCoolingTargetReached(status) ||
        !isHeaterOffConfirmed(status) ||
        !isCoolingAirflowActive(status)) {
      return false;
    }

    final temperature = getTemperature(status);

    final target = getSafetyCoolingTargetTemperature(status);

    if (temperature == null || target == null) {
      return false;
    }

    return temperature <= target &&
        temperature <= safetyCoolingTargetTemperature;
  }

  //====================================================
  // SHUTDOWN STATUS
  //====================================================

  bool isShutdownComplete(Map<String, dynamic> status) {
    return status['systemRunning'] == false &&
        status['shutdownComplete'] == true &&
        status['heaterRunning'] == false &&
        status['c100ControllerPower'] == false &&
        status['fanRunning'] == false &&
        status['exhaustRunning'] == false;
  }

  String getShutdownReason(Map<String, dynamic> status) {
    final reason = status['shutdownReason']?.toString();

    const validReasons = {
      'NONE',
      'COMPLETED',
      'STOPPED',
      'FAULT',
      'PHYSICAL_STOP',
    };

    if (reason == null || !validReasons.contains(reason)) {
      return 'UNKNOWN';
    }

    return reason;
  }

  //====================================================
  // AUTOMATIC PROCESS COMPLETION VALIDATION
  //====================================================

  bool isAutomaticProcessCompleted(Map<String, dynamic> status) {
    if (!isShutdownComplete(status) ||
        getShutdownReason(status) != 'COMPLETED' ||
        status['heaterFault'] != false ||
        !isDryingTimerFinished(status)) {
      return false;
    }

    final finalTemperature = getLastValidTemperature(status);

    return finalTemperature != null &&
        finalTemperature <= coolingTargetTemperature;
  }

  //====================================================
  // MAX6675 TEMPERATURE SENSOR STATUS
  //====================================================

  bool hasTemperatureSensorError(Map<String, dynamic> status) {
    return _boolValue(status, 'temperatureSensorError');
  }

  bool hasTemperature(Map<String, dynamic> status) {
    if (status['systemRunning'] != true ||
        status['temperatureReceived'] != true ||
        status['temperatureSensorError'] != false) {
      return false;
    }

    final temperature = _doubleValue(status, 'temperature');

    return temperature != null && temperature >= 0 && temperature <= 1023.75;
  }

  //====================================================
  // GET ACTUAL CHAMBER TEMPERATURE
  //====================================================

  double? getTemperature(Map<String, dynamic> status) {
    if (!hasTemperature(status)) {
      return null;
    }

    // Temperature is already calibrated
    // by the ESP32 Slave.
    //
    // Do not apply another temperature offset.

    return _doubleValue(status, 'temperature');
  }

  //====================================================
  // FORMATTED CHAMBER TEMPERATURE
  //====================================================

  String getFormattedTemperature(Map<String, dynamic> status) {
    if (!isSystemRunning(status)) {
      return 'No data';
    }

    if (hasTemperatureSensorError(status)) {
      return 'Sensor error';
    }

    final temperature = getTemperature(status);

    if (temperature == null) {
      return 'No data';
    }

    return '${temperature.toStringAsFixed(2)}Â°C';
  }

  //====================================================
  // HX711 LOAD CELL STATUS
  //====================================================

  String getWeightStatus(Map<String, dynamic> status) {
    final value = status['weightStatus']?.toString() ?? 'WAITING';

    if (value == 'TARE') {
      return 'TARING';
    }

    return value;
  }

  bool isWeightUnstable(Map<String, dynamic> status) {
    return getWeightStatus(status) == 'UNSTABLE';
  }

  bool isWeightTaring(Map<String, dynamic> status) {
    return getWeightStatus(status) == 'TARING';
  }

  bool hasWeightSensorError(Map<String, dynamic> status) {
    final weightStatus = getWeightStatus(status);

    return weightStatus == 'ERROR' || weightStatus == 'NO_DATA';
  }

  //====================================================
  // VALIDATE STABLE FISH WEIGHT
  //====================================================

  bool hasStableWeight(Map<String, dynamic> status) {
    if (status['systemRunning'] != true ||
        status['weightReceived'] != true ||
        getWeightStatus(status) != 'STABLE') {
      return false;
    }

    final weight = _doubleValue(status, 'weightGrams');

    return weight != null && weight.isFinite;
  }

  //====================================================
  // GET FISH WEIGHT IN GRAMS
  //====================================================

  double? getWeight(Map<String, dynamic> status) {
    // Reject unstable readings.
    //
    // Do not substitute previous weight when
    // the platform is shaking or taring.

    if (!hasStableWeight(status)) {
      return null;
    }

    return _doubleValue(status, 'weightGrams');
  }

  //====================================================
  // GET FISH WEIGHT IN KILOGRAMS
  //====================================================

  double? getWeightKilograms(Map<String, dynamic> status) {
    final weightGrams = getWeight(status);

    if (weightGrams == null) {
      return null;
    }

    // MachineState and Supabase use kilograms.

    return weightGrams / 1000.0;
  }

  //====================================================
  // FORMATTED WEIGHT IN GRAMS
  //====================================================

  String getFormattedWeightGrams(Map<String, dynamic> status) {
    if (!isSystemRunning(status)) {
      return 'No data';
    }

    if (isWeightUnstable(status)) {
      return 'Unstable';
    }

    if (isWeightTaring(status)) {
      return 'Taring...';
    }

    if (hasWeightSensorError(status)) {
      return 'Sensor error';
    }

    final weight = getWeight(status);

    if (weight == null) {
      return 'No data';
    }

    return '${weight.toStringAsFixed(2)} g';
  }

  //====================================================
  // FORMATTED WEIGHT IN KILOGRAMS
  //====================================================

  String getFormattedWeightKilograms(Map<String, dynamic> status) {
    if (!isSystemRunning(status)) {
      return 'No data';
    }

    if (isWeightUnstable(status)) {
      return 'Unstable';
    }

    if (isWeightTaring(status)) {
      return 'Taring...';
    }

    if (hasWeightSensorError(status)) {
      return 'Sensor error';
    }

    final weight = getWeightKilograms(status);

    if (weight == null) {
      return 'No data';
    }

    return '${weight.toStringAsFixed(3)} kg';
  }

  //====================================================
  // LAST VALID TEMPERATURE SNAPSHOT
  //====================================================

  double? getLastValidTemperature(Map<String, dynamic> status) {
    final value = _doubleValue(status, 'lastValidTemperature');

    if (value == null || value < 0 || value > 1023.75) {
      return null;
    }

    // Historical value only.
    // Never use this as a live sensor measurement.

    return value;
  }

  //====================================================
  // LAST STABLE WEIGHT SNAPSHOT - GRAMS
  //====================================================

  double? getLastStableWeightGrams(Map<String, dynamic> status) {
    final value = _doubleValue(status, 'lastStableWeightGrams');

    if (value == null || value < 0) {
      return null;
    }

    // Historical value only.

    return value;
  }

  //====================================================
  // LAST STABLE WEIGHT SNAPSHOT - KILOGRAMS
  //====================================================

  double? getLastStableWeightKilograms(Map<String, dynamic> status) {
    final value = getLastStableWeightGrams(status);

    if (value == null) {
      return null;
    }

    return value / 1000.0;
  }

  //====================================================
  // RED LED STATUS
  //====================================================

  bool isRedLEDOn(Map<String, dynamic> status) {
    if (status['redLED'] is bool) {
      return status['redLED'] == true;
    }

    return status['systemRunning'] == false;
  }

  //====================================================
  // GREEN LED STATUS
  //====================================================

  bool isGreenLEDOn(Map<String, dynamic> status) {
    if (status['greenLED'] is bool) {
      return status['greenLED'] == true;
    }

    return isSystemRunning(status);
  }
}
