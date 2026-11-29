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
const String appVersion = '16.0';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BrainSearch.load();
  runApp(const MTRDFApp());
}

// -----------------------------------------------------------------------------
// Document extraction helpers
// -----------------------------------------------------------------------------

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

String _decodeXmlEntities(String value) {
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
        final xml = utf8.decode(file.content as List<int>, allowMalformed: true);
        final withBreaks = xml
            .replaceAll(RegExp(r'<w:tab[^>]*/>'), ' ')
            .replaceAll(RegExp(r'</w:p>'), '\n')
            .replaceAll(RegExp(r'<w:br[^>]*/>'), '\n');
        final plain = withBreaks.replaceAll(RegExp(r'<[^>]+>'), ' ');
        return _decodeXmlEntities(plain)
            .replaceAll(RegExp(r'[ \t]+'), ' ')
            .replaceAll(RegExp(r'\n\s*\n+'), '\n\n')
            .trim();
      }
    }
  } catch (_) {
    return '';
  }
  return '';
}

// -----------------------------------------------------------------------------
// Offline document library and retrieval engine
// This is local document search (RAG preparation), not a generative AI model.
// -----------------------------------------------------------------------------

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
      id: json['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? 'Untitled document',
      subject: json['subject']?.toString() ?? 'General',
      classLevel: json['classLevel']?.toString() ?? 'Unspecified',
      curriculum: json['curriculum']?.toString() ?? 'General',
      text: json['text']?.toString() ?? '',
      importedAt: DateTime.tryParse(json['importedAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class SearchPassage {
  final String documentName;
  final String subject;
  final String text;
  final int score;

  const SearchPassage({
    required this.documentName,
    required this.subject,
    required this.text,
    required this.score,
  });
}

class BrainSearch {
  static final List<BrainDocument> _documents = [];
  static bool isLoaded = false;
  static String lastPickedName = '';
  static int get documentCount => _documents.length;
  static int get totalCharacters => _documents.fold<int>(0, (sum, d) => sum + d.text.length);
  static List<BrainDocument> get documents => List.unmodifiable(_documents);

  static Future<File> _databaseFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/mtrdf_library_v16.json');
  }

  static Future<void> load() async {
    if (isLoaded) return;
    try {
      final file = await _databaseFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          _documents
            ..clear()
            ..addAll(decoded.whereType<Map>().map((e) => BrainDocument.fromJson(Map<String, dynamic>.from(e))));
        }
      }
    } catch (_) {
      _documents.clear();
    }

    // Import bundled plain-text study resources once, if available.
    if (_documents.isEmpty) {
      try {
        final manifest = await rootBundle.loadString('AssetManifest.json');
        final assets = (jsonDecode(manifest) as Map<String, dynamic>).keys
            .where((path) => path.startsWith('assets/books/') && path.toLowerCase().endsWith('.txt'));
        for (final path in assets) {
          try {
            final content = await rootBundle.loadString(path);
            if (content.trim().length >= 30) {
              _documents.add(BrainDocument(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                name: path.split('/').last,
                subject: 'General',
                classLevel: 'Unspecified',
                curriculum: 'General',
                text: content,
                importedAt: DateTime.now(),
              ));
            }
          } catch (_) {}
        }
        if (_documents.isNotEmpty) await save();
      } catch (_) {}
    }
    isLoaded = true;
  }

  static Future<void> save() async {
    try {
      final file = await _databaseFile();
      await file.writeAsString(jsonEncode(_documents.map((d) => d.toJson()).toList()));
    } catch (_) {}
  }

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
      final bytes = picked.bytes ?? (picked.path != null ? await File(picked.path!).readAsBytes() : null);
      if (bytes == null || bytes.isEmpty) return false;

      final lowerName = picked.name.toLowerCase();
      String extracted;
      if (lowerName.endsWith('.pdf')) {
        extracted = extractPdfText(bytes);
      } else if (lowerName.endsWith('.docx')) {
        extracted = extractDocxText(bytes);
      } else if (lowerName.endsWith('.txt')) {
        extracted = utf8.decode(bytes, allowMalformed: true);
      } else {
        return false;
      }

      if (extracted.trim().length < 30) return false;
      final existing = _documents.indexWhere((d) => d.name == picked.name && d.text == extracted);
      if (existing >= 0) return false;

      _documents.add(BrainDocument(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: picked.name,
        subject: subject,
        classLevel: classLevel,
        curriculum: curriculum,
        text: extracted,
        importedAt: DateTime.now(),
      ));
      await save();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> deleteDocument(String id) async {
    _documents.removeWhere((d) => d.id == id);
    await save();
  }

  static List<SearchPassage> search(String question, {String subject = 'All', int limit = 5}) {
    final normalized = question.toLowerCase();
    const stopWords = {
      'what', 'when', 'where', 'which', 'who', 'why', 'how', 'define', 'explain',
      'describe', 'discuss', 'outline', 'state', 'give', 'the', 'and', 'for',
      'with', 'from', 'that', 'this', 'are', 'was', 'were', 'is', 'of', 'in',
      'to', 'a', 'an', 'on', 'by', 'it', 'its', 'between', 'importance', 'causes',
      'effects', 'ways', 'measures', 'control', 'controlling'
    };
    final keywords = normalized
        .split(RegExp(r'[^a-z0-9]+'))
        .where((word) => word.length >= 3 && !stopWords.contains(word))
        .toSet()
        .toList();
    if (keywords.isEmpty) return [];

    final results = <SearchPassage>[];
    for (final document in _documents) {
      if (subject != 'All' && document.subject != subject) continue;
      final text = document.text;
      final paragraphs = text
          .split(RegExp(r'(?<=[.!?])\s+|\n+'))
          .map((p) => p.trim())
          .where((p) => p.length >= 35)
          .toList();
      final candidates = paragraphs.isEmpty ? [text] : paragraphs;
      for (final paragraph in candidates) {
        final lower = paragraph.toLowerCase();
        int score = 0;
        for (final keyword in keywords) {
          if (lower.contains(keyword)) score += 3;
        }
        if (lower.contains(normalized)) score += 5;
        if (score > 0) {
          results.add(SearchPassage(
            documentName: document.name,
            subject: document.subject,
            text: paragraph.length > 1000 ? '${paragraph.substring(0, 1000)}鈥�' : paragraph,
            score: score,
          ));
        }
      }
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(limit).toList();
  }
}

