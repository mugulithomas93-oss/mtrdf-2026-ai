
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
const String appVersion = '18.0.0';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BrainStore.load();
  runApp(const MTRDFApp());
}

// ============================================================
// DOCUMENT EXTRACTION
// ============================================================

String extractPdfText(List<int> bytes) {
  PdfDocument? pdf;
  try {
    pdf = PdfDocument(inputBytes: bytes);
    return PdfTextExtractor(pdf).extractText().trim();
  } catch (e) {
    return '';
  } finally {
    pdf?.dispose();
  }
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
            .replaceAll(RegExp(r'<w:br[^>]*/>'), '\n');

        final plain = formatted.replaceAll(
          RegExp(r'<[^>]+>'),
          ' ',
        );

        return plain
            .replaceAll('&amp;', '&')
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll('&quot;', '"')
            .replaceAll('&apos;', "'")
            .replaceAll(RegExp(r'[ \t]+'), ' ')
            .replaceAll(RegExp(r'\n\s*\n+'), '\n\n')
            .trim();
      }
    }
  } catch (_) {}
  return '';
}

// ============================================================
// DOCUMENT MODEL
// ============================================================

class MTRDFDocument {
  final String id;
  String name;
  String subject;
  String classLevel;
  String curriculum;
  String text;
  bool saved;
  final DateTime importedAt;

  MTRDFDocument({
    required this.id,
    required this.name,
    required this.subject,
    required this.classLevel,
    required this.curriculum,
    required this.text,
    this.saved = false,
    required this.importedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'subject': subject,
    'classLevel': classLevel,
    'curriculum': curriculum,
    'text': text,
    'saved': saved,
    'importedAt': importedAt.toIso8601String(),
  };

  factory MTRDFDocument.fromJson(Map<String, dynamic> j) {
    return MTRDFDocument(
      id: j['id']?.toString() ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: j['name']?.toString() ?? 'Untitled document',
      subject: j['subject']?.toString() ?? 'General',
      classLevel: j['classLevel']?.toString() ?? 'General',
      curriculum: j['curriculum']?.toString() ?? 'General',
      text: j['text']?.toString() ?? '',
      saved: j['saved'] == true,
      importedAt: DateTime.tryParse(
        j['importedAt']?.toString() ?? '',
      ) ?? DateTime.now(),
    );
  }
}

class BrainPassage {
  final String text;
  final String source;
  final String subject;
  final String classLevel;
  final String curriculum;

  const BrainPassage({
    required this.text,
    required this.source,
    this.subject = 'General',
    this.classLevel = 'General',
    this.curriculum = 'General',
  });

  Map<String, dynamic> toJson() => {
    'text': text,
    'source': source,
    'subject': subject,
    'classLevel': classLevel,
    'curriculum': curriculum,
  };

  factory BrainPassage.fromJson(Map<String, dynamic> j) {
    return BrainPassage(
      text: j['text']?.toString() ??
          j['content']?.toString() ?? '',
      source: j['source']?.toString() ??
          j['docName']?.toString() ??
          j['name']?.toString() ?? 'Imported brain',
      subject: j['subject']?.toString() ?? 'General',
      classLevel: j['classLevel']?.toString() ?? 'General',
      curriculum: j['curriculum']?.toString() ?? 'General',
    );
  }
}

class SearchResult {
  final String text;
  final String source;
  final String subject;
  final int score;

  const SearchResult({
    required this.text,
    required this.source,
    required this.subject,
    required this.score,
  });
}

// ============================================================
// OFFLINE KNOWLEDGE DATABASE
// ============================================================

class BrainStore {
  static final List<MTRDFDocument> documents = [];
  static final List<BrainPassage> passages = [];
  static final List<BrainPassage> legacyPassages = [];

  static bool loaded = false;
  static String lastImported = '';

  static int get documentCount => documents.length;

  static int get chunkCount =>
      passages.length + legacyPassages.length;

  static int get totalCharacters =>
      documents.fold(0, (sum, d) => sum + d.text.length);

