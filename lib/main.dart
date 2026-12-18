import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'ai_service.dart';

const Color brandBlue = Color(0xFF1A4B8A);
const Color pageColor = Color(0xFFF4F7FB);
const String appVersion = '19.0';

// ============================================================
// APPLICATION STARTUP
// ============================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await AiService.instance.initialize();
  await BrainSearch.load();

  runApp(const MTRDFApp());
}

// ============================================================
// DOCUMENT EXTRACTION
// ============================================================

String extractPdfText(List<int> bytes) {
  PdfDocument? document;

  try {
    document = PdfDocument(inputBytes: bytes);
    return PdfTextExtractor(document).extractText().trim();
  } catch (error) {
    debugPrint('PDF extraction error: $error');
    return '';
  } finally {
    document?.dispose();
  }
}

String decodeXml(String value) {
  return value
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'");
}

String extractDocxText(List<int> bytes) {
  try {
    final archive = ZipDecoder().decodeBytes(bytes);

    for (final file in archive) {
      if (file.name != 'word/document.xml') continue;

      final xml = utf8.decode(
        file.content as List<int>,
        allowMalformed: true,
      );

      final formatted = xml
          .replaceAll(RegExp(r'<w:tab[^>]*/>'), ' ')
          .replaceAll(RegExp(r'</w:p>'), '\n')
          .replaceAll(RegExp(r'<w:br[^>]*/>'), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), ' ');

      return decodeXml(formatted)
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .replaceAll(RegExp(r'\n\s*\n+'), '\n\n')
          .trim();
    }

    return '';
  } catch (error) {
    debugPrint('DOCX extraction error: $error');
    return '';
  }
}
    }
  } catch (error) {
    debugPrint('DOCX extraction error: $error');
  }

  return '';
}

// ============================================================
// DATA MODELS
// ============================================================

class BrainDocument {
  final String id;
  final String name;
  final String subject;
  final String classLevel;
  final String curriculum;
  final String text;
  final DateTime importedAt;

  const BrainDocument({
    required this.id,
    required this.name,
    required this.subject,
    required this.classLevel,
    required this.curriculum,
    required this.text,
    required this.importedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subject': subject,
        'classLevel': classLevel,
        'curriculum': curriculum,
        'text': text,
        'importedAt': importedAt.toIso8601String(),
      };

  factory BrainDocument.fromJson(Map<String, dynamic> json) {
    return BrainDocument(
      id: json['id']?.toString() ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? 'Untitled document',
      subject: json['subject']?.toString() ?? 'General',
      classLevel: json['classLevel']?.toString() ?? 'General',
      curriculum: json['curriculum']?.toString() ?? 'General',
      text: json['text']?.toString() ?? '',
      importedAt: DateTime.tryParse(
            json['importedAt']?.toString() ?? '',
          ) ??
          DateTime.now(),
    );
  }
}

class BrainChunk {
  final String docName;
  final String subject;
  final String classLevel;
  final String curriculum;
  final String text;

  const BrainChunk({
    required this.docName,
    required this.subject,
    required this.classLevel,
    required this.curriculum,
    required this.text,
  });

  Map<String, dynamic> toJson() => {
        'docName': docName,
        'subject': subject,
        'classLevel': classLevel,
        'curriculum': curriculum,
        'text': text,
      };

  factory BrainChunk.fromJson(Map<String, dynamic> json) {
    return BrainChunk(
      docName: json['docName']?.toString() ?? 'Recovered resource',
      subject: json['subject']?.toString() ?? 'General',
      classLevel: json['classLevel']?.toString() ?? 'General',
      curriculum: json['curriculum']?.toString() ?? 'General',
      text: json['text']?.toString() ?? '',
    );
  }
}

class SearchPassage {
  final String documentName;
  final String subject;
  final String classLevel;
  final String text;
  final int score;

