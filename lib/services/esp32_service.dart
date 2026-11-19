import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class Esp32Service {
  //====================================================
  // ESP32 CONFIGURATION
  //====================================================

  static const String baseUrl = 'http://192.168.18.29';

  static const Duration requestTimeout = Duration(seconds: 5);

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
      return Exception('ESP32 connection timeout. Check Wi-Fi connection.');
    }

    if (error is SocketException) {
      return Exception('Cannot connect to ESP32. Check Wi-Fi and IP address.');
    }

    return Exception('ESP32 communication error: $error');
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

      final data = _decodeResponse(response.body);

      if (response.statusCode != 200) {
        _throwHttpError(response.statusCode, data);
      }

      return data;
    } on TimeoutException catch (e) {
      throw _connectionError(e);
    } on SocketException catch (e) {
      throw _connectionError(e);
    }
  }

  //====================================================
  // SEND COMMAND
  //====================================================

  Future<Map<String, dynamic>> sendCommand(String command) async {
    _checkToken();

    if (command.trim().isEmpty) {
      throw Exception('ESP32 command cannot be empty.');
    }

    try {
      final response = await http
          .post(
            _buildUri('/api/command'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'command': command}),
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

      if (data['success'] == false) {
        throw Exception(data['message']?.toString() ?? 'ESP32 command failed.');
      }

      return data;
    } on TimeoutException {
      throw Exception(
        'ESP32 command timeout. Command execution is unconfirmed.',
      );
    } on SocketException catch (e) {
      throw _connectionError(e);
    }
  }

  //====================================================
  // SYSTEM CONTROL
  //====================================================

  Future<Map<String, dynamic>> systemON() {
    return sendCommand('system_on');
  }

  // Starts ESP32-managed final cooling.
  // Actual shutdown happens only after the ESP32
  // confirms the required cooling temperature.
  Future<Map<String, dynamic>> systemOFF() {
    return sendCommand('system_off');
  }

  //====================================================
  // HEATER CONTROL
  //====================================================

  Future<Map<String, dynamic>> heaterAutoTemperature(double temperature) {
    if (!temperature.isFinite || temperature <= 0 || temperature >= 95) {
      throw ArgumentError(
        'Heater target must be greater than 0°C and below 95°C.',
      );
    }

    final target = temperature
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');

    return sendCommand('heater_auto_$target');
  }

  Future<Map<String, dynamic>> heaterAuto90() {
    return sendCommand('heater_auto_90');
  }

  Future<Map<String, dynamic>> heaterAuto45() {
    return sendCommand('heater_auto_45');
  }

  Future<Map<String, dynamic>> heaterON() {
    return sendCommand('heater_on');
  }

  Future<Map<String, dynamic>> heaterOFF() {
    return sendCommand('heater_off');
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

  //====================================================
  // HUMIDIFIER CONTROL
  //====================================================

  Future<Map<String, dynamic>> humidifierON() {
    return sendCommand('humidifier_on');
  }

  Future<Map<String, dynamic>> humidifierOFF() {
    return sendCommand('humidifier_off');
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
  // STATUS HELPERS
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

  bool isSystemRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'systemRunning');
  }

  bool isHeaterRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'heaterRunning');
  }

  bool hasHeaterFault(Map<String, dynamic> status) {
    return _boolValue(status, 'heaterFault');
  }

  bool isFanRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'fanRunning');
  }

  bool isExhaustRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'exhaustRunning');
  }

  bool isHumidifierRunning(Map<String, dynamic> status) {
    return _boolValue(status, 'humidifierRunning');
  }

  bool isNormalCooling(Map<String, dynamic> status) {
    return _boolValue(status, 'normalCoolingActive');
  }

  bool isSafetyCooling(Map<String, dynamic> status) {
    return _boolValue(status, 'safetyCoolingActive');
  }

  bool isShutdownComplete(Map<String, dynamic> status) {
    return _boolValue(status, 'shutdownComplete');
  }

  bool hasTemperature(Map<String, dynamic> status) {
    return _boolValue(status, 'temperatureReceived') &&
        _doubleValue(status, 'temperature') != null;
  }

  double? getTemperature(Map<String, dynamic> status) {
    if (!hasTemperature(status)) return null;

    return _doubleValue(status, 'temperature');
  }

  double? getShutdownTemperature(Map<String, dynamic> status) {
    if (!_boolValue(status, 'shutdownTemperatureReceived')) {
      return null;
    }

    return _doubleValue(status, 'shutdownTemperature');
  }

  String getShutdownReason(Map<String, dynamic> status) {
    return status['shutdownReason']?.toString() ?? 'NONE';
  }

  double? getWeight(Map<String, dynamic> status) {
    if (!_boolValue(status, 'weightReceived')) {
      return null;
    }

    return _doubleValue(status, 'weightGrams');
  }

  double? getChamberMoisture(Map<String, dynamic> status) {
    if (!_boolValue(status, 'chamberMoistureReceived')) {
      return null;
    }

    return _doubleValue(status, 'chamberMoisture');
  }
}
