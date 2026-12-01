
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AiService {
  AiService._();

  static final AiService instance = AiService._();

  static const String _urlKey = 'mtrdf_backend_url_v19';

  static const Duration _timeout = Duration(seconds: 100);

  String _baseUrl = '';

  String get baseUrl => _baseUrl;

  bool get isConfigured => _baseUrl.isNotEmpty;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();

    _baseUrl = (prefs.getString(_urlKey) ?? '').trim();
    _baseUrl = _baseUrl.replaceAll(RegExp(r'/+$'), '');
  }

  Future<void> setBackendUrl(String value) async {
    final cleaned = value.trim().replaceAll(RegExp(r'/+$'), '');

    if (cleaned.isNotEmpty) {
      final uri = Uri.tryParse(cleaned);

      if (uri == null ||
          !uri.hasScheme ||
          uri.host.isEmpty ||
          !['http', 'https'].contains(uri.scheme)) {
        throw Exception(
          'Enter a valid backend URL beginning with https://',
        );
      }

      if (uri.scheme != 'https' &&
          uri.host != 'localhost' &&
          uri.host != '10.0.2.2') {
        throw Exception(
          'Use HTTPS for remote backend connections.',
        );
      }
    }

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(_urlKey, cleaned);

    _baseUrl = cleaned;
  }

  Future<bool> checkConnection() async {
    if (!isConfigured) return false;

    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/health'))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) return false;

      final data = jsonDecode(response.body);

      return data is Map && data['status'] == 'healthy';
    } catch (_) {
      return false;
    }
  }

  Future<String> ask({
    required List<Map<String, String>> messages,
    String subject = 'General',
    String classLevel = 'General',
    String curriculum = 'General',
    String answerStyle = 'Follow the user instructions',
    String instructions = '',
    String sourceEvidence = '',
  }) async {
    if (!isConfigured) {
      throw Exception(
        'Online AI is not configured. Enter your backend URL in settings.',
      );
    }

    final uri = Uri.parse('$_baseUrl/v1/chat');

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'messages': messages,
            'academicContext': {
              'subject': subject,
              'classLevel': classLevel,
              'curriculum': curriculum,
              'answerStyle': answerStyle,
              'instructions': instructions,
              'sourceEvidence': sourceEvidence,
            },
          }),
        )
        .timeout(_timeout);

    Map<String, dynamic> data;

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is! Map) {
        throw Exception('Invalid backend response.');
      }

      data = Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw Exception(
        'The backend returned an unreadable response '
        '(${response.statusCode}).',
      );
    }

    if (response.statusCode != 200) {
      throw Exception(
        data['error']?.toString() ??
            'AI request failed (${response.statusCode}).',
      );
    }

    final answer = data['answer']?.toString() ?? '';

    if (answer.trim().isEmpty) {
      throw Exception('The AI returned an empty answer.');
    }

    return answer;
  }
}