// -----------------------------------------------------------------------------
// Application shell and navigation
// -----------------------------------------------------------------------------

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
        scaffoldBackgroundColor: const Color(0xFFF4F7FB),
        appBarTheme: const AppBarTheme(backgroundColor: brandBlue, foregroundColor: Colors.white),
      ),
      home: const LoginScreen(),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  String error = '';

  void login() {
    final email = emailController.text.trim();
    final password = passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => error = 'Please enter your username/email and password.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => error = 'Enter a valid email address.');
      return;
    }
    if (password.length < 4) {
      setState(() => error = 'Password must contain at least 4 characters.');
      return;
    }
    // This is a demonstration gate, not secure account authentication.
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const TeacherHome()));
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  const SizedBox(height: 18),
                  const CircleAvatar(radius: 48, backgroundColor: brandBlue, child: Text('MTRDF', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20))),
                  const SizedBox(height: 14),
                  const Text('Research and Development Foundation', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                  const SizedBox(height: 5),
                  const Text('MTRDF - 2026 AI', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold, color: brandBlue)),
                  const Text('EDUCATIONAL RESEARCH ASSISTANT', style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
                  const SizedBox(height: 8),
                  const Text('Ugandan secondary school teachers 鈥� Geography 鈥� History 鈥� Other subjects', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                  const SizedBox(height: 24),
                  TextField(controller: emailController, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email / Username', prefixIcon: Icon(Icons.person_outline), border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: passwordController, obscureText: true, onSubmitted: (_) => login(), decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline), border: OutlineInputBorder())),
                  if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600))),
                  const SizedBox(height: 16),
                  SizedBox(width: double.infinity, height: 50, child: FilledButton(onPressed: login, child: const Text('CONTINUE'))),
                  const SizedBox(height: 12),
                  const Text('Demo access: any valid email and password of 4+ characters.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 6),
                  const Text('Demo login only 鈥� connect secure authentication before public release.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.deepOrange)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TeacherHome extends StatelessWidget {
  const TeacherHome({super.key});

  Widget homeCard(BuildContext context, IconData icon, Color color, String title, String subtitle, Widget page) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
            const Spacer(),
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Jambo, Teacher 馃憢'), actions: [IconButton(tooltip: 'About MTRDF AI', onPressed: () => showAboutDialog(context: context, applicationName: 'MTRDF AI', applicationVersion: appVersion, children: const [Text('Offline document retrieval and academic teaching tools.')]), icon: const Icon(Icons.info_outline))]),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: GridView.count(
          crossAxisCount: 2,
          childAspectRatio: 1.05,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
            homeCard(context, Icons.upload_file, Colors.blue, 'Smart Upload', 'Import PDF, DOCX and TXT', const UploadScreen()),
            homeCard(context, Icons.folder_open, Colors.green, 'My Organized Library', '${BrainSearch.documentCount} saved documents', const LibraryScreen()),
            homeCard(context, Icons.bookmark, Colors.orange, 'Saved Resources', 'Browse your study library', const LibraryScreen()),
            homeCard(context, Icons.auto_awesome, Colors.purple, 'AI Studio', 'Summaries and study questions', const AIResearchScreen(title: 'AI Studio')),
            homeCard(context, Icons.search, Colors.red, 'AI Research', 'Search your own books offline', const AIResearchScreen(title: 'AI Research Studio')),
            homeCard(context, Icons.school, Colors.teal, 'Mwalimu Guide', 'Teaching support and guidance', const GuideScreen()),
            homeCard(context, Icons.assessment, Colors.indigo, 'Performance Tracker', 'Assessment planning', const PerformanceScreen()),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Upload centre
// -----------------------------------------------------------------------------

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
  bool importing = false;

  Future<void> importDocument() async {
    setState(() { importing = true; status = 'Selecting and extracting document鈥�'; });
    final success = await BrainSearch.importFile(subject: subject, classLevel: classLevel, curriculum: curriculum);
    if (!mounted) return;
    setState(() {
      importing = false;
      status = success
          ? 'Successfully imported: ${BrainSearch.lastPickedName}\nSaved locally on this device.\nLibrary documents: ${BrainSearch.documentCount}'
          : 'No document was imported. Check that it is a readable PDF, DOCX or TXT file containing selectable text.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smart Upload Center')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Organize this document', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: classLevel, decoration: const InputDecoration(labelText: 'Class level', border: OutlineInputBorder()), items: ['S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'General'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => setState(() => classLevel = v ?? classLevel)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: subject, decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder()), items: ['Geography', 'History', 'CRE', 'IRE', 'Biology', 'Chemistry', 'Physics', 'English', 'Mathematics', 'General'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => setState(() => subject = v ?? subject)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: curriculum, decoration: const InputDecoration(labelText: 'Curriculum / examination', border: OutlineInputBorder()), items: ['CBC', 'UNEB', 'UACE', 'General'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => setState(() => curriculum = v ?? curriculum)),
        ]))),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: importing ? null : importDocument, icon: const Icon(Icons.file_open), label: Text(importing ? 'IMPORTING鈥�' : 'SELECT PDF / DOCX / TXT')),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(status, style: const TextStyle(height: 1.5)))),
        const SizedBox(height: 8),
        const Text('Supported in this version: text-based PDF, DOCX and TXT. Scanned-image OCR, direct camera scanning and password-protected PDFs are not yet implemented.', style: TextStyle(fontSize: 12, color: Colors.black54)),
      ]),
    );
  }
}

