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
  static Future<void> rebuildBrainAndSave() async {
    // Keep recovered passages not represented by imported documents.
    final recovered = _chunks.where((chunk) {
      return !_documents.any(
        (document) => document.name == chunk.docName,
      );
    }).toList();

    _chunks
      ..clear()
      ..addAll(recovered);

    for (final document in _documents) {
      _chunks.addAll(makeChunks(document));
    }

    await saveBrain();
  }

  // IMPORT DOCUMENTS

  static Future<bool> importFile({
    required String subject,
    required String classLevel,
    required String curriculum,
  }) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx', 'txt'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return false;

      final picked = result.files.first;
      lastPickedName = picked.name;

      final bytes = picked.bytes ??
          (picked.path != null
              ? await File(picked.path!).readAsBytes()
              : null);

      if (bytes == null || bytes.isEmpty) return false;

      final name = picked.name.toLowerCase();
      String extracted;

      if (name.endsWith('.pdf')) {
        extracted = extractPdfText(bytes);
      } else if (name.endsWith('.docx')) {
        extracted = extractDocxText(bytes);
      } else if (name.endsWith('.txt')) {
        extracted = utf8.decode(bytes, allowMalformed: true);
      } else {
        return false;
      }

      if (extracted.trim().length < 30) return false;

      final duplicate = _documents.any(
        (document) =>
            document.name == picked.name && document.text == extracted,
      );

      if (duplicate) return false;

      final document = BrainDocument(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: picked.name,
        subject: subject,
        classLevel: classLevel,
        curriculum: curriculum,
        text: extracted,
        importedAt: DateTime.now(),
      );

      _documents.add(document);
      _chunks.addAll(makeChunks(document));

      await save();

      return true;
    } catch (error) {
      debugPrint('Document import error: $error');
      return false;
    }
  }

  // IMPORT OLD BRAIN JSON

  static Future<int> importBrainJson() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return 0;

      final picked = result.files.first;

      final bytes = picked.bytes ??
          (picked.path != null
              ? await File(picked.path!).readAsBytes()
              : null);

      if (bytes == null) return 0;

      final decoded = jsonDecode(
        utf8.decode(bytes, allowMalformed: true),
      );

      if (decoded is! List) return 0;

      int added = 0;
      final existing = _chunks.map((item) => item.text).toSet();

      for (final item in decoded.whereType<Map>()) {
        final chunk = BrainChunk.fromJson(
          Map<String, dynamic>.from(item),
        );

        if (chunk.text.trim().length < 35) continue;
        if (existing.contains(chunk.text)) continue;

        _chunks.add(chunk);
        existing.add(chunk.text);
        added++;
      }

      await saveBrain();
      return added;
    } catch (error) {
      debugPrint('Brain import error: $error');
      return 0;
    }
  }

  // DELETE DOCUMENT

  static Future<void> deleteDocument(String id) async {
    final matching = _documents.where((item) => item.id == id).toList();

    _documents.removeWhere((item) => item.id == id);

    if (matching.isNotEmpty) {
      final name = matching.first.name;
      _chunks.removeWhere((chunk) => chunk.docName == name);
    }

    await save();
  }

  // INTELLIGENT OFFLINE QUESTION UNDERSTANDING AND RETRIEVAL
  static const Set<String> stopWords = {
    'what','when','where','which','who','why','how','the','and','for','with',
    'from','that','this','are','was','were','is','of','in','to','a','an','on',
    'by','it','its','as','at','be','can','could','would','should','do','does',
    'did','has','have','had','will','shall','briefly','following','above',
    'below','their','them','these','those','you','your','each','some','any',
    'many','much','into','through','about','between','within','give','given',
    'using','use','used','one','list','state','mention','identify','outline',
    'explain','describe','discuss','examine','assess','evaluate','account',
    'show','write','name','provide'
  };

  static const Map<String, List<String>> _synonyms = {
    'importance':['importances','benefits','benefit','advantages','advantage','value','significance','usefulness','contribution','role','roles'],
    'causes':['cause','factors','factor','reasons','reason','origin','origins','source','sources'],
    'effects':['effect','impacts','impact','consequences','consequence','outcomes','influence'],
    'problems':['problem','challenges','challenge','difficulties','disadvantages','limitations','obstacles'],
    'solutions':['solution','measures','measure','remedies','methods','strategies','control','management'],
    'ways':['way','methods','means','approaches','techniques','strategies'],
    'characteristics':['characteristic','features','properties','attributes','qualities','nature'],
    'difference':['differences','distinguish','contrast'],
    'similarities':['similarity','alike','common']
  };

  static String _normalise(String value) => value.toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ').trim();

  static List<String> keywords(String question) => _normalise(question)
      .split(' ')
      .where((word) => word.length >= 3 && !stopWords.contains(word))
      .toSet().toList();

  static List<String> _expandedKeywords(String question) {
    final original = keywords(question);
    final expanded = <String>{...original};
    for (final word in original) {
      for (final entry in _synonyms.entries) {
        if (entry.key == word || entry.value.contains(word)) {
          expanded.add(entry.key);
          expanded.addAll(entry.value);
        }
      }
    }
    return expanded.toList();
  }

  static int _wordCount(String text, String word) => RegExp(
    '\\b${RegExp.escape(word)}\\b', caseSensitive: false,
  ).allMatches(text).length;

  static List<SearchPassage> search(
    String question, {
    String subject = 'All',
    String classLevel = 'All',
    String curriculum = 'All',
    int limit = 15,
  }) {
    final originalWords = keywords(question);
    final expandedWords = _expandedKeywords(question);
    if (originalWords.isEmpty) return [];
    final normalQuestion = _normalise(question);
    final candidates = <SearchPassage>[];

    void scoreText({required String text, required String documentName,
      required String itemSubject, required String itemClass,
      required String itemCurriculum}) {
      if (subject != 'All' && itemSubject != subject) return;
      if (classLevel != 'All' && itemClass != classLevel) return;
      if (curriculum != 'All' && itemCurriculum != curriculum) return;
      final lower = _normalise(text);
      final title = _normalise(documentName);
      int score = 0;
      int matched = 0;
      for (final word in originalWords) {
        final count = _wordCount(lower, word);
        if (count > 0) { matched++; score += 10 + (count > 4 ? 4 : count); }
        if (_wordCount(title, word) > 0) score += 14;
      }
      for (final word in expandedWords) {
        if (originalWords.contains(word)) continue;
        final count = _wordCount(lower, word);
        if (count > 0) score += 3 + (count > 3 ? 2 : count);
      }
      score += matched * 7;
      if (normalQuestion.length >= 5 && lower.contains(normalQuestion)) score += 25;
      if (text.trim().length < 70) score = (score * 0.65).round();
      if (score <= 0) return;
      candidates.add(SearchPassage(documentName: documentName,
        subject: itemSubject, classLevel: itemClass,
        text: text, score: score));
    }

    for (final chunk in _chunks) {
      scoreText(text: chunk.text, documentName: chunk.docName,
        itemSubject: chunk.subject, itemClass: chunk.classLevel,
        itemCurriculum: chunk.curriculum);
    }
    // Search individual document paragraphs as well, without duplicating
    // the entire document into the index.
    for (final document in _documents) {
      final paragraphs = document.text
          .split(RegExp(r'\n+|(?<=[.!?])\s+'))
          .map((item) => item.trim()).where((item) => item.length >= 35);
      for (final paragraph in paragraphs) {
        scoreText(text: paragraph, documentName: document.name,
          itemSubject: document.subject, itemClass: document.classLevel,
          itemCurriculum: document.curriculum);
      }
    }
    candidates.sort((a,b) => b.score.compareTo(a.score));
    final seen = <String>{};
    final unique = <SearchPassage>[];
    for (final item in candidates) {
      final key = _normalise(item.text);
      if (key.length < 30 || !seen.add(key)) continue;
      unique.add(item);
      if (unique.length >= limit) break;
    }
    return unique;
  }

  // OFFLINE ANSWER COMPOSER
  static int _requestedPointCount(String question) {
    final match = RegExp(r'\b(\d{1,2})\b').firstMatch(question);
    final value = int.tryParse(match?.group(1) ?? '') ?? 0;
    return value >= 1 && value <= 20 ? value : 0;
  }

  static String _commandType(String question) {
    final q = question.toLowerCase();
    if (q.contains('define') || q.startsWith('what is ') || q.startsWith('what are ')) return 'definition';
    if (q.contains('compare') || q.contains('distinguish') || q.contains('difference')) return 'comparison';
    if (q.contains('importance') || q.contains('benefit') || q.contains('advantage')) return 'importance';
    if (q.contains('cause') || q.contains('factor') || q.contains('reason')) return 'causes';
    if (q.contains('effect') || q.contains('impact') || q.contains('consequence')) return 'effects';
    if (q.contains('solution') || q.contains('measure') || q.contains('control') || q.contains('how can')) return 'solutions';
    return 'general';
  }

  static List<String> _extractEvidenceSentences(String question, List<SearchPassage> results) {
    final words = _expandedKeywords(question);
    final scored = <MapEntry<String,int>>[];
    final seen = <String>{};
    for (final passage in results) {
      for (final sentence in passage.text.split(RegExp(r'(?<=[.!?])\s+|\n+|•'))) {
        final clean = sentence.replaceAll(RegExp(r'\s+'),' ')
            .replaceAll(RegExp(r'^[\d\W]+'),'').trim();
        if (clean.length < 35 || clean.length > 420) continue;
        final key = _normalise(clean);
        if (key.length < 25 || !seen.add(key)) continue;
        int score = 0;
        final lower = _normalise(clean);
        for (final word in words) { if (_wordCount(lower,word) > 0) score += 5; }
        if (RegExp(r'\b(is|are|was|were|because|therefore|leads|causes|helps|enables|provides|results)\b',caseSensitive:false).hasMatch(clean)) score += 3;
        if (clean.endsWith('.') || clean.endsWith('?')) score++;
        if (score > 0) scored.add(MapEntry(clean,score));
      }
    }
    scored.sort((a,b) => b.value.compareTo(a.value));
    return scored.map((item) => item.key).toList();
  }

  static String buildDirectAnswer(String question, List<SearchPassage> results) {
    final requested = _requestedPointCount(question);
    final evidence = _extractEvidenceSentences(question,results);
    if (evidence.isEmpty) return '''
MTRDF AI 19.0
OFFLINE RESEARCH MODE

Question: $question

I could not find enough directly relevant information in the selected offline sources to construct a reliable answer.

1. Check the spelling and wording of the topic.
2. Set Subject, Class and Curriculum to All if the correct source may be filtered out.
3. Import the relevant textbook, syllabus or class notes.

MTRDF has not invented an answer or attributed unsupported information to a textbook.

Library: $documentCount documents
Brain: $chunkCount passages
''';

    final output = StringBuffer();
    final type = _commandType(question);
    final target = requested > 0 ? requested : evidence.length.clamp(1,8).toInt();
    final selected = evidence.take(target).toList();
    output.writeln('MTRDF AI 19.0');
    output.writeln('OFFLINE SOURCE-BASED RESEARCH');
    output.writeln();
    output.writeln('Question: $question');
    output.writeln();

    if (type == 'definition') {
      output.writeln('CK - CONTENT KNOWLEDGE');
      final definition = evidence.firstWhere((sentence) => RegExp(
        r'\b(is defined as|refers to|is the process|is a process|means|is the study of)\b',
        caseSensitive:false).hasMatch(sentence), orElse:() => evidence.first);
      output.writeln(definition);
      output.writeln();
      output.writeln('CU - CONCEPTUAL UNDERSTANDING');
      for (final sentence in evidence.where((item) => item != definition).take(5)) output.writeln('• $sentence');
    } else {
      final heading = switch(type) {
        'importance' => 'IMPORTANCE / BENEFITS',
        'causes' => 'CAUSES / CONTRIBUTING FACTORS',
        'effects' => 'EFFECTS / CONSEQUENCES',
        'solutions' => 'POSSIBLE MEASURES / SOLUTIONS',
        'comparison' => 'COMPARATIVE INFORMATION',
        _ => 'RELEVANT ANSWER POINTS',
      };
      output.writeln(heading);
      output.writeln();
      for (int i=0; i<selected.length; i++) {
        output.writeln('${i+1}. ${selected[i]}');
        output.writeln();
      }
      if (requested > selected.length) {
        output.writeln('SOURCE LIMITATION: The available sources yielded ${selected.length} distinct relevant statements, not $requested sufficiently supported points. Import additional notes or textbooks to complete the answer reliably.');
        output.writeln();
      }
    }
    output.writeln('CK - CONTENT KNOWLEDGE');
    output.writeln('Identify and state the relevant geographical or historical concept.');
    output.writeln();
    output.writeln('CU - CONCEPTUAL UNDERSTANDING');
    output.writeln('Explain the point clearly, showing how or why it is relevant.');
    output.writeln();
    output.writeln('AP - APPLICATION');
    output.writeln('Use an appropriate real-life example or local situation where the source provides sufficient evidence. Do not treat an invented example as a textbook quotation.');
    output.writeln();
    output.writeln('SOURCE REFERENCES');
    for (final name in results.map((item)=>item.documentName).toSet()) output.writeln('• $name');
    output.writeln();
    output.writeln('Library: $documentCount documents');
    output.writeln('Brain: $chunkCount passages');
    output.writeln();
    output.writeln('Note: This answer is composed offline from retrieved local source material. Where the sources are incomplete, MTRDF reports the limitation rather than inventing evidence.');
    return output.toString();
  }
}

