import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

class BrainChunk {
  final String source;
  final String text;
  BrainChunk({required this.source, required this.text});
}

class BrainSearch {
  static List<BrainChunk> _chunks = [];
  static bool _loaded = false;
  static String? pickedPath;

  // Words to IGNORE - they appear everywhere
  static const stopwords = {
    'define', 'what', 'explain', 'describe', 'discuss', 'state', 'list', 'give',
    'the', 'and', 'for', 'with', 'from', 'that', 'this', 'which', 'about',
    'how', 'why', 'when', 'where', 'your', 'their', 'there', 'here',
    'question', 'topic', 'answer', 'please', 'using', 'used', 'use',
  };

  static Future<void> load() async {
    if (_loaded) return;
    final paths = [
      '/storage/emulated/0/Documents/MTRDF books/brain.json',
      '/storage/emulated/0/Documents/brain.json',
      '/storage/emulated/0/Download/brain.json',
      '/storage/emulated/0/Download/MTRDF books/brain.json',
      '/storage/emulated/0/MTRDF books/brain.json',
    ];
    for (var p in paths) {
      try {
        final file = File(p);
        if (await file.exists()) {
          final content = await file.readAsString();
          _parse(content);
          _loaded = true;
          pickedPath = p;
          return;
        }
      } catch (_) {}
    }
    try {
      final content = await rootBundle.loadString('assets/brain.json');
      _parse(content);
      _loaded = true;
    } catch (_) {}
  }

  static Future<bool> pickAndLoad() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.single.path == null) return false;
      final file = File(result.files.single.path!);
      final content = await file.readAsString();
      _parse(content);
      _loaded = true;
      pickedPath = result.files.single.path;
      return true;
    } catch (e) {
      print('Pick failed: $e');
      return false;
    }
  }

  static void _parse(String content) {
    final List data = jsonDecode(content);
    _chunks = data.map((e) => BrainChunk(
      source: (e['source'] ?? '').toString(),
      text: (e['text'] ?? '').toString(),
    )).toList();
  }

  static int get totalChunks => _chunks.length;

  static String cleanSource(String s) {
    var clean = s.replaceAll(RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-?'), '');
    clean = clean.replaceAll('_', ' ').trim();
    if (clean.isEmpty) return 'MTRDF Book';
    return clean;
  }

  static List<BrainChunk> search(String question, {int limit = 3}) {
    if (_chunks.isEmpty) return [];
    // 1. Get only MEANINGFUL words: field, work - not define, what, is
    final keywords = question.toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length > 2 && !stopwords.contains(w))
        .toList();
    if (keywords.isEmpty) return [];

    final scored = <Map<String, dynamic>>[];
    for (var c in _chunks) {
      final lower = c.text.toLowerCase();
      int score = 0;
      int matched = 0;
      for (var w in keywords) {
        // Count how many times word appears, max 3 per word
        int count = lower.split(w).length - 1;
        if (count > 0) {
          matched++;
          score += count > 3 ? 3 : count;
        }
      }
      // MUST contain at least half the keywords, otherwise ignore
      if (matched < (keywords.length / 2).ceil()) continue;
      // BIG bonus if ALL keywords present
      if (matched == keywords.length) score += 20;
      // HUGE bonus if exact phrase "field work" appears together
      if (lower.contains(keywords.join(' '))) score += 50;
      if (lower.contains(keywords.join('-'))) score += 50;
      // Bonus if keywords are close together (within 100 chars)
      if (keywords.length >= 2) {
        int first = lower.indexOf(keywords[0]);
        int last = lower.indexOf(keywords.last);
        if (first != -1 && last != -1 && (last - first).abs() < 200) score += 15;
      }
      // Penalize very long chunks - short focused answer is better
      if (c.text.length > 3000) score -= 5;
      if (score > 0) scored.add({'chunk': c, 'score': score});
    }
    scored.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
    return scored.take(limit).map((e) => e['chunk'] as BrainChunk).toList();
  }

  static String buildContext(String question) {
    final results = search(question);
    if (results.isEmpty) return "No relevant content found in MTRDF books. Try different words, e.g. 'fieldwork' as one word.";
    final buffer = StringBuffer();
    for (var r in results) {
      buffer.writeln("📖 From: ${cleanSource(r.source)}");
      buffer.writeln(r.text);
      buffer.writeln("\n---\n");
    }
    return buffer.toString();
  }
}