// -----------------------------------------------------------------------------
// Library management
// -----------------------------------------------------------------------------

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String filter = 'All';

  @override
  Widget build(BuildContext context) {
    final subjects = ['All', ...{for (final d in BrainSearch.documents) d.subject}];
    final docs = BrainSearch.documents.where((d) => filter == 'All' || d.subject == filter).toList();
    return Scaffold(
      appBar: AppBar(title: Text('My Library (${BrainSearch.documentCount})')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: DropdownButtonFormField<String>(value: filter, decoration: const InputDecoration(labelText: 'Filter by subject', border: OutlineInputBorder()), items: subjects.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (v) => setState(() => filter = v ?? 'All'))),
        Expanded(child: docs.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No documents found. Use Smart Upload to add your books and notes.', textAlign: TextAlign.center)))
            : ListView.builder(itemCount: docs.length, itemBuilder: (context, index) {
                final doc = docs[index];
                return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.description)),
                  title: Text(doc.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${doc.subject} 鈥� ${doc.classLevel} 鈥� ${doc.curriculum}\n${doc.text.length} characters', style: const TextStyle(fontSize: 11)),
                  isThreeLine: true,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DocumentPreviewScreen(document: doc))),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () async {
                    final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Delete document?'), content: Text('Remove ${doc.name} from this device?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete'))]));
                    if (confirm == true) { await BrainSearch.deleteDocument(doc.id); if (mounted) setState(() {}); }
                  }),
                ));
              })),
      ]),
    );
  }
}

