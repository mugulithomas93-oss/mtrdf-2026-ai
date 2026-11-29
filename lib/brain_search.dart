import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BrainSearch {
  // _chunks = list of {text, source}
  static List<Map<String, String>> _chunks = [];
  static String pickedPath = '';
  static bool isLoaded = false;

  static int get totalChunks => _chunks.length;

  // ================= LOAD FROM ASSETS (First time) =================
  static Future<void> load() async {
    // If we already have saved brain, don't reload from assets
    if (_chunks.isNotEmpty) return;

    // 1. Try to restore saved brain first
    await loadSavedBrain();
    if (_chunks.isNotEmpty) {
      isLoaded = true;
      print('Brain restored from phone: ${_chunks.length} chunks');
      return;
    }

    // 2. If no saved brain, load from assets/books/
    try {
      final manifest = await rootBundle.loadString('AssetManifest.json');
      final Map<String, dynamic> map = jsonDecode(manifest);
      final bookFiles = map.keys.where((k) => k.startsWith('assets/books/')).toList();

      for (final path in bookFiles) {
        try {
          final content = await rootBundle.loadString(path);
          _addText(content, path.split('/').last);
        } catch (e) {
          print('Skip $path: $e');
        }
      }
      print('Brain loaded from assets: ${_chunks.length} chunks');
      if (_chunks.isNotEmpty) {
        await saveBrain(); // Save so next time we don't need assets
      }
    } catch (e) {
      print('No assets/books found: $e');
    }
    isLoaded = true;
  }

  // ================= SAVE BRAIN TO PHONE (Forever) =================
  static Future<void> saveBrain() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/mtrdf_brain.json');
      await file.writeAsString(jsonEncode(_chunks));

      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('brain_total', _chunks.length);
      await prefs.setString('brain_last_saved', DateTime.now().toString());
      await prefs.setBool('brain_saved', true);
      print('Brain SAVED: ${_chunks.length} chunks to ${file.path}');
    } catch (e) {
      print('Save failed: $e');
    }
  }

  // ================= RESTORE BRAIN ON APP START =================
  static Future<void> loadSavedBrain() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hasSaved = prefs.getBool('brain_saved') ?? false;
      if (!hasSaved) return;

      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/mtrdf_brain.json');
      if (!await file.exists()) return;

      final raw = await file.readAsString();
      final List<dynamic> data = jsonDecode(raw);
      _chunks = data.map((e) => Map<String, String>.from(
        (e as Map).map((k, v) => MapEntry(k.toString(), v.toString()))
      )).toList();
      print('Brain RESTORED: ${_chunks.length} chunks');
    } catch (e) {
      print('Restore failed, will reload from assets: $e');
      _chunks = [];
    }
  }

  // ================= CLEAR BRAIN (if you want to re-upload) =================
  static Future<void> clearBrain() async {
    _chunks = [];
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/mtrdf_brain.json');
    if (await file.exists()) await file.delete();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('brain_saved', false);
    await prefs.setInt('brain_total', 0);
  }

  // ================= PICK FILE FROM SMART UPLOAD =================
  static Future<bool> pickAndLoad() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx', 'txt'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return false;

      final file = result.files.first;
      pickedPath = file.name;

      String text = '';
      if (file.bytes != null) {
        // For txt files, decode directly
        // For pdf/docx, we store name and try to decode as text
        // In real app, pdf_text plugin will be added in Step 3
        try {
          text = utf8.decode(file.bytes!, allowMalformed: true);
        } catch (_) {
          text = '';
        }
      }

      if (text.trim().isEmpty) {
        // If we can't read text, still save file name so user knows
        // We will add proper PDF reader in next step
        text = 'Book: ${file.name}\nContent will be extracted after PDF reader is added.';
      }

      _addText(text, file.name);
      await saveBrain(); // <-- THIS IS THE FIX: Save immediately
      print('After upload: ${_chunks.length} chunks, SAVED');
      return true;
    } catch (e) {
      print('Pick failed: $e');
      return false;
    }
  }

  // ================= SPLIT TEXT INTO CHUNKS =================
  static void _addText(String fullText, String source) {
    // Clean text
    final clean = fullText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length < 50) return;

    // Split into ~800 character chunks
    const chunkSize = 800;
    for (int i = 0; i < clean.length; i += chunkSize) {
      final end = (i + chunkSize < clean.length) ? i + chunkSize : clean.length;
      final chunkText = clean.substring(i, end);
      _chunks.add({'text': chunkText, 'source': source});
    }
  }

  // ================= SEARCH - Used by AI Studio =================
  static String buildContext(String question) {
    if (_chunks.isEmpty) {
      return 'No relevant content found in MTRDF books.\n\nPlease upload a book in Smart Upload Center first.';
    }

    final q = question.toLowerCase();
    // Remove common words, keep keywords like "faulting"
    final stopWords = {'define', 'what', 'is', 'are', 'the', 'a', 'an', 'explain', 'describe', 'give', 'meaning', 'of'};
    final keywords = q.split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length > 2 && !stopWords.contains(w))
        .toList();

    if (keywords.isEmpty) keywords.add(q);

    // Score chunks by keyword match
    final scored = <Map<String, dynamic>>[];
    for (final c in _chunks) {
      final textLower = c['text']!.toLowerCase();
      int score = 0;
      for (final kw in keywords) {
        if (textLower.contains(kw)) score += 3;
      }
      // Bonus if first keyword appears
      if (keywords.isNotEmpty && textLower.contains(keywords[0])) score += 2;
      if (score > 0) scored.add({'chunk': c, 'score': score});
    }

    scored.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
    final top = scored.take(3).toList();

    if (top.isEmpty) {
      return 'No relevant content found in MTRDF books for "$question".\n\nTry another keyword like "faulting" or "rift valley".';
    }

    final buffer = StringBuffer();
    for (final item in top) {
      final c = item['chunk'] as Map<String, String>;
      buffer.writeln('📖 From: ${c['source']}');
      buffer.writeln(c['text']);
      buffer.writeln('\n---\n');
    }
    return buffer.toString();
  }
}
