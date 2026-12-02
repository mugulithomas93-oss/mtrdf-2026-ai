
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AiService {
  AiService._();

  static final AiService instance = AiService._();

  static const String _urlKey = 'mtrdf_backend_url';

  String _baseUrl = '';

  String get baseUrl => _baseUrl;

  bool get isConfigured => _baseUrl.isNotEmpty;

  Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    _baseUrl = preferences.getString(_urlKey) ?? '';
  }

  Future<void> saveBaseUrl(String value) async {
    final cleaned = value.trim().replaceAll(RegExp(r'/+$'), '');

    if (cleaned.isEmpty) {
      throw Exception('Enter your backend URL.');
    }

    final uri = Uri.tryParse(cleaned);

    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw Exception(
        'Enter a valid URL beginning with https:// or http://.',
      );
    }

    final preferences = await SharedPreferences.getInstance();

    await preferences.setString(_urlKey, cleaned);
    _baseUrl = cleaned;
  }

  Future<void> clearBaseUrl() async {
    final preferences = await SharedPreferences.getInstance();

    await preferences.remove(_urlKey);
    _baseUrl = '';
  }

  Future<Map<String, dynamic>> checkConnection() async {
    if (!isConfigured) {
      throw Exception('Backend URL has not been configured.');
    }

    final uri = Uri.parse('$_baseUrl/health');

    try {
      final response = await http
          .get(uri)
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw Exception('Server returned ${response.statusCode}.');
      }

      final data = jsonDecode(response.body);

      if (data is! Map<String, dynamic> ||
          data['status'] != 'ok') {
        throw Exception('The backend returned an unexpected response.');
      }

      return data;
    } on TimeoutException {
      throw Exception('Connection timed out. Please try again.');
    } on FormatException {
      throw Exception('The backend returned invalid data.');
    } catch (error) {
      if (error is Exception) rethrow;
      throw Exception('Could not connect to the MTRDF AI backend.');
    }
  }

  Future<String> ask({
    required List<Map<String, String>> messages,
    String contextText = '',
  }) async {
    if (!isConfigured) {
      throw Exception(
        'Online AI is not configured. Add your backend URL in AI Connection settings.',
      );
    }

    final uri = Uri.parse('$_baseUrl/v1/chat');

    try {
      final response = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'messages': messages,
              'contextText': contextText,
            }),
          )
          .timeout(const Duration(seconds: 90));

      Map<String, dynamic> data;

      try {
        final decoded = jsonDecode(response.body);

        if (decoded is! Map<String, dynamic>) {
          throw const FormatException();
        }

        data = decoded;
      } on FormatException {
        throw Exception('The backend returned an invalid response.');
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          data['error']?.toString() ??
              'AI request failed (${response.statusCode}).',
        );
      }

      final answer = data['answer']?.toString().trim() ?? '';

      if (answer.isEmpty) {
        throw Exception('The AI service returned an empty answer.');
      }

      return answer;
    } on TimeoutException {
      throw Exception('The AI request timed out. Please try again.');
    } catch (error) {
      if (error is Exception) rethrow;
      throw Exception('Unable to reach the MTRDF AI backend.');
    }
  }
}