  static Future<Directory> get _directory =>
      getApplicationDocumentsDirectory();

  static Future<File> get _documentsFile async {
    final dir = await _directory;
    return File('${dir.path}/mtrdf_documents_v18.json');
  }

  static Future<File> get _brainFile async {
    final dir = await _directory;
    return File('${dir.path}/mtrdf_brain_v18.json');
  }

  static Future<File> get _legacyFile async {
    final dir = await _directory;
    return File('${dir.path}/mtrdf_legacy_brain_v18.json');
  }

  static List<BrainPassage> makePassages(MTRDFDocument doc) {
    final output = <BrainPassage>[];
    final text = doc.text.replaceAll(RegExp(r'\s+'), ' ').trim();

    const size = 900;
    const overlap = 150;

    int start = 0;

    while (start < text.length) {
      int end = (start + size).clamp(0, text.length);

      if (end < text.length) {
        final dot = text.lastIndexOf('. ', end);
        if (dot > start + 200) end = dot + 1;
      }

      final section = text.substring(start, end).trim();

      if (section.length >= 30) {
        output.add(BrainPassage(
          text: section,
          source: doc.name,
          subject: doc.subject,
          classLevel: doc.classLevel,
          curriculum: doc.curriculum,
        ));
      }

      if (end >= text.length) break;
      start = end - overlap;
    }

    return output;
  }

  static Future<void> load() async {
    if (loaded) return;

    try {
      final file = await _documentsFile;

      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());

        if (data is List) {
          documents
            ..clear()
            ..addAll(data.whereType<Map>().map(
              (e) => MTRDFDocument.fromJson(
                Map<String, dynamic>.from(e),
              ),
            ));
        }
      }
    } catch (_) {
      documents.clear();
    }

    try {
      final file = await _brainFile;

      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());

