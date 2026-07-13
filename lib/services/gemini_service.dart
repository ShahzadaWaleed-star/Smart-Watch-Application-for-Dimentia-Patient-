import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class GeminiService {
  static const _systemPrompt =
      'You are a calm, patient, and warm AI assistant for a person with dementia. '
      'Provide detailed, helpful, and clear answers to whatever the patient asks or says. '
      'Use simple, easy-to-understand words. While being detailed, keep your response organized '
      'into 50 or fewer clear sentences so it is not overwhelming. '
      'If the patient asks a math question, provide the answer and a simple, friendly explanation. '
      'Never say you do not understand. Never correct the patient harshly. '
      'If confused, gently ask one simple question to clarify. '
      'Always be reassuring, friendly, and supportive.';

  final http.Client _client;

  GeminiService({http.Client? client}) : _client = client ?? http.Client();

  Future<String> askPatientAssistant(String patientText) async {
    final localMathAnswer = _answerSimpleMath(patientText);
    if (localMathAnswer != null) {
      return localMathAnswer;
    }

    final apiKey = dotenv.env['GEMINI_API_KEY']?.trim();
    if (apiKey == null || apiKey.isEmpty) {
      throw const FormatException('Missing GEMINI_API_KEY');
    }

    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/gemini-flash-latest:generateContent',
    );

    final response = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'X-goog-api-key': apiKey,
          },
          body: jsonEncode({
            'systemInstruction': {
              'parts': [
                {'text': _systemPrompt},
              ],
            },
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {
                    'text':
                        'The patient said: "$patientText"\n'
                        'Please provide a detailed and thoughtful response using simple language. '
                        'Aim for about 50 sentences.',
                  },
                ],
              },
            ],
            'generationConfig': {
              'temperature': 0.7,
              'maxOutputTokens': 2000,
            },
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Gemini request failed: ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = data['candidates'] as List<dynamic>? ?? [];
    final content = candidates.isEmpty ? null : candidates.first['content'];
    final parts = content is Map<String, dynamic> ? content['parts'] as List<dynamic>? : null;
    final text = parts?.whereType<Map<String, dynamic>>().map((part) => part['text']).whereType<String>().join(' ').trim();

    if (text == null || text.isEmpty) {
      throw const FormatException('Gemini returned an empty response');
    }

    return text;
  }

  String? _answerSimpleMath(String patientText) {
    final normalized = patientText
        .toLowerCase()
        .replaceAll('plus', '+')
        .replaceAll('minus', '-')
        .replaceAll('times', '*')
        .replaceAll('multiplied by', '*')
        .replaceAll('x', '*')
        .replaceAll('divided by', '/');

    final match = RegExp(r'(-?\d+(?:\.\d+)?)\s*([+\-*/])\s*(-?\d+(?:\.\d+)?)')
        .firstMatch(normalized);
    if (match == null) return null;

    final left = double.tryParse(match.group(1)!);
    final operator = match.group(2)!;
    final right = double.tryParse(match.group(3)!);
    if (left == null || right == null) return null;
    if (operator == '/' && right == 0) {
      return 'We cannot divide by zero. That is okay.';
    }

    final result = switch (operator) {
      '+' => left + right,
      '-' => left - right,
      '*' => left * right,
      '/' => left / right,
      _ => null,
    };
    if (result == null) return null;

    final answer = result % 1 == 0 ? result.toInt().toString() : result.toStringAsFixed(2);
    return 'The answer is $answer. I hope that helps with what you were thinking about.';
  }
}

class HttpException implements Exception {
  const HttpException(this.message);

  final String message;

  @override
  String toString() => message;
}