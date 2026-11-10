import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class Esp32Service {
  static const String baseUrl = 'http://192.168.18.29';

  String get _token => dotenv.env['ESP32_API_TOKEN'] ?? '';

  Future<Map<String, dynamic>> getStatus() async {
    final response = await http
        .get(
          Uri.parse('$baseUrl/api/status'),
          headers: {
            'X-API-Token': _token,
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) {
      throw Exception('ESP32 status error: ${response.statusCode}');
    }

    final data = jsonDecode(response.body);

    if (data is! Map<String, dynamic>) {
      throw Exception('Invalid ESP32 response.');
    }

    return data;
  }

  Future<Map<String, dynamic>> sendCommand(String command) async {
    if (_token.isEmpty) {
      throw Exception('ESP32 API token is missing from .env.');
    }

    final response = await http
        .post(
          Uri.parse('$baseUrl/api/command'),
          headers: {
            'X-API-Token': _token,
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'command': command}),
        )
        .timeout(const Duration(seconds: 5));

    Map<String, dynamic> data = {};

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        data = decoded;
      }
    } catch (_) {
      // Keep the HTTP status as the primary error.
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        data['message']?.toString() ??
            'ESP32 command error: ${response.statusCode}',
      );
    }

    if (data['success'] == false) {
      throw Exception(
        data['message']?.toString() ?? 'ESP32 command failed.',
      );
    }

    return data;
  }
}