class DocumentPreviewScreen extends StatelessWidget {
  final BrainDocument document;
  const DocumentPreviewScreen({super.key, required this.document});

  @override
  Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text(document.name, maxLines: 1, overflow: TextOverflow.ellipsis)), body: SelectionArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${document.subject} 鈥� ${document.classLevel} 鈥� ${document.curriculum}', style: const TextStyle(color: Colors.black54)),
      const Divider(height: 24),
      Text(document.text, style: const TextStyle(height: 1.5)),
    ])));
  }
}

// -----------------------------------------------------------------------------
// Research and AI Studio screens: grounded local retrieval, not generated prose
// -----------------------------------------------------------------------------

class AIResearchScreen extends StatelessWidget {
  final String title;
  const AIResearchScreen({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final tasks = <(IconData, Color, String, String)>[
      (Icons.search, Colors.blue, 'Search my books', 'Search uploaded books for an academic topic.'),
      (Icons.summarize, Colors.green, 'Find supporting passages', 'Find passages in my library that support a topic.'),
      (Icons.quiz, Colors.deepOrange, 'Prepare revision points', 'Find revision material from my uploaded books.'),
      (Icons.edit_note, Colors.purple, 'Research question', 'Search my documents for information relevant to a research question.'),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(color: Colors.blue.shade50, child: const Padding(padding: EdgeInsets.all(14), child: Text('Offline research searches the documents you have imported and shows matching passages with their source names. It does not yet generate new AI-written answers.', style: TextStyle(height: 1.4)))),
        const SizedBox(height: 8),
        ...tasks.map((task) => Card(child: ListTile(
          leading: CircleAvatar(backgroundColor: task.$2, child: Icon(task.$1, color: Colors.white)),
          title: Text(task.$3), subtitle: Text(task.$4), trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AskScreen(title: task.$3, hint: task.$4))),
        ))),
      ]),
    );
  }
}

class AskScreen extends StatefulWidget {
  final String title;
  final String hint;
  const AskScreen({super.key, required this.title, required this.hint});
  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final controller = TextEditingController();
  List<SearchPassage> passages = [];
  bool searched = false;
  String selectedSubject = 'All';

  void ask() {
    final question = controller.text.trim();
    if (question.isEmpty) return;
    setState(() {
      passages = BrainSearch.search(question, subject: selectedSubject, limit: 8);
      searched = true;
    });
  }

