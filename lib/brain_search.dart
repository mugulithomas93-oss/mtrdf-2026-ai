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

  static List<BrainChunk> search(String question, {int limit = 5}) {
    if (_chunks.isEmpty) return [];
    final words = question.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length > 2).toSet();
    final scored = <Map<String, dynamic>>[];
    for (var c in _chunks) {
      final lower = c.text.toLowerCase();
      int score = 0;
      for (var w in words) {
        if (lower.contains(w)) score++;
      }
      if (lower.contains(question.toLowerCase())) score += 5;
      if (score > 0) scored.add({'chunk': c, 'score': score});
    }
    scored.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
    return scored.take(limit).map((e) => e['chunk'] as BrainChunk).toList();
  }

  static String buildContext(String question) {
    final results = search(question);
    if (results.isEmpty) return "No relevant content found in MTRDF books. Make sure you picked brain.json first.";
    final buffer = StringBuffer();
    buffer.writeln("Use ONLY the following from MTRDF books to answer:");
    for (var r in results) {
      buffer.writeln("\n--- From: ${r.source} ---");
      buffer.writeln(r.text);
    }
    return buffer.toString();
  }
}