  const SearchPassage({
    required this.documentName,
    required this.subject,
    required this.classLevel,
    required this.text,
    required this.score,
  });
}

// ============================================================
// OFFLINE RESEARCH ENGINE
// ============================================================

class BrainSearch {
  static final List<BrainDocument> _documents = [];
  static final List<BrainChunk> _chunks = [];

  static bool isLoaded = false;
  static String lastPickedName = '';

  static int get documentCount => _documents.length;
  static int get chunkCount => _chunks.length;

  static int get totalCharacters =>
      _documents.fold(0, (sum, item) => sum + item.text.length);

  static List<BrainDocument> get documents =>
      List.unmodifiable(_documents);

  static List<BrainChunk> get chunks => List.unmodifiable(_chunks);

  static Future<File> _databaseFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/mtrdf_library_v18.json');
  }

  static Future<File> _brainFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/brain.json');
  }

  // LOAD DATABASE

  static Future<void> load() async {
    if (isLoaded) return;

    try {
      final file = await _databaseFile();

      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());

        if (decoded is List) {
          _documents
            ..clear()
            ..addAll(
              decoded.whereType<Map>().map(
                    (item) => BrainDocument.fromJson(
                      Map<String, dynamic>.from(item),
                    ),
                  ),
            );
        }
      }
    } catch (error) {
      debugPrint('Database loading error: $error');
    }

    // Recover the previous V17 database if V18 is empty.
    if (_documents.isEmpty) {
      try {
        final directory = await getApplicationDocumentsDirectory();
        final oldFile = File(
          '${directory.path}/mtrdf_library_v17.json',
        );

        if (await oldFile.exists()) {
          final decoded = jsonDecode(await oldFile.readAsString());

          if (decoded is List) {
            _documents.addAll(
              decoded.whereType<Map>().map(
                    (item) => BrainDocument.fromJson(
                      Map<String, dynamic>.from(item),
                    ),
                  ),
            );
          }
        }
      } catch (error) {
        debugPrint('Legacy database recovery error: $error');
      }
    }

    await loadBrain();

    if (_chunks.isEmpty && _documents.isNotEmpty) {
      await rebuildBrainAndSave();
    }

    isLoaded = true;
  }

  static Future<void> loadBrain() async {
    try {
      final file = await _brainFile();

      if (!await file.exists()) return;

      final decoded = jsonDecode(await file.readAsString());

      if (decoded is List) {
        _chunks
          ..clear()
          ..addAll(
            decoded.whereType<Map>().map(
                  (item) => BrainChunk.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                ),
          );
      }
    } catch (error) {
      debugPrint('Brain loading error: $error');
    }
  }

  static Future<void> saveDocuments() async {
    try {
      final file = await _databaseFile();

      await file.writeAsString(
        jsonEncode(_documents.map((item) => item.toJson()).toList()),
      );
    } catch (error) {
      debugPrint('Document saving error: $error');
    }
  }

  static Future<void> saveBrain() async {
    try {
      final file = await _brainFile();

      await file.writeAsString(
        jsonEncode(_chunks.map((item) => item.toJson()).toList()),
      );
    } catch (error) {
      debugPrint('Brain saving error: $error');
    }
  }

  static Future<void> save() async {
    await saveDocuments();
    await saveBrain();
  }

  // TEXT CHUNKING

  static List<BrainChunk> makeChunks(BrainDocument document) {
    final output = <BrainChunk>[];
    final text = document.text.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (text.isEmpty) return output;

    const int chunkSize = 900;
    const int overlap = 150;

    int start = 0;

    while (start < text.length) {
      int end = (start + chunkSize).clamp(0, text.length).toInt();

      if (end < text.length) {
        final boundary = text.lastIndexOf('. ', end);

        if (boundary > start + 200) {
          end = boundary + 1;
        }
      }

      final content = text.substring(start, end).trim();

      if (content.length >= 35) {
        output.add(
          BrainChunk(
            docName: document.name,
            subject: document.subject,
            classLevel: document.classLevel,
            curriculum: document.curriculum,
            text: content,
          ),
        );
      }

      if (end >= text.length) break;

      start = end - overlap;
    }

    return output;
  }
