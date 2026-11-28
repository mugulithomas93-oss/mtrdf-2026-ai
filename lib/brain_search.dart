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

  static const stopwords = {
    'define', 'what', 'explain', 'describe', 'discuss', 'state', 'list', 'give',
    'the', 'and', 'for', 'with', 'from', 'that', 'this', 'which', 'about',
    'how', 'why', 'when', 'where', 'your', 'their', 'there', 'here',
    'question', 'topic', 'answer', 'please', 'using', 'used', 'use',
    'definition', 'meaning',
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

  // Remove footers, emails, phones, page numbers
  static String cleanText(String text) {
    var t = text;
    t = t.replaceAll(RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'), '');
    t = t.replaceAll(RegExp(r'0\d{9,10}'), '');
    t = t.replaceAll(RegExp(r'\d+\s*\|\s*Page', caseSensitive: false), '');
    t = t.replaceAll(RegExp(r'Smik\s*2006', caseSensitive: false), '');
    t = t.replaceAll(RegExp(r'\s{2,}'), ' ');
    return t.trim();
  }

  static List<BrainChunk> search(String question, {int limit = 2}) {
    if (_chunks.isEmpty) return [];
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
        int count = lower.split(w).length - 1;
        if (count > 0) {
          matched++;
          score += count > 3 ? 3 : count;
        }
      }
      if (matched < (keywords.length / 2).ceil()) continue;
      if (matched == keywords.length) score += 20;
      if (lower.contains(keywords.join(' '))) score += 50;
      if (lower.contains(keywords.join('-'))) score += 50;
      for (var k in keywords) {
        if (lower.contains(k + ' is ') || lower.contains(k + ' refers to') || lower.contains(k + ' means ')) {
          score += 40;
        }
      }
      if (c.text.length > 3000) score -= 5;
      if (score > 0) scored.add({'chunk': c, 'score': score});
    }
    scored.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
    return scored.take(limit).map((e) => e['chunk'] as BrainChunk).toList();
  }

  static String buildContext(String question) {
    final results = search(question);
    if (results.isEmpty) return "No relevant content found in MTRDF books. Try different words.";
    final buffer = StringBuffer();
    final keywords = question.toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length > 2 && !stopwords.contains(w))
        .toList();
    for (var r in results) {
      buffer.writeln("📖 From: ${cleanSource(r.source)}");
      String text = cleanText(r.text);
      String lower = text.toLowerCase();
      int pos = -1;
      for (var pat in [' is ', ' refers to', ' means ', ' is defined']) {
        for (var k in keywords) {
          int p = lower.indexOf(k + pat);
          if (p != -1) { pos = p; break; }
        }
        if (pos != -1) break;
      }
      if (pos == -1) {
        for (var k in keywords) {
          int p = lower.indexOf(k);
          if (p != -1) { pos = p; break; }
        }
      }
      if (pos != -1 && text.length > 1000) {
        int start = text.lastIndexOf('.', pos);
        start = start == -1 ? 0 : start + 1;
        if (pos - start > 300) start = pos - 200;
        int end = pos + 800 > text.length ? text.length : pos + 800;
        int nextStop = text.indexOf('.', end);
        if (nextStop != -1 && nextStop - end < 300) end = nextStop + 1;
        text = text.substring(start, end).trim();
        // Stop if a NEW topic starts like "A river is..."
        // Keep only up to 5 sentences to avoid topic jump
        var sentences = text.split(RegExp(r'(?<=\.)\s+'));
        if (sentences.length > 5) {
          text = sentences.take(5).join(' ');
        }
      }
      buffer.writeln(text);
      buffer.writeln("\n---\n");
    }
    return buffer.toString();
  }
}