        if (data is List) {
          passages
            ..clear()
            ..addAll(data.whereType<Map>().map(
              (e) => BrainPassage.fromJson(
                Map<String, dynamic>.from(e),
              ),
            ));
        }
      }
    } catch (_) {
      passages.clear();
    }

    try {
      final file = await _legacyFile;

      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());

        if (data is List) {
          legacyPassages
            ..clear()
            ..addAll(data.whereType<Map>().map(
              (e) => BrainPassage.fromJson(
                Map<String, dynamic>.from(e),
              ),
            ));
        }
      }
    } catch (_) {
      legacyPassages.clear();
    }

    // Recover passages if a document database exists
    // but its brain database is missing or empty.
    if (passages.isEmpty && documents.isNotEmpty) {
      for (final doc in documents) {
        passages.addAll(makePassages(doc));
      }
      await saveAll();
    }

    // Load bundled TXT teaching resources.
    if (documents.isEmpty) {
      try {
        final manifest = await rootBundle.loadString(
          'AssetManifest.json',
        );

        final Map<String, dynamic> assets = jsonDecode(manifest);

        for (final path in assets.keys.where(
          (p) => p.startsWith('assets/books/') &&
              p.toLowerCase().endsWith('.txt'),
        )) {
          try {
            final text = await rootBundle.loadString(path);

            if (text.trim().length >= 30) {
              final doc = MTRDFDocument(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                name: path.split('/').last,
                subject: 'General',
                classLevel: 'General',
                curriculum: 'General',
                text: text,
                importedAt: DateTime.now(),
              );

              documents.add(doc);
              passages.addAll(makePassages(doc));
            }
          } catch (_) {}
        }

        if (documents.isNotEmpty) await saveAll();
      } catch (_) {}
    }

    loaded = true;
  }

  static Future<void> saveAll() async {
    try {
      final docs = await _documentsFile;
      final brain = await _brainFile;
      final legacy = await _legacyFile;

      await docs.writeAsString(jsonEncode(
        documents.map((d) => d.toJson()).toList(),
      ));

      await brain.writeAsString(jsonEncode(
        passages.map((p) => p.toJson()).toList(),
      ));

      await legacy.writeAsString(jsonEncode(
        legacyPassages.map((p) => p.toJson()).toList(),
      ));
    } catch (_) {}
  }

  static Future<bool> importDocument({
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

      final duplicate = documents.any(
        (d) => d.name == picked.name && d.text == extracted,
      );

      if (duplicate) return false;

      final doc = MTRDFDocument(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: picked.name,
        subject: subject,
        classLevel: classLevel,
        curriculum: curriculum,
        text: extracted,
        importedAt: DateTime.now(),
      );

      documents.add(doc);
      passages.addAll(makePassages(doc));

      lastImported = picked.name;

      await saveAll();

      return true;
    } catch (_) {
      return false;
    }
  }

  // Import old brain.json without deleting or overwriting
  // existing documents or passages.
  static Future<int> importOldBrain() async {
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

      for (final item in decoded.whereType<Map>()) {
        final passage = BrainPassage.fromJson(
          Map<String, dynamic>.from(item),
        );

        if (passage.text.trim().length < 30) continue;

        final exists = legacyPassages.any(
          (p) => p.text == passage.text,
        );

        final existsInNewBrain = passages.any(
          (p) => p.text == passage.text,
        );

        if (!exists && !existsInNewBrain) {
          legacyPassages.add(passage);
          added++;
        }
      }

      await saveAll();
      return added;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> deleteDocument(String id) async {
    final selected = documents.where((d) => d.id == id).toList();

    documents.removeWhere((d) => d.id == id);

    if (selected.isNotEmpty) {
      final name = selected.first.name;
      passages.removeWhere((p) => p.source == name);
    }

    await saveAll();
  }

  static Future<void> toggleSaved(String id) async {
    final index = documents.indexWhere((d) => d.id == id);

    if (index < 0) return;

    documents[index].saved = !documents[index].saved;

    await saveAll();
  }

  static Future<void> renameDocument(
    String id,
    String newName,
  ) async {
    final index = documents.indexWhere((d) => d.id == id);

    if (index < 0 || newName.trim().isEmpty) return;

    final oldName = documents[index].name;
    documents[index].name = newName.trim();

    for (int i = 0; i < passages.length; i++) {
      if (passages[i].source == oldName) {
        final p = passages[i];
        passages[i] = BrainPassage(
          text: p.text,
          source: newName.trim(),
          subject: p.subject,
          classLevel: p.classLevel,
          curriculum: p.curriculum,
        );
      }
    }

    await saveAll();
  }

  // Improved keyword search with phrase matching and
  // a small relevance bonus for matching titles.
  static List<SearchResult> search(
    String question, {
    String subject = 'All',
    String classLevel = 'All',
    int limit = 8,
  }) {
    final normalized = question.toLowerCase().trim();

    const stopWords = {
      'what', 'when', 'where', 'which', 'who', 'why', 'how',
      'define', 'explain', 'describe', 'discuss', 'outline',
      'state', 'give', 'mention', 'the', 'and', 'for', 'with',
      'from', 'that', 'this', 'are', 'was', 'were', 'is',
      'of', 'in', 'to', 'a', 'an', 'on', 'by', 'it', 'its',
      'importance', 'causes', 'effects', 'ways', 'measures',
      'control', 'controlling', 'strategies', 'account',
      'write', 'about', 'list', 'show',
    };

    final words = normalized
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3 && !stopWords.contains(w))
        .toSet()
        .toList();

    if (words.isEmpty) return [];

    final all = [...passages, ...legacyPassages];
    final results = <SearchResult>[];

    for (final p in all) {
      if (subject != 'All' && p.subject != subject) continue;
      if (classLevel != 'All' && p.classLevel != classLevel) continue;

      final text = p.text.toLowerCase();
      int score = 0;

      for (final word in words) {
        if (text.contains(word)) score += 4;
      }

      if (text.contains(normalized)) score += 10;

      if (p.source.toLowerCase().contains(normalized)) {
        score += 3;
      }

      if (score > 0) {
        results.add(SearchResult(
          text: p.text,
          source: p.source,
          subject: p.subject,
          score: score,
        ));
      }
    }

    results.sort((a, b) => b.score.compareTo(a.score));

    // Remove duplicate passages.
    final unique = <SearchResult>[];
    final seen = <String>{};

    for (final result in results) {
      final key = result.text.toLowerCase().trim();

      if (seen.add(key)) unique.add(result);
      if (unique.length >= limit) break;
    }

    return unique;
  }

  static String buildAnswer(
    String question,
    List<SearchResult> results,
  ) {
    if (results.isEmpty) {
      return '''
MTRDF - 2026 AI

No sufficiently relevant passage was found in your current library for:

"$question"

Your library currently contains:
Documents: $documentCount
Brain passages: $chunkCount

Suggestions:
1. Check the spelling of your topic.
2. Upload the relevant Geography or History textbook.
3. Try a more specific keyword or phrase.

Note: No textbook-based answer can be verified when relevant source material is unavailable.
''';
    }

    final output = StringBuffer();

    output.writeln('MTRDF - 2026 AI');
    output.writeln('SOURCE-BASED RESEARCH RESPONSE');
    output.writeln('');
    output.writeln('Question: $question');
    output.writeln('');
    output.writeln('Relevant information retrieved from your library:');
    output.writeln('');

    final seenSentences = <String>{};
    final sentences = <String>[];

    for (final result in results) {
      final parts = result.text.split(
        RegExp(r'(?<=[.!?])\s+'),
      );

      for (final part in parts) {
        final sentence = part.trim().replaceAll(
          RegExp(r'\s+'),
          ' ',
        );

        if (sentence.length < 25 || sentence.length > 450) {
          continue;
        }

        final key = sentence.toLowerCase();

        if (seenSentences.add(key)) {
          sentences.add(sentence);
        }
      }

      if (sentences.length >= 12) break;
    }

    if (sentences.isEmpty) {
      output.writeln(results.first.text);
    } else {
      for (int i = 0; i < sentences.length && i < 10; i++) {
        output.writeln('${i + 1}. ${sentences[i]}');
        output.writeln('');
      }
    }

    output.writeln('MTRDF ANSWER ORGANIZATION GUIDE');
    output.writeln('');
    output.writeln('CK - Content Knowledge:');
    output.writeln('Identify the relevant geographical or historical concept.');
    output.writeln('');
    output.writeln('CU - Conceptual Understanding:');
    output.writeln('Explain the retrieved information and its meaning.');
    output.writeln('');
    output.writeln('AP - Application:');
    output.writeln('Apply the concept using a relevant example or evidence from the source.');
    output.writeln('');
    output.writeln('SOURCE REFERENCES');

    final sources = results.map((r) => r.source).toSet();

    for (final source in sources) {
      output.writeln('• $source');
    }

    output.writeln('');
    output.writeln('Retrieved from the offline MTRDF knowledge library.');
    output.writeln('The CK/CU/AP guide is a response structure, not independently generated textbook evidence.');

    return output.toString();
  }
}