  @override
  void dispose() { controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: TextField(controller: controller, minLines: 1, maxLines: 3, textInputAction: TextInputAction.search, onSubmitted: (_) => ask(), decoration: InputDecoration(hintText: widget.hint, border: const OutlineInputBorder(), suffixIcon: IconButton(onPressed: ask, icon: const Icon(Icons.search))))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Row(children: [const Text('Subject: '), const SizedBox(width: 8), Expanded(child: DropdownButton<String>(isExpanded: true, value: selectedSubject, items: ['All', 'Geography', 'History', 'CRE', 'IRE', 'Biology', 'Chemistry', 'Physics', 'English', 'Mathematics', 'General'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (v) => setState(() => selectedSubject = v ?? 'All')))])),
        SizedBox(width: double.infinity, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: FilledButton.icon(onPressed: ask, icon: const Icon(Icons.auto_awesome), label: const Text('SEARCH MY OFFLINE LIBRARY')))),
        Expanded(child: !searched
            ? const Center(child: Text('Enter a question or topic to search your books.'))
            : passages.isEmpty
                ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No matching passages were found. Upload relevant books or try different keywords.', textAlign: TextAlign.center)))
                : ListView.builder(padding: const EdgeInsets.all(12), itemCount: passages.length, itemBuilder: (context, index) {
                    final p = passages[index];
                    return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [Expanded(child: Text(p.documentName, style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(p.subject, style: const TextStyle(fontSize: 10)))]),
                      const SizedBox(height: 6),
                      SelectableText(p.text, style: const TextStyle(height: 1.45)),
                      const SizedBox(height: 8),
                      Align(alignment: Alignment.centerRight, child: Text('Match score: ${p.score}', style: const TextStyle(fontSize: 10, color: Colors.black54))),
                      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: '${p.documentName}\n${p.text}')).then((_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Passage copied'))); }), icon: const Icon(Icons.copy, size: 16), label: const Text('Copy passage'))),
                    ])));
                  })),
      ]),
    );
  }
}

// -----------------------------------------------------------------------------
// Teacher support pages
// -----------------------------------------------------------------------------

class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final guides = [
      ('Lesson preparation', 'Use the relevant syllabus, identify learning outcomes, prepare teaching activities and plan assessment.'),
      ('Learner-centred teaching', 'Use discussions, demonstrations, fieldwork, maps, experiments and locally available materials.'),
      ('Assessment', 'Align assessment tasks with the intended learning outcomes and provide clear marking guidance.'),
      ('Academic integrity', 'Check source documents, distinguish evidence from opinion and acknowledge sources when preparing reports.'),
    ];
    return Scaffold(appBar: AppBar(title: const Text('Mwalimu Guide')), body: ListView(padding: const EdgeInsets.all(12), children: guides.map((g) => Card(child: ExpansionTile(title: Text(g.$1, style: const TextStyle(fontWeight: FontWeight.bold)), children: [Padding(padding: const EdgeInsets.all(16), child: Text(g.$2, style: const TextStyle(height: 1.5)))]))).toList()));
  }
}

class PerformanceScreen extends StatefulWidget {
  const PerformanceScreen({super.key});
  @override
  State<PerformanceScreen> createState() => _PerformanceScreenState();
}

class _PerformanceScreenState extends State<PerformanceScreen> {
  final learnerController = TextEditingController();
  final markController = TextEditingController();
  final List<(String, double)> records = [];

  void addRecord() {
    final name = learnerController.text.trim();
    final mark = double.tryParse(markController.text.trim());
    if (name.isEmpty || mark == null || mark < 0 || mark > 100) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a learner name and a mark from 0 to 100.')));
      return;
    }
    setState(() { records.add((name, mark)); learnerController.clear(); markController.clear(); });
  }

  @override
  void dispose() { learnerController.dispose(); markController.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final average = records.isEmpty ? 0.0 : records.fold<double>(0, (sum, r) => sum + r.$2) / records.length;
    return Scaffold(appBar: AppBar(title: const Text('Performance Tracker')), body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Simple session tracker', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('This first version keeps records only while this screen remains open. Persistent class registers and export will be added in a later release.', style: TextStyle(color: Colors.black54)),
      const SizedBox(height: 14),
      TextField(controller: learnerController, decoration: const InputDecoration(labelText: 'Learner name', border: OutlineInputBorder())),
      const SizedBox(height: 10),
      TextField(controller: markController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Mark (0鈥�100)', border: OutlineInputBorder())),
      const SizedBox(height: 10),
      FilledButton.icon(onPressed: addRecord, icon: const Icon(Icons.add), label: const Text('Add result')),
      const SizedBox(height: 16),
      Card(child: ListTile(title: const Text('Class average'), trailing: Text('${average.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), subtitle: Text('${records.length} learner record(s)'))),
      ...records.map((r) => Card(child: ListTile(title: Text(r.$1), trailing: Text('${r.$2.toStringAsFixed(1)}%')))),
    ]));
  }
}
