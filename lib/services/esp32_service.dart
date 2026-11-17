import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class Esp32Service {
  static const String baseUrl = 'http://192.168.18.29';

  static const Duration requestTimeout = Duration(seconds: 5);

  String get _token => dotenv.env['ESP32_API_TOKEN'] ?? '';

  Map<String, String> get _headers => {
    'X-API-Token': _token,
    'Accept': 'application/json',
  };

  //====================================================
  // VALIDATE API TOKEN
  //====================================================

  void _checkToken() {
    if (_token.isEmpty) {
      throw Exception('ESP32 API token is missing from .env.');
    }
  }

  //====================================================
  // GET MACHINE STATUS
  //====================================================

  Future<Map<String, dynamic>> getStatus() async {
    _checkToken();

    final response = await http
        .get(Uri.parse('$baseUrl/api/status'), headers: _headers)
        .timeout(requestTimeout);

    if (response.statusCode != 200) {
      throw Exception('ESP32 status error: ${response.statusCode}');
    }

    final data = jsonDecode(response.body);

    if (data is! Map<String, dynamic>) {
      throw Exception('Invalid ESP32 response.');
    }

    return data;
  }

  //====================================================
  // SEND COMMAND
  //====================================================

  Future<Map<String, dynamic>> sendCommand(String command) async {
    _checkToken();

    final response = await http
        .post(
          Uri.parse('$baseUrl/api/command'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'command': command}),
        )
        .timeout(requestTimeout);

    Map<String, dynamic> data = {};

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map<String, dynamic>) {
        data = decoded;
      }
    } catch (_) {
      // Preserve HTTP status as the primary error.
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        data['message']?.toString() ??
            'ESP32 command error: ${response.statusCode}',
      );
    }

    if (data['success'] == false) {
      throw Exception(data['message']?.toString() ?? 'ESP32 command failed.');
    }

    return data;
  }

  //====================================================
  // SYSTEM CONTROL
  //====================================================

  Future<Map<String, dynamic>> systemON() {
    return sendCommand('system_on');
  }

  Future<Map<String, dynamic>> systemOFF() {
    return sendCommand('system_off');
  }

  //====================================================
  // HEATER CONTROL
  //====================================================

  Future<Map<String, dynamic>> heaterAuto90() {
    return sendCommand('heater_auto_90');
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
}