// ============================================================
// MAIN APPLICATION
// ============================================================

class MTRDFApp extends StatelessWidget {
  const MTRDFApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MTRDF - 2026 AI',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brandBlue),
        scaffoldBackgroundColor: pageColor,
        appBarTheme: const AppBarTheme(
          backgroundColor: brandBlue,
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
        cardTheme: CardTheme(
          color: const Color(0xFFF4F3FA),
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(),
        ),
      ),
      home: const LoginScreen(),
    );
  }
}

// ============================================================
// LOGIN
// ============================================================

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController();
  final password = TextEditingController();

  String error = '';

  void login() {
    final user = email.text.trim();
    final pass = password.text;

    if (user.isEmpty || pass.isEmpty) {
      setState(() => error = 'Enter your username and password.');
      return;
    }

    if (!user.contains('@') || !user.contains('.')) {
      setState(() => error = 'Enter a valid email address.');
      return;
    }

    if (pass.length < 4) {
      setState(
        () => error = 'Password must contain at least 4 characters.',
      );
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const TeacherHome()),
    );
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  const SizedBox(height: 35),
                  const CircleAvatar(
                    radius: 55,
                    backgroundColor: brandBlue,
                    child: Text(
                      'MTRDF',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Research and Development Foundation',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: Colors.black54),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'MTRDF - 2026 AI',
                    style: TextStyle(
                      fontSize: 29,
                      fontWeight: FontWeight.bold,
                      color: brandBlue,
                    ),
                  ),
                  const Text(
                    'EDUCATIONAL RESEARCH ASSISTANT',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.orange,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Ugandan secondary school teachers - Geography - History - Other subjects',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 30),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email / Username',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: password,
                    obscureText: true,
                    onSubmitted: (_) => login(),
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                  ),
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        error,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: FilledButton(
                      onPressed: login,
                      child: const Text('CONTINUE'),
                    ),
                  ),
                  const SizedBox(height: 15),
                  const Text(
                    'Demo access: any valid email and password of 4+ characters.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Demo login only. Secure authentication is required before public release.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.deepOrange,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// HOME DASHBOARD
// ============================================================

class TeacherHome extends StatelessWidget {
  const TeacherHome({super.key});

  Widget homeCard(
    BuildContext context,
    IconData icon,
    Color color,
    String title,
    String subtitle,
    Widget page,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => page),
        ),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: color,
                child: Icon(icon, color: Colors.white),
              ),
              const Spacer(),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.black54,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Jambo, Teacher'),
        actions: [
          IconButton(
            onPressed: () {
              showAboutDialog(
                context: context,
                applicationName: 'MTRDF - 2026 AI',
                applicationVersion: appVersion,
                children: const [
                  Text('Academic research and teaching assistant.'),
                  Text('Hybrid online AI and offline document retrieval.'),
                ],
              );
            },
            icon: const Icon(Icons.info_outline),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: GridView.count(
          crossAxisCount: 2,
          childAspectRatio: 1.05,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
            homeCard(
              context,
              Icons.upload_file,
              Colors.blue,
              'Smart Upload',
              'Import PDF, DOCX and TXT',
              const UploadScreen(),
            ),
            homeCard(
              context,
              Icons.folder_open,
              Colors.green,
              'My Organized Library',
              '${BrainSearch.documentCount} saved documents',
              const LibraryScreen(),
            ),
            homeCard(
              context,
              Icons.bookmark,
              Colors.orange,
              'Saved Resources',
              'Browse your study library',
              const LibraryScreen(),
            ),
            homeCard(
              context,
              Icons.auto_awesome,
              Colors.purple,
              'AI Studio',
              'Revision notes and study questions',
              const AIResearchScreen(title: 'AI Studio'),
            ),
            homeCard(
              context,
              Icons.search,
              Colors.red,
              'AI Research',
              'Online AI and offline library research',
              const AIResearchScreen(title: 'AI Research Studio'),
            ),
            homeCard(
              context,
              Icons.school,
              Colors.teal,
              'Mwalimu Guide',
              'Teaching support and guidance',
              const GuideScreen(),
            ),
            homeCard(
              context,
              Icons.assessment,
              Colors.indigo,
              'Performance Tracker',
              'Assessment planning',
              const PerformanceScreen(),
            ),
            homeCard(
              context,
              Icons.cloud_sync,
              Colors.deepPurple,
              'AI Connection',
              'Configure and test online AI',
              const BackendSettingsScreen(),
            ),
          ],
        ),
      ),
    );
  }
}