// ============================================================
// APPLICATION THEME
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
        cardTheme: CardThemeData(
          elevation: 1,
          color: const Color(0xFFF5F5FB),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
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
// LOGIN SCREEN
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
    final e = email.text.trim();
    final p = password.text;

    if (e.isEmpty || p.isEmpty) {
      setState(() => error = 'Please enter your email and password.');
      return;
    }

    if (!e.contains('@') || !e.contains('.')) {
      setState(() => error = 'Enter a valid email address.');
      return;
    }

    if (p.length < 4) {
      setState(() => error = 'Password must contain at least 4 characters.');
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => const TeacherHome(),
      ),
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
                  const SizedBox(height: 24),
                  const CircleAvatar(
                    radius: 58,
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
                    style: TextStyle(color: Colors.grey, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'MTRDF - 2026 AI',
                    style: TextStyle(
                      color: brandBlue,
                      fontSize: 29,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Text(
                    'EDUCATIONAL RESEARCH ASSISTANT',
                    style: TextStyle(
                      color: Colors.orange,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Ugandan secondary school teachers\nGeography • History • Other subjects',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 16),
                  ),
                  const SizedBox(height: 30),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.person_outline),
                      labelText: 'Email / Username',
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: password,
                    obscureText: true,
                    onSubmitted: (_) => login(),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.lock_outline),
                      labelText: 'Password',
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
                    height: 54,
                    child: FilledButton(
                      onPressed: login,
                      child: const Text(
                        'CONTINUE',
                        style: TextStyle(fontSize: 17),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Demo access: any valid email and password of 4+ characters.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Demo login only. Secure authentication is required before public release.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.deepOrange, fontSize: 11),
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
// TEACHER DASHBOARD
// ============================================================

class TeacherHome extends StatefulWidget {
  const TeacherHome({super.key});

  @override
  State<TeacherHome> createState() => _TeacherHomeState();
}

class _TeacherHomeState extends State<TeacherHome> {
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
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => page),
          );
          if (mounted) setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: color,
                radius: 25,
                child: Icon(icon, color: Colors.white, size: 27),
              ),
              const Spacer(),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.black54,
                  fontSize: 13,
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
            icon: const Icon(Icons.info_outline),
            onPressed: () {
              showAboutDialog(
                context: context,
                applicationName: 'MTRDF - 2026 AI',
                applicationVersion: appVersion,
                children: const [
                  Text('Educational Research and Development Assistant.'),
                  Text('Offline academic document retrieval.'),
                ],
              );
            },
          ),
        ],
      ),
      body: GridView.count(
        padding: const EdgeInsets.all(16),
        crossAxisCount: 2,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
        childAspectRatio: 0.96,
        children: [
          homeCard(
            context, Icons.upload_file, Colors.blue,
            'Smart Upload', 'Import PDF, DOCX and TXT',
            const UploadScreen(),
          ),
          homeCard(
            context, Icons.folder_open, Colors.green,
            'My Organized Library',
            '${BrainStore.documentCount} saved documents',
            const LibraryScreen(),
          ),
          homeCard(
            context, Icons.bookmark, Colors.orange,
            'Saved Resources', 'Browse saved materials',
            const SavedScreen(),
          ),
          homeCard(
            context, Icons.auto_awesome, Colors.purple,
            'AI Studio', 'Summaries and study questions',
            const AIStudioScreen(),
          ),
          homeCard(
            context, Icons.search, Colors.red,
            'AI Research', 'Search your own books offline',
            const AIResearchScreen(),
          ),
          homeCard(
            context, Icons.school, Colors.teal,
            'Mwalimu Guide', 'Teaching support and guidance',
            const GuideScreen(),
          ),
          homeCard(
            context, Icons.assessment, Colors.indigo,
            'Performance Tracker', 'Marks and learner progress',
            const PerformanceScreen(),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// SMART UPLOAD CENTER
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
  String status = 'Select a document to add it to your offline library.';
  bool loading = false;

  Future<void> upload() async {
    setState(() {
      loading = true;
      status = 'Extracting and organizing your document...';
    });

    final success = await BrainStore.importDocument(
      subject: subject,
      classLevel: classLevel,
      curriculum: curriculum,
    );

    if (!mounted) return;

    setState(() {
      loading = false;
      status = success
          ? '''
Successfully imported: ${BrainStore.lastImported}

Document saved.
Library: ${BrainStore.documentCount} documents
Characters: ${BrainStore.totalCharacters}
Brain: ${BrainStore.chunkCount} passages
'''
          : 'No document imported. Check the file format and whether it contains extractable text.';
    });
  }

  Future<void> importLegacy() async {
    setState(() {
      loading = true;
      status = 'Recovering old brain data...';
    });

    final count = await BrainStore.importOldBrain();

    if (!mounted) return;

    setState(() {
      loading = false;
      status = count > 0
          ? 'Recovered $count passages. Existing documents were preserved.\nBrain: ${BrainStore.chunkCount} passages.'
          : 'No new passages imported. Check your old brain.json file.';
    });
  }

  Widget dropdown(
    String label,
    String value,
    List<String> options,
    ValueChanged<String?> changed,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: DropdownButtonFormField<String>(
        value: value,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: options.map(
          (v) => DropdownMenuItem(value: v, child: Text(v)),
        ).toList(),
        onChanged: loading ? null : changed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smart Upload Center')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Organize this document',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 18),
                  dropdown(
                    'Class level',
                    classLevel,
                    ['S1','S2','S3','S4','S5','S6','General'],
                    (v) => setState(() => classLevel = v!),
                  ),
                  dropdown(
                    'Subject',
                    subject,
                    [
                      'Geography','History','CRE','IRE',
                      'Biology','Chemistry','Physics',
                      'English','Mathematics','General',
                    ],
                    (v) => setState(() => subject = v!),
                  ),
                  dropdown(
                    'Curriculum / examination',
                    curriculum,
                    ['CBC','UNEB','UACE','General'],
                    (v) => setState(() => curriculum = v!),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: loading ? null : upload,
              icon: const Icon(Icons.file_open),
              label: Text(
                loading ? 'PROCESSING...' : 'SELECT PDF / DOCX / TXT',
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: loading ? null : importLegacy,
            icon: const Icon(Icons.psychology),
            label: const Text('IMPORT OLD brain.json'),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(status),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.folder, color: brandBlue),
              title: const Text('My Organized Library'),
              subtitle: Text(
                '${BrainStore.documentCount} documents • '
                '${BrainStore.totalCharacters} characters • '
                '${BrainStore.chunkCount} passages',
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
// ORGANIZED LIBRARY
// ============================================================

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String filter = 'All';

  @override
  Widget build(BuildContext context) {
    final docs = BrainStore.documents.where(
      (d) => filter == 'All' || d.subject == filter,
    ).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('My Organized Library')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: DropdownButtonFormField<String>(
              value: filter,
              decoration: const InputDecoration(
                labelText: 'Filter by subject',
              ),
              items: [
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
              ].map(
                (v) => DropdownMenuItem(value: v, child: Text(v)),
              ).toList(),
              onChanged: (v) => setState(() => filter = v ?? 'All'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              '${BrainStore.documentCount} documents • '
              '${BrainStore.totalCharacters} characters • '
              '${BrainStore.chunkCount} passages',
              style: const TextStyle(color: Colors.black54),
            ),
          ),
          Expanded(
            child: docs.isEmpty
                ? const Center(
                    child: Text(
                      'No documents found.\nUse Smart Upload to import resources.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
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
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${d.subject} • ${d.classLevel} • ${d.curriculum}\n'
                            '${d.text.length} characters',
                          ),
                          isThreeLine: true,
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) async {
                              if (v == 'save') {
                                await BrainStore.toggleSaved(d.id);
                              } else if (v == 'rename') {
                                final controller = TextEditingController(
                                  text: d.name,
                                );

                                final name = await showDialog<String>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Rename document'),
                                    content: TextField(
                                      controller: controller,
                                      decoration: const InputDecoration(
                                        labelText: 'Document name',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(
                                          ctx,
                                          controller.text,
                                        ),
                                        child: const Text('Save'),
                                      ),
                                    ],
                                  ),
                                );

                                if (name != null) {
                                  await BrainStore.renameDocument(
                                    d.id,
                                    name,
                                  );
                                }
                              } else if (v == 'delete') {
                                final confirmed =
                                    await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Delete document?'),
                                    content: Text(
                                      'Delete ${d.name} and its indexed passages?',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Delete'),
                                      ),
                                    ],
                                  ),
                                );

                                if (confirmed == true) {
                                  await BrainStore.deleteDocument(d.id);
                                }
                              }

                              if (mounted) setState(() {});
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'save',
                                child: Text(
                                  d.saved ? 'Remove from saved' : 'Save resource',
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'rename',
                                child: Text('Rename'),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DocumentView(document: d),
                            ),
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
// DOCUMENT READER
// ============================================================

class DocumentView extends StatelessWidget {
  final MTRDFDocument document;

  const DocumentView({super.key, required this.document});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          document.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.bookmark_add_outlined),
            onPressed: () async {
              await BrainStore.toggleSaved(document.id);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Saved status updated')),
              );
            },
          ),
        ],
      ),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              document.name,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${document.subject} • ${document.classLevel} • ${document.curriculum}',
              style: const TextStyle(color: Colors.black54),
            ),
            const Divider(height: 25),
            Text(
              document.text,
              style: const TextStyle(fontSize: 16, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// SAVED RESOURCES
// ============================================================

class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  @override
  Widget build(BuildContext context) {
    final saved = BrainStore.documents.where((d) => d.saved).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('My Saved Resources')),
      body: saved.isEmpty
          ? const Center(
              child: Text(
                'No saved resources yet.\nSave documents from your Organized Library.',
                textAlign: TextAlign.center,
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: saved.length,
              itemBuilder: (context, i) {
                final d = saved[i];

                return Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.bookmark,
                      color: Colors.orange,
                    ),
                    title: Text(d.name),
                    subtitle: Text('${d.subject} • ${d.classLevel}'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DocumentView(document: d),
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.bookmark_remove),
                      onPressed: () async {
                        await BrainStore.toggleSaved(d.id);
                        setState(() {});
                      },
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ============================================================
// AI RESEARCH
// ============================================================

class AIResearchScreen extends StatelessWidget {
  const AIResearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Research Studio')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Text(
            'Knowledge library: ${BrainStore.documentCount} documents • '
            '${BrainStore.chunkCount} passages',
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 15),
          researchTask(
            context,
            Icons.question_answer,
            Colors.red,
            'Solve UNEB Questions',
            'Enter a Geography or History question',
          ),
          researchTask(
            context,
            Icons.search,
            Colors.blue,
            'Search My Books',
            'Enter a topic or keyword',
          ),
          researchTask(
            context,
            Icons.description,
            Colors.green,
            'Explain a Concept',
            'Explain a concept using my uploaded books',
          ),
          researchTask(
            context,
            Icons.list_alt,
            Colors.purple,
            'CK - CU - AP Response Guide',
            'Enter an examination question',
          ),
        ],
      ),
    );
  }
}

