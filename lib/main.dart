import 'ai_service.dart';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

const Color brandBlue = Color(0xFF1A4B8A);
const Color pageColor = Color(0xFFF4F7FB);
const String appVersion = '19.0';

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
  } catch (_) {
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
      if (file.name == 'word/document.xml') {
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
    }
  } catch (_) {}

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
      _documents.fold(0, (sum, d) => sum + d.text.length);

  static List<BrainDocument> get documents =>
      List.unmodifiable(_documents);

  static List<BrainChunk> get chunks => List.unmodifiable(_chunks);

  static Future<File> _databaseFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/mtrdf_library_v18.json');
  }

  static Future<File> _brainFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/brain.json');
  }

  // LOAD AND SAVE

  static Future<void> load() async {
    if (isLoaded) return;

    try {
      final file = await _databaseFile();

      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());

        if (decoded is List) {
          _documents.clear();

          _documents.addAll(
            decoded.whereType<Map>().map(
                  (e) => BrainDocument.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                ),
          );
        }
      }
    } catch (_) {}

    // Recover older organized database.
    if (_documents.isEmpty) {
      try {
        final oldFile = File(
          '${(await getApplicationDocumentsDirectory()).path}/mtrdf_library_v17.json',
        );

        if (await oldFile.exists()) {
          final decoded = jsonDecode(await oldFile.readAsString());

          if (decoded is List) {
            _documents.addAll(
              decoded.whereType<Map>().map(
                    (e) => BrainDocument.fromJson(
                      Map<String, dynamic>.from(e),
                    ),
                  ),
            );
          }
        }
      } catch (_) {}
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
        _chunks.clear();

        _chunks.addAll(
          decoded.whereType<Map>().map(
                (e) => BrainChunk.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              ),
        );
      }
    } catch (_) {}
  }

  static Future<void> saveDocuments() async {
    try {
      final file = await _databaseFile();

      await file.writeAsString(
        jsonEncode(_documents.map((d) => d.toJson()).toList()),
      );
    } catch (_) {}
  }

  static Future<void> saveBrain() async {
    try {
      final file = await _brainFile();

      await file.writeAsString(
        jsonEncode(_chunks.map((c) => c.toJson()).toList()),
      );
    } catch (_) {}
  }

  static Future<void> save() async {
    await saveDocuments();
    await saveBrain();
  }

  // TEXT CHUNKING

  static List<BrainChunk> makeChunks(BrainDocument doc) {
    final output = <BrainChunk>[];

    final text = doc.text.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (text.isEmpty) return output;

    const size = 900;
    const overlap = 150;

    int start = 0;

    while (start < text.length) {
      // CORRECTION: Explicitly convert clamp result to int.
      int end = (start + size).clamp(0, text.length).toInt();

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
            docName: doc.name,
            subject: doc.subject,
            classLevel: doc.classLevel,
            curriculum: doc.curriculum,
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
    // Preserve recovered passages not represented by documents.
    final recovered = _chunks.where((chunk) {
      return !_documents.any((doc) => doc.name == chunk.docName);
    }).toList();

    _chunks
      ..clear()
      ..addAll(recovered);

    for (final doc in _documents) {
      _chunks.addAll(makeChunks(doc));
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
        (d) => d.name == picked.name && d.text == extracted,
      );

      if (duplicate) return false;

      final doc = BrainDocument(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: picked.name,
        subject: subject,
        classLevel: classLevel,
        curriculum: curriculum,
        text: extracted,
        importedAt: DateTime.now(),
      );

      _documents.add(doc);
      _chunks.addAll(makeChunks(doc));

      await save();

      return true;
    } catch (_) {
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

      final existing = _chunks.map((c) => c.text).toSet();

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
    } catch (_) {
      return 0;
    }
  }

  // DELETE DOCUMENT

  static Future<void> deleteDocument(String id) async {
    final matching = _documents.where((d) => d.id == id).toList();

    _documents.removeWhere((d) => d.id == id);

    if (matching.isNotEmpty) {
      final name = matching.first.name;
      _chunks.removeWhere((c) => c.docName == name);
    }

    await save();
  }

  // SEARCH ENGINE

  static const Set<String> stopWords = {
    'what', 'when', 'where', 'which', 'who', 'why', 'how',
    'define', 'explain', 'describe', 'discuss', 'outline',
    'state', 'give', 'mention', 'identify', 'examine',
    'assess', 'evaluate', 'the', 'and', 'for', 'with',
    'from', 'that', 'this', 'are', 'was', 'were', 'is',
    'of', 'in', 'to', 'a', 'an', 'on', 'by', 'it', 'its',
    'between', 'importance', 'causes', 'effects', 'ways',
    'measures', 'control', 'controlling', 'account',
    'contribution', 'positive', 'negative', 'following',
    // CORRECTION: 'describe' is not repeated.
    'above', 'below', 'briefly',
  };

  static List<String> keywords(String question) {
    return question
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where(
          (word) => word.length >= 3 && !stopWords.contains(word),
        )
        .toSet()
        .toList();
  }

  static List<SearchPassage> search(
    String question, {
    String subject = 'All',
    String classLevel = 'All',
    String curriculum = 'All',
    int limit = 8,
  }) {
    final words = keywords(question);

    if (words.isEmpty) return [];

    final query = question.toLowerCase().trim();

    final candidates = <SearchPassage>[];

    for (final chunk in _chunks) {
      if (subject != 'All' && chunk.subject != subject) continue;
      if (classLevel != 'All' && chunk.classLevel != classLevel) continue;

      if (curriculum != 'All' && chunk.curriculum != curriculum) {
        continue;
      }

      final lower = chunk.text.toLowerCase();

      int score = 0;

      for (final word in words) {
        final matches = RegExp(
          '\\b${RegExp.escape(word)}\\b',
        ).allMatches(lower).length;

        if (matches > 0) {
          score += 4 + (matches > 3 ? 3 : matches);
        }
      }

      if (lower.contains(query)) score += 10;

      if (score > 0) {
        candidates.add(
          SearchPassage(
            documentName: chunk.docName,
            subject: chunk.subject,
            classLevel: chunk.classLevel,
            text: chunk.text,
            score: score,
          ),
        );
      }
    }

    // Search document text if no chunk results exist.
    if (candidates.isEmpty) {
      for (final doc in _documents) {
        if (subject != 'All' && doc.subject != subject) continue;
        if (classLevel != 'All' && doc.classLevel != classLevel) continue;
        if (curriculum != 'All' && doc.curriculum != curriculum) {
          continue;
        }

        final paragraphs = doc.text
            .split(RegExp(r'\n+|(?<=[.!?])\s+'))
            .map((p) => p.trim())
            .where((p) => p.length >= 25);

        for (final paragraph in paragraphs) {
          final lower = paragraph.toLowerCase();

          int score = 0;

          for (final word in words) {
            if (RegExp(
              '\\b${RegExp.escape(word)}\\b',
            ).hasMatch(lower)) {
              score += 4;
            }
          }

          if (score > 0) {
            candidates.add(
              SearchPassage(
                documentName: doc.name,
                subject: doc.subject,
                classLevel: doc.classLevel,
                text: paragraph,
                score: score,
              ),
            );
          }
        }
      }
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));

    // Remove duplicate passages.
    final seen = <String>{};
    final unique = <SearchPassage>[];

    for (final item in candidates) {
      final key = item.text.toLowerCase().trim();

      if (seen.add(key)) unique.add(item);

      if (unique.length >= limit) break;
    }

    return unique;
  }

  // SOURCE-BASED ANSWER ORGANIZER

  static String buildDirectAnswer(
    String question,
    List<SearchPassage> results,
  ) {
    if (results.isEmpty) {
      return '''
MTRDF - 2026 AI
SOURCE-BASED RESEARCH RESPONSE

Question: $question

No sufficiently relevant information was found in the selected library.

Recommended action:
1. Check your spelling and wording.
2. Check your subject, class and curriculum filters.
3. Upload the textbook or notes containing this topic.

The system has not invented an answer.

Library: $documentCount documents
Brain: $chunkCount passages
''';
    }

    final words = keywords(question);

    final sentenceSet = <String>{};
    final relevantSentences = <String>[];

    for (final passage in results) {
      final sentences = passage.text.split(
        RegExp(r'(?<=[.!?])\s+|\n+'),
      );

      for (final sentence in sentences) {
        final clean = sentence.trim().replaceAll(
          RegExp(r'\s+'),
          ' ',
        );

        if (clean.length < 25 || clean.length > 450) continue;

        final lower = clean.toLowerCase();

        final matchingWords = words.where(
          (word) => RegExp(
            '\\b${RegExp.escape(word)}\\b',
          ).hasMatch(lower),
        ).length;

        if (matchingWords == 0) continue;

        if (sentenceSet.add(lower)) {
          relevantSentences.add(clean);
        }
      }
    }

    if (relevantSentences.isEmpty) {
      return 'Relevant passages were found, but no complete sentence could be extracted. Please inspect the source document.';
    }

    final isDefinition = question.toLowerCase().contains('define');

    final output = StringBuffer();

    output.writeln('MTRDF - 2026 AI');
    output.writeln('SOURCE-BASED RESEARCH RESPONSE');
    output.writeln('');
    output.writeln('Question: $question');
    output.writeln('');

    if (isDefinition) {
      final definition = relevantSentences.firstWhere(
        (s) => RegExp(
          r'\b(is defined as|refers to|is the process|is a process|means)\b',
          caseSensitive: false,
        ).hasMatch(s),
        orElse: () => '',
      );

      output.writeln('CK - CONTENT KNOWLEDGE');

      if (definition.isNotEmpty) {
        output.writeln(definition);
      } else {
        output.writeln(
          'The retrieved source does not provide a clearly worded definition. The following statements contain related information:',
        );
      }

      output.writeln('');
      output.writeln('CU - CONCEPTUAL UNDERSTANDING');

      for (final sentence in relevantSentences) {
        if (sentence == definition) continue;
        output.writeln('• $sentence');
      }

      output.writeln('');
      output.writeln('AP - APPLICATION');

      output.writeln(
        'Use a relevant geographical example from the textbook or a verified local case to demonstrate the concept. The retrieved passages should be checked for a specific example before one is attributed to the source.',
      );
    } else {
      output.writeln('RELEVANT INFORMATION RETRIEVED');

      for (int i = 0; i < relevantSentences.length; i++) {
        output.writeln('');
        output.writeln('${i + 1}. ${relevantSentences[i]}');
      }

      output.writeln('');
      output.writeln('MTRDF ANSWER ORGANIZATION GUIDE');
      output.writeln('');
      output.writeln('CK - Content Knowledge:');
      output.writeln(
        'Identify the correct geographical or historical concept.',
      );
      output.writeln('');
      output.writeln('CU - Conceptual Understanding:');
      output.writeln(
        'Explain how and why the concept occurs, using the retrieved evidence.',
      );
      output.writeln('');
      output.writeln('AP - Application:');
      output.writeln(
        'Apply the explanation to an appropriate example, location or practical situation. Verify the example against your source.',
      );
    }

    output.writeln('');
    output.writeln('SOURCE REFERENCES');

    final sourceNames = results.map((r) => r.documentName).toSet();

    for (final name in sourceNames) {
      output.writeln('• $name');
    }

    output.writeln('');
    output.writeln('Library: $documentCount documents');
    output.writeln('Brain: $chunkCount passages');

    return output.toString();
  }
}