Widget researchTask(
  BuildContext context,
  IconData icon,
  Color color,
  String title,
  String hint,
) {
  return Card(
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: color,
        child: Icon(icon, color: Colors.white),
      ),
      title: Text(title),
      subtitle: Text(hint),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AskScreen(title: title, hint: hint),
        ),
      ),
    ),
  );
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

  String answer = 'Enter your question and tap Ask.';
  String subject = 'All';
  bool loading = false;

  void ask() {
    final question = controller.text.trim();

    if (question.isEmpty) return;

    setState(() => loading = true);

    final results = BrainStore.search(
      question,
      subject: subject,
    );

    final response = BrainStore.buildAnswer(
      question,
      results,
    );

    setState(() {
      answer = response;
      loading = false;
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: widget.hint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: subject,
              decoration: const InputDecoration(
                labelText: 'Search subject',
              ),
              items: [
                'All',
                'Geography',
                'History',
                'CRE',
                'IRE',
                'General',
              ].map(
                (v) => DropdownMenuItem(value: v, child: Text(v)),
              ).toList(),
              onChanged: (v) => setState(() => subject = v ?? 'All'),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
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
                      const SnackBar(content: Text('Copied successfully')),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
                TextButton.icon(
                  onPressed: () => setState(
                    () => answer = 'Enter your question and tap Ask.',
                  ),
                  icon: const Icon(Icons.delete),
                  label: const Text('Clear'),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(
                  loading ? 'Searching your knowledge library...' : answer,
                  style: const TextStyle(
                    fontSize: 15,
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
// AI STUDIO
// ============================================================

class AIStudioScreen extends StatelessWidget {
  const AIStudioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MTRDF AI Studio')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Text(
            'Academic production workspace',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          studioTask(
            context,
            Icons.summarize,
            'Summarize to Notes',
            'Summarize the topic',
          ),
          studioTask(
            context,
            Icons.menu_book,
            'Create Revision Notes',
            'Create revision notes on the topic',
          ),
          studioTask(
            context,
            Icons.quiz,
            'Create Tests',
            'Create examination questions on the topic',
          ),
          studioTask(
            context,
            Icons.edit_document,
            'Create Lesson Plan',
            'Create a lesson plan on the topic',
          ),
          studioTask(
            context,
            Icons.video_library,
            'Create Educational Video Script',
            'Create a video script on the topic',
          ),
        ],
      ),
    );
  }
}

Widget studioTask(
  BuildContext context,
  IconData icon,
  String title,
  String hint,
) {
  return Card(
    child: ListTile(
      leading: Icon(icon, color: brandBlue, size: 30),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AskScreen(title: title, hint: hint),
        ),
      ),
    ),
  );
}