// ============================================================
// APPLICATION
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

        // CORRECTION: CardTheme for Flutter 3.22.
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
      setState(() => error = 'Password must contain at least 4 characters.');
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
                    style: TextStyle(color: Colors.deepOrange, fontSize: 12),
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
                style: const TextStyle(color: Colors.black54, fontSize: 12),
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
                  Text('Offline document retrieval and source-based answers.'),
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
              'Search your own books offline',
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
          ],
        ),
      ),
    );
  }
}

// ============================================================
// SMART UPLOAD
// ============================================================

class UploadScreen extends StatefulWidget {
  const UploadScreen({super.key});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  String classLevel = 'S3';
  String subject = 'Geography';
  String curriculum = 'UNEB';

  String status =
      'Select a document to add it to your offline library and research brain.';

  bool importing = false;

  Future<void> importDocument() async {
    setState(() {
      importing = true;
      status = 'Selecting and extracting your document...';
    });

    final success = await BrainSearch.importFile(
      subject: subject,
      classLevel: classLevel,
      curriculum: curriculum,
    );

    if (!mounted) return;

    setState(() {
      importing = false;

      status = success
          ? '''
Successfully imported: ${BrainSearch.lastPickedName}

Document saved successfully.
Library: ${BrainSearch.documentCount} documents.
Brain: ${BrainSearch.chunkCount} passages.
'''
          : 'No document was imported. Check the format, readability or duplicate status.';
    });
  }

  Future<void> importBrain() async {
    setState(() {
      importing = true;
      status = 'Recovering old brain.json passages...';
    });

    final added = await BrainSearch.importBrainJson();

    if (!mounted) return;

    setState(() {
      importing = false;

      status = '''
Recovery completed.

New passages recovered: $added
Existing documents preserved: ${BrainSearch.documentCount}
Total brain passages: ${BrainSearch.chunkCount}
''';
    });
  }

  Widget dropdown(
    String label,
    String value,
    List<String> values,
    ValueChanged<String?> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      value: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: values
          .map((v) => DropdownMenuItem(value: v, child: Text(v)))
          .toList(),
      onChanged: importing ? null : onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smart Upload Center')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Organize this document',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 18),
                  dropdown(
                    'Class level',
                    classLevel,
                    ['S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'General'],
                    (v) => setState(() => classLevel = v!),
                  ),
                  const SizedBox(height: 14),
                  dropdown(
                    'Subject',
                    subject,
                    [
                      'Geography',
                      'History',
                      'CRE',
                      'IRE',
                      'Biology',
                      'Chemistry',
                      'Physics',
                      'English',
                      'Mathematics',
                      'General',
                    ],
                    (v) => setState(() => subject = v!),
                  ),
                  const SizedBox(height: 14),
                  dropdown(
                    'Curriculum / examination',
                    curriculum,
                    ['CBC', 'UNEB', 'UACE', 'General'],
                    (v) => setState(() => curriculum = v!),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 15),
          SizedBox(
            height: 58,
            child: FilledButton.icon(
              onPressed: importing ? null : importDocument,
              icon: const Icon(Icons.file_open),
              label: Text(
                importing ? 'IMPORTING...' : 'SELECT PDF / DOCX / TXT',
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: importing ? null : importBrain,
            icon: const Icon(Icons.psychology),
            label: const Text('IMPORT OLD brain.json'),
          ),
          const SizedBox(height: 15),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              status,
              style: const TextStyle(fontSize: 15),
            ),
          ),
          const SizedBox(height: 15),
          Card(
            child: ListTile(
              leading: const Icon(Icons.folder, color: brandBlue),
              title: const Text('My Organized Library'),
              subtitle: Text(
                '${BrainSearch.documentCount} documents • '
                '${BrainSearch.totalCharacters} characters • '
                '${BrainSearch.chunkCount} passages',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const LibraryScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// AI STUDIO AND AI RESEARCH
// ============================================================

class AIResearchScreen extends StatefulWidget {
  final String title;

  const AIResearchScreen({super.key, required this.title});

  @override
  State<AIResearchScreen> createState() => _AIResearchScreenState();
}

class _AIResearchScreenState extends State<AIResearchScreen> {
  final searchController = TextEditingController();

  void openQuestion(String title, String prompt) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AskScreen(
          title: title,
          hint: prompt,
        ),
      ),
    );
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(15),
        children: [
          TextField(
            controller: searchController,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Enter your research question...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            onSubmitted: (value) {
              if (value.trim().isNotEmpty) {
                openQuestion('AI Research', value.trim());
              }
            },
          ),
          const SizedBox(height: 15),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'OFFLINE RESEARCH STATUS',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text('Documents: ${BrainSearch.documentCount}'),
                  Text('Brain passages: ${BrainSearch.chunkCount}'),
                  const Text('Mode: Offline source retrieval'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          task(
            context,
            Icons.description,
            Colors.blue,
            'Create Revision Notes',
            'Summarize faulting',
          ),
          task(
            context,
            Icons.book,
            Colors.green,
            'Create Lesson Plan',
            'Create a Geography lesson plan on faulting',
          ),
          task(
            context,
            Icons.video_collection,
            Colors.orange,
            'Create Video Script',
            'Create a teaching video script on faulting',
          ),
          task(
            context,
            Icons.quiz,
            Colors.red,

class AskScreen extends StatefulWidget {
  final String title;
  final String hint;

  const AskScreen({
    super.key,
    required this.title,
    required this.hint,
  });

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final controller = TextEditingController();
  final instructionController = TextEditingController();

  String answer = 'Enter a question and tap ASK AI.';

  String subject = 'All';
  String classLevel = 'All';
  String curriculum = 'All';

  String answerStyle = 'Follow my instructions';

  String responseMode = 'Not started';

  bool loading = false;
  bool useOnline = true;

  final List<Map<String, String>> conversation = [];

  Future<void> ask() async {
    final question = controller.text.trim();

    if (question.isEmpty || loading) return;

    final userMessage = <String, String>{
      'role': 'user',
      'content': question,
    };

    setState(() {
      loading = true;
      answer = 'MTRDF AI is analysing your question...';
      responseMode = 'Processing';
    });

    await Future<void>.delayed(
      const Duration(milliseconds: 50),
    );

    // --------------------------------------------------------
    // STEP 1: SEARCH THE EXISTING OFFLINE LIBRARY
    // --------------------------------------------------------

    final results = BrainSearch.search(
      question,
      subject: subject,
      classLevel: classLevel,
      curriculum: curriculum,
      limit: 8,
    );

    final offlineAnswer = BrainSearch.buildDirectAnswer(
      question,
      results,
    );

    final sourceEvidence = results.map((item) {
      return '''
Document: ${item.documentName}
Subject: ${item.subject}
Class: ${item.classLevel}
Relevance score: ${item.score}
Passage: ${item.text}
''';
    }).join('\n');

    // --------------------------------------------------------
    // STEP 2: TRY ONLINE OPENAI
    // --------------------------------------------------------

    if (useOnline && AiService.instance.isConfigured) {
      try {
        final messages = [
          ...conversation,
          userMessage,
        ];

        final onlineAnswer = await AiService.instance.ask(
          messages: messages,
          subject: subject,
          classLevel: classLevel,
          curriculum: curriculum,
          answerStyle: answerStyle,
          instructions: instructionController.text.trim(),
          sourceEvidence: sourceEvidence.length > 12000
              ? sourceEvidence.substring(0, 12000)
              : sourceEvidence,
        );

        if (!mounted) return;

        setState(() {
          conversation.add(userMessage);

          conversation.add({
            'role': 'assistant',
            'content': onlineAnswer,
          });

          answer = onlineAnswer;
          responseMode = 'OpenAI Online AI';
          loading = false;
        });

        return;
      } catch (e) {
        debugPrint('Online AI failed: $e');
      }
    }

    // --------------------------------------------------------
    // STEP 3: AUTOMATIC OFFLINE FALLBACK
    // --------------------------------------------------------

    final fallback = '''
MTRDF AI 19.0
OFFLINE RESEARCH MODE

Online AI was unavailable or has not been configured.

$offlineAnswer

Note: This response was generated from your local
document library. It is not an OpenAI-generated answer.
''';

    if (!mounted) return;

    setState(() {
      conversation.add(userMessage);

      conversation.add({
        'role': 'assistant',
        'content': offlineAnswer,
      });

      answer = fallback;
      responseMode = 'Offline Research';
      loading = false;
    });
  }

  void clear() {
    controller.clear();

    setState(() {
      conversation.clear();
      answer = 'Enter a question and tap ASK AI.';
      responseMode = 'Not started';
    });
  }

  void applyInstruction(String instruction) {
    instructionController.text = instruction;

    setState(() {
      answerStyle = instruction;
    });
  }

  @override
  void dispose() {
    controller.dispose();
    instructionController.dispose();
    super.dispose();
  }

  Widget filter(
    String label,
    String value,
    List<String> options,
    ValueChanged<String?> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      value: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: options
          .map(
            (v) => DropdownMenuItem(
              value: v,
              child: Text(v),
            ),
          )
          .toList(),
      onChanged: loading ? null : onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Clear conversation',
            onPressed: loading ? null : clear,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            // QUESTION
            TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: widget.hint,
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => ask(),
            ),

            const SizedBox(height: 10),

            // SUBJECT
            filter(
              'Subject',
              subject,
              [
                'All',
                'Geography',
                'History',
                'CRE',
                'IRE',
                'Biology',
                'Chemistry',
                'Physics',
                'English',
                'Mathematics',
                'General',
              ],
              (v) => setState(() => subject = v!),
            ),

            const SizedBox(height: 10),

            // CLASS AND CURRICULUM
            Row(
              children: [
                Expanded(
                  child: filter(
                    'Class',
                    classLevel,
                    [
                      'All',
                      'S1',
                      'S2',
                      'S3',
                      'S4',
                      'S5',
                      'S6',
                      'General',
                    ],
                    (v) => setState(() => classLevel = v!),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: filter(
                    'Curriculum',
                    curriculum,
                    [
                      'All',
                      'CBC',
                      'UNEB',
                      'UACE',
                      'General',
                    ],
                    (v) => setState(() => curriculum = v!),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // RESPONSE STYLE
            TextField(
              controller: instructionController,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Additional instructions',
                hintText:
                    'e.g. Use CK-CU-AP, give 10 points, '
                    'include Ugandan examples...',
                prefixIcon: Icon(Icons.tune),
              ),
            ),

            const SizedBox(height: 8),

            // ONLINE / OFFLINE SWITCH
            Card(
              child: SwitchListTile(
                value: useOnline,
                onChanged: loading
                    ? null
                    : (value) {
                        setState(() => useOnline = value);
                      },
                secondary: const Icon(
                  Icons.cloud_sync,
                  color: brandBlue,
                ),
                title: const Text(
                  'Use Online AI when available',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  useOnline
                      ? 'OpenAI preferred; offline fallback enabled.'
                      : 'Offline document research only.',
                ),
              ),
            ),

            const SizedBox(height: 6),

            // RESPONSE MODE
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Response mode: $responseMode',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: brandBlue,
                ),
              ),
            ),

            const SizedBox(height: 10),

            // ASK BUTTON
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                onPressed: loading ? null : ask,
                icon: const Icon(Icons.auto_awesome),
                label: Text(
                  loading ? 'THINKING...' : 'ASK MTRDF AI',
                ),
              ),
            ),

            // ACTION BUTTONS
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: answer),
                    );

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Answer copied.'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
                TextButton.icon(
                  onPressed: loading ? null : clear,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('New conversation'),
                ),
              ],
            ),

            const Divider(),

            // ANSWER
            Expanded(
              child: loading
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 15),
                          Text(
                            'MTRDF AI is working on your question...',
                          ),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      child: SelectableText(
                        answer,
                        style: const TextStyle(
                          fontSize: 15.5,
                          height: 1.65,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// QUESTION AND ANSWER SCREEN
// ============================================================

class AskScreen extends StatefulWidget {
  final String title;
  final String hint;

  const AskScreen({
    super.key,
    required this.title,
    required this.hint,
  });

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final controller = TextEditingController();

  String answer = 'Enter a question and tap ASK AI.';
  String subject = 'All';
  String classLevel = 'All';
  String curriculum = 'All';

  bool loading = false;

  Future<void> ask() async {
    final question = controller.text.trim();

    if (question.isEmpty) return;

    setState(() {
      loading = true;
      answer = 'Searching relevant academic passages...';
    });

    await Future<void>.delayed(
      const Duration(milliseconds: 50),
    );

    final results = BrainSearch.search(
      question,
      subject: subject,
      classLevel: classLevel,
      curriculum: curriculum,
    );

    final output = BrainSearch.buildDirectAnswer(
      question,
      results,
    );

    if (!mounted) return;

    setState(() {
      answer = output;
      loading = false;
    });
  }

  void clear() {
    controller.clear();

    setState(() {
      answer = 'Enter a question and tap ASK AI.';
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Widget filter(
    String label,
    String value,
    List<String> options,
    ValueChanged<String?> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      value: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: options
          .map((v) => DropdownMenuItem(value: v, child: Text(v)))
          .toList(),
      onChanged: loading ? null : onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          children: [
            TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: widget.hint,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => ask(),
            ),
            const SizedBox(height: 12),
            filter(
              'Search subject',
              subject,
              [
                'All',
                'Geography',
                'History',
                'CRE',
                'IRE',
                'Biology',
                'Chemistry',
                'Physics',
                'English',
                'Mathematics',
                'General',
              ],
              (v) => setState(() => subject = v!),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: filter(
                    'Class',
                    classLevel,
                    ['All', 'S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'General'],
                    (v) => setState(() => classLevel = v!),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: filter(
                    'Curriculum',
                    curriculum,
                    ['All', 'CBC', 'UNEB', 'UACE', 'General'],
                    (v) => setState(() => curriculum = v!),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 55,
              child: FilledButton(
                onPressed: loading ? null : ask,
                child: Text(loading ? 'SEARCHING...' : 'ASK AI'),
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: answer),
                    );

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Answer copied')),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
                TextButton.icon(
                  onPressed: clear,
                  icon: const Icon(Icons.delete),
                  label: const Text('Clear'),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: loading
                  ? const Center(
                      child: CircularProgressIndicator(),
                    )
                  : SingleChildScrollView(
                      child: SelectableText(
                        answer,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.65,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// ORGANIZED DOCUMENT LIBRARY
// ============================================================

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String search = '';

  @override
  Widget build(BuildContext context) {
    final docs = BrainSearch.documents.where((d) {
      return d.name.toLowerCase().contains(search.toLowerCase()) ||
          d.subject.toLowerCase().contains(search.toLowerCase()) ||
          d.classLevel.toLowerCase().contains(search.toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('My Organized Library')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search documents...',
              ),
              onChanged: (v) => setState(() => search = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Documents: ${BrainSearch.documentCount}'),
                Text('Passages: ${BrainSearch.chunkCount}'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: docs.isEmpty
                ? Center(
                    child: Text(
                      BrainSearch.documentCount == 0
                          ? 'No organized documents yet.\nImport PDF / DOCX / TXT.'
                          : 'No matching documents found.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.builder(
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final d = docs[i];

                      return Card(
                        child: ListTile(
                          leading: const Icon(
                            Icons.description,
                            color: brandBlue,
                          ),
                          title: Text(
                            d.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            '${d.subject} • ${d.classLevel} • ${d.curriculum}\n'
                            '${d.text.length} characters',
                          ),
                          isThreeLine: true,
                          trailing: IconButton(
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.red,
                            ),
                            onPressed: () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Delete document?'),
                                  content: Text(
                                    'Delete ${d.name} and its associated passages?',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('CANCEL'),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, true),
                                      child: const Text('DELETE'),
                                    ),
                                  ],
                                ),
                              );

                              if (confirmed == true) {
                                await BrainSearch.deleteDocument(d.id);

                                if (mounted) setState(() {});
                              }
                            },
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// MWALIMU GUIDE
// ============================================================

class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final guides = [
      'MTRDF ANSWER ORGANIZATION',
      'CK - Content Knowledge',
      'CU - Conceptual Understanding',
      'AP - Application',
      'UNEB examination response guidance',
      'CBC lesson planning',
      'Continuous assessment guidance',
      'Geography and History teaching strategies',
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Mwalimu Guide')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MTRDF ANSWER ORGANIZATION GUIDE',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 18),
                  Text(
                    'CK - CONTENT KNOWLEDGE',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Identify the relevant geographical or historical concept.',
                  ),
                  SizedBox(height: 15),
                  Text(
                    'CU - CONCEPTUAL UNDERSTANDING',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Explain the concept, its processes and relationships.',
                  ),
                  SizedBox(height: 15),
                  Text(
                    'AP - APPLICATION',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Apply the explanation to a geographical or historical example, location or practical situation.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          ...guides.map(
            (item) => Card(
              child: ListTile(
                leading: const Icon(
                  Icons.menu_book,
                  color: brandBlue,
                ),
                title: Text(item),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// PERFORMANCE TRACKER
// ============================================================

class PerformanceScreen extends StatelessWidget {
  const PerformanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Performance Tracker')),
      body: ListView(
        padding: const EdgeInsets.all(15),
        children: const [
          Card(
            child: ListTile(
              leading: Icon(Icons.assessment, color: brandBlue),
              title: Text('Assessment planning'),
              subtitle: Text(
                'Organise learner assessments and examination activities.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: Icon(Icons.groups, color: Colors.green),
              title: Text('Learner progress'),
              subtitle: Text(
                'Monitor learner performance and progress.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: Icon(Icons.bar_chart, color: Colors.orange),
              title: Text('Performance analysis'),
              subtitle: Text(
                'Prepare to analyse assessment results and identify learning gaps.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: Icon(Icons.assignment, color: Colors.purple),
              title: Text('Continuous assessment'),
              subtitle: Text(
                'Support assessment records and planning.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
            ListTile(
  leading: const Icon(Icons.cloud_sync),
  title: const Text('AI Connection'),
  subtitle: const Text('Configure and test online AI'),
  trailing: const Icon(Icons.arrow_forward_ios),
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const BackendSettingsScreen(),
      ),
    );
  },
),
            
class BackendSettingsScreen extends StatefulWidget {
  const BackendSettingsScreen({super.key});

  @override
  State<BackendSettingsScreen> createState() =>
      _BackendSettingsScreenState();
}

class _BackendSettingsScreenState
    extends State<BackendSettingsScreen> {
  late final TextEditingController _urlController;

  bool _saving = false;
  bool _testing = false;
  String _status = 'Connection has not been tested.';
  bool? _connected;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: AiService.instance.baseUrl,
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _saveUrl() async {
    setState(() {
      _saving = true;
      _status = 'Saving backend address...';
      _connected = null;
    });

    try {
      await AiService.instance.saveBaseUrl(_urlController.text);

      if (!mounted) return;

      setState(() {
        _status = 'Backend address saved.';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('MTRDF AI backend address saved.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _status = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _status = 'Testing connection to MTRDF AI...';
      _connected = null;
    });

    try {
      final result = await AiService.instance.checkConnection();

      if (!mounted) return;

      setState(() {
        _connected = true;
        _status =
            'Connected successfully. '
            'Service: ${result['service'] ?? 'MTRDF AI'}'
            ' | Version: ${result['version'] ?? 'Unknown'}'
            ' | Model: ${result['model'] ?? 'Unknown'}';
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _connected = false;
        _status = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  Future<void> _removeUrl() async {
    await AiService.instance.clearBaseUrl();

    if (!mounted) return;

    _urlController.clear();

    setState(() {
      _connected = null;
      _status = 'Backend address removed. Offline mode remains available.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Connection'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Icon(
            Icons.cloud_sync,
            size: 64,
          ),
          const SizedBox(height: 12),
          Text(
            'Connect MTRDF AI to its online research engine',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          const Text(
            'Enter the URL of your deployed Node.js backend. '
            'The application will use this server to access OpenAI. '
            'Your offline document library remains available.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Backend URL',
              hintText: 'https://your-backend.onrender.com',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.link),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : _saveUrl,
              icon: const Icon(Icons.save),
              label: Text(_saving ? 'Saving...' : 'Save backend URL'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _testing ? null : _testConnection,
              icon: const Icon(Icons.wifi_tethering),
              label: Text(
                _testing ? 'Testing...' : 'Test connection',
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: _removeUrl,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Remove backend URL'),
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Connection status',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        _connected == true
                            ? Icons.check_circle
                            : _connected == false
                                ? Icons.error
                                : Icons.info_outline,
                        color: _connected == true
                            ? Colors.green
                            : _connected == false
                                ? Colors.red
                                : null,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_status)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Security: Never enter your OpenAI API key here. '
            'The key belongs in the private environment variables '
            'of your Node.js hosting service.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