// ============================================================
// MWALIMU GUIDE
// ============================================================

class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final topics = [
      'CBC teaching and learning',
      'UNEB examination preparation',
      'CK - CU - AP response methodology',
      'Lesson planning',
      'Continuous assessment',
      'Geography teaching',
      'History teaching',
      'Assessment and marking',
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Mwalimu Guide')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: topics.map((topic) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.school, color: brandBlue),
              title: Text(topic),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AskScreen(
                    title: topic,
                    hint: 'Ask a question about $topic',
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ============================================================
// PERFORMANCE TRACKER
// ============================================================

class PerformanceScreen extends StatefulWidget {
  const PerformanceScreen({super.key});

  @override
  State<PerformanceScreen> createState() => _PerformanceScreenState();
}

class _PerformanceScreenState extends State<PerformanceScreen> {
  final nameController = TextEditingController();
  final subjectController = TextEditingController();
  final markController = TextEditingController();
  final maximumController = TextEditingController(text: '100');

  final List<Map<String, dynamic>> records = [];

  double get average {
    if (records.isEmpty) return 0;

    final percentages = records.map(
      (r) => r['mark'] as double,
    );

    return percentages.reduce((a, b) => a + b) / records.length;
  }

  Future<void> saveRecord() async {
    final name = nameController.text.trim();
    final subject = subjectController.text.trim();
    final mark = double.tryParse(markController.text);
    final maximum = double.tryParse(maximumController.text);

    if (name.isEmpty || subject.isEmpty ||
        mark == null || maximum == null ||
        maximum <= 0 || mark < 0 || mark > maximum) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter valid learner, subject and marks.'),
        ),
      );
      return;
    }

    setState(() {
      records.add({
        'name': name,
        'subject': subject,
        'mark': mark / maximum * 100,
      });

      nameController.clear();
      subjectController.clear();
      markController.clear();
    });

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mtrdf_performance_v18', jsonEncode(records));
  }

  Future<void> loadRecords() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('mtrdf_performance_v18');

    if (saved == null) return;

    final decoded = jsonDecode(saved);

    if (decoded is List && mounted) {
      setState(() {
        records
          ..clear()
          ..addAll(
            decoded.whereType<Map>().map(
              (e) => Map<String, dynamic>.from(e),
            ),
          );
      });
    }
  }

  @override
  void initState() {
    super.initState();
    loadRecords();
  }

  @override
  void dispose() {
    nameController.dispose();
    subjectController.dispose();
    markController.dispose();
    maximumController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Performance Tracker')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text(
                    'Learner Assessment Entry',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Learner name',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: subjectController,
                    decoration: const InputDecoration(
                      labelText: 'Subject',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: markController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Marks obtained',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: maximumController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Maximum marks',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: saveRecord,
                      icon: const Icon(Icons.save),
                      label: const Text('SAVE ASSESSMENT'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text('Class Performance Overview'),
                  Text(
                    '${average.toStringAsFixed(1)}%',
                    style: const TextStyle(
                      fontSize: 34,
                      color: brandBlue,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text('${records.length} assessment records'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          ...records.map((r) {
            final mark = r['mark'] as double;

            return Card(
              child: ListTile(
                title: Text(r['name'].toString()),
                subtitle: Text(r['subject'].toString()),
                trailing: Text(
                  '${mark.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: brandBlue,
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
