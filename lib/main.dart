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
const String appVersion = '17.0';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BrainSearch.load();
  runApp(const MTRDFApp());
}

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
  return value.replaceAll('&amp;', '&').replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&apos;', "'").replaceAll('&#39;', "'");
}

String extractDocxText(List<int> bytes) {
  try {
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final file in archive) {
      if (file.name == 'word/document.xml') {
        final xml = utf8.decode(file.content as List<int>, allowMalformed: true);
        final withBreaks = xml.replaceAll(RegExp(r'<w:tab[^>]*/>'), ' ').replaceAll(RegExp(r'</w:p>'), '\n').replaceAll(RegExp(r'<w:br[^>]*/>'), '\n');
        final plain = withBreaks.replaceAll(RegExp(r'<[^>]+>'), ' ');
        return _decodeXmlEntities(plain).replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n\s*\n+'), '\n\n').trim();
      }
    }
  } catch (_) {
    return '';
  }
  return '';
}

class BrainDocument {
  final String id; final String name; final String subject; final String classLevel; final String curriculum; final String text; final DateTime importedAt;
  const BrainDocument({required this.id, required this.name, required this.subject, required this.classLevel, required this.curriculum, required this.text, required this.importedAt});
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'subject': subject, 'classLevel': classLevel, 'curriculum': curriculum, 'text': text, 'importedAt': importedAt.toIso8601String()};
  factory BrainDocument.fromJson(Map<String, dynamic> json) {
    return BrainDocument(id: json['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(), name: json['name']?.toString() ?? 'Untitled document', subject: json['subject']?.toString() ?? 'General', classLevel: json['classLevel']?.toString() ?? 'Unspecified', curriculum: json['curriculum']?.toString() ?? 'General', text: json['text']?.toString() ?? '', importedAt: DateTime.tryParse(json['importedAt']?.toString() ?? '') ?? DateTime.now());
  }
}

class BrainChunk {
  final String docName; final String subject; final String classLevel; final String curriculum; final String text;
  const BrainChunk({required this.docName, required this.subject, required this.classLevel, required this.curriculum, required this.text});
  Map<String, dynamic> toJson() => {'docName': docName, 'subject': subject, 'classLevel': classLevel, 'curriculum': curriculum, 'text': text};
  factory BrainChunk.fromJson(Map<String, dynamic> json) => BrainChunk(docName: json['docName']?.toString() ?? '', subject: json['subject']?.toString() ?? 'General', classLevel: json['classLevel']?.toString() ?? 'Unspecified', curriculum: json['curriculum']?.toString() ?? 'General', text: json['text']?.toString() ?? '');
}

class SearchPassage {
  final String documentName; final String subject; final String text; final int score;
  const SearchPassage({required this.documentName, required this.subject, required this.text, required this.score});
}

class BrainSearch {
  static final List<BrainDocument> _documents = [];
  static final List<BrainChunk> _chunks = [];
  static bool isLoaded = false;
  static String lastPickedName = '';
  static int get documentCount => _documents.length;
  static int get chunkCount => _chunks.length;
  static int get totalCharacters => _documents.fold<int>(0, (sum, d) => sum + d.text.length);
  static List<BrainDocument> get documents => List.unmodifiable(_documents);
  static List<BrainChunk> get chunks => List.unmodifiable(_chunks);

  static Future<File> _databaseFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/mtrdf_library_v17.json');
  }
  static Future<File> _brainFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/brain.json');
  }

  static List<BrainChunk> _makeChunks(BrainDocument doc) {
    final List<BrainChunk> out = [];
    final text = doc.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return out;
    const int size = 900; const int overlap = 150; int start = 0;
    while (start < text.length) {
      int end = (start + size).clamp(0, text.length);
      if (end < text.length) {
        final dot = text.lastIndexOf('. ', end);
        if (dot > start + 200) end = dot + 1;
      }
      final chunkText = text.substring(start, end).trim();
      if (chunkText.length >= 35) out.add(BrainChunk(docName: doc.name, subject: doc.subject, classLevel: doc.classLevel, curriculum: doc.curriculum, text: chunkText));
      if (end >= text.length) break;
      start = end - overlap;
    }
    return out;
  }

  static Future<void> rebuildBrainAndSave() async {
    _chunks.clear();
    for (final doc in _documents) { _chunks.addAll(_makeChunks(doc)); }
    await saveBrain();
  }

  static Future<void> saveBrain() async {
    try {
      final file = await _brainFile();
      await file.writeAsString(jsonEncode(_chunks.map((c) => c.toJson()).toList()));
    } catch (_) {}
  }

  static Future<void> loadBrain() async {
    try {
      final file = await _brainFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          _chunks.clear();
          _chunks.addAll(decoded.whereType<Map>().map((e) => BrainChunk.fromJson(Map<String, dynamic>.from(e))));
        }
      }
    } catch (_) {}
  }

  static Future<void> load() async {
    if (isLoaded) return;
    try {
      final file = await _databaseFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          _documents.clear();
          _documents.addAll(decoded.whereType<Map>().map((e) => BrainDocument.fromJson(Map<String, dynamic>.from(e))));
        }
      }
    } catch (_) { _documents.clear(); }
    if (_documents.isEmpty) {
      try {
        final manifest = await rootBundle.loadString('AssetManifest.json');
        final assets = (jsonDecode(manifest) as Map<String, dynamic>).keys.where((path) => path.startsWith('assets/books/') && path.toLowerCase().endsWith('.txt'));
        for (final path in assets) {
          try {
            final content = await rootBundle.loadString(path);
            if (content.trim().length >= 30) _documents.add(BrainDocument(id: DateTime.now().microsecondsSinceEpoch.toString(), name: path.split('/').last, subject: 'General', classLevel: 'Unspecified', curriculum: 'General', text: content, importedAt: DateTime.now()));
          } catch (_) {}
        }
        if (_documents.isNotEmpty) await save();
      } catch (_) {}
    }
    await loadBrain();
    if (_chunks.isEmpty && _documents.isNotEmpty) await rebuildBrainAndSave();
    isLoaded = true;
  }

  static Future<void> save() async {
    try {
      final file = await _databaseFile();
      await file.writeAsString(jsonEncode(_documents.map((d) => d.toJson()).toList()));
    } catch (_) {}
    await saveBrain();
  }

  static Future<bool> importFile({required String subject, required String classLevel, required String curriculum}) async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'docx', 'txt'], withData: true);
      if (result == null || result.files.isEmpty) return false;
      final picked = result.files.first;
      lastPickedName = picked.name;
      final bytes = picked.bytes ?? (picked.path != null ? await File(picked.path!).readAsBytes() : null);
      if (bytes == null || bytes.isEmpty) return false;
      final lowerName = picked.name.toLowerCase();
      String extracted;
      if (lowerName.endsWith('.pdf')) { extracted = extractPdfText(bytes); }
      else if (lowerName.endsWith('.docx')) { extracted = extractDocxText(bytes); }
      else if (lowerName.endsWith('.txt')) { extracted = utf8.decode(bytes, allowMalformed: true); }
      else { return false; }
      if (extracted.trim().length < 30) return false;
      final existing = _documents.indexWhere((d) => d.name == picked.name && d.text == extracted);
      if (existing >= 0) return false;
      final doc = BrainDocument(id: DateTime.now().microsecondsSinceEpoch.toString(), name: picked.name, subject: subject, classLevel: classLevel, curriculum: curriculum, text: extracted, importedAt: DateTime.now());
      _documents.add(doc);
      // SAVE BOTH AT ONCE: Library + brain.json
      _chunks.addAll(_makeChunks(doc));
      await save();
      return true;
    } catch (_) { return false; }
  }

  // Import an external brain.json (old brain) - merges it
  static Future<bool> importBrainJson() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
      if (result == null || result.files.isEmpty) return false;
      final picked = result.files.first;
      final bytes = picked.bytes ?? (picked.path != null ? await File(picked.path!).readAsBytes() : null);
      if (bytes == null) return false;
      final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      if (decoded is! List) return false;
      int added = 0;
      for (final e in decoded.whereType<Map>()) {
        final c = BrainChunk.fromJson(Map<String, dynamic>.from(e));
        if (c.text.trim().length >= 35 && !_chunks.any((x) => x.text == c.text)) { _chunks.add(c); added++; }
      }
      if (added > 0) await saveBrain();
      return added > 0;
    } catch (_) { return false; }
  }

  static Future<void> deleteDocument(String id) async {
    final doc = _documents.where((d) => d.id == id).toList();
    _documents.removeWhere((d) => d.id == id);
    if (doc.isNotEmpty) _chunks.removeWhere((c) => c.docName == doc.first.name);
    await save();
  }

  static List<SearchPassage> search(String question, {String subject = 'All', int limit = 5}) {
    final normalized = question.toLowerCase();
    const stopWords = {'what', 'when', 'where', 'which', 'who', 'why', 'how', 'define', 'explain', 'describe', 'discuss', 'outline', 'state', 'give', 'the', 'and', 'for', 'with', 'from', 'that', 'this', 'are', 'was', 'were', 'is', 'of', 'in', 'to', 'a', 'an', 'on', 'by', 'it', 'its', 'between', 'importance', 'causes', 'effects', 'ways', 'measures', 'control', 'controlling'};
    final keywords = normalized.split(RegExp(r'[^a-z0-9]+')).where((word) => word.length >= 3 && !stopWords.contains(word)).toSet().toList();
    if (keywords.isEmpty) return [];
    final results = <SearchPassage>[];
    // Search BRAIN chunks first (brain.json)
    final source = _chunks.isNotEmpty ? _chunks : <BrainChunk>[];
    for (final chunk in source) {
      if (subject != 'All' && chunk.subject != subject) continue;
      final lower = chunk.text.toLowerCase();
      int score = 0;
      for (final kw in keywords) { if (lower.contains(kw)) score += 3; }
      if (lower.contains(normalized)) score += 5;
      if (score > 0) results.add(SearchPassage(documentName: chunk.docName, subject: chunk.subject, text: chunk.text, score: score));
    }
    // Fallback: if no chunks, search documents
    if (results.isEmpty) {
      for (final document in _documents) {
        if (subject != 'All' && document.subject != subject) continue;
        final paragraphs = document.text.split(RegExp(r'(?<=[.!?])\s+|\n+')).map((p) => p.trim()).where((p) => p.length >= 35).toList();
        for (final paragraph in paragraphs) {
          final lower = paragraph.toLowerCase(); int score = 0;
          for (final kw in keywords) { if (lower.contains(kw)) score += 3; }
          if (lower.contains(normalized)) score += 5;
          if (score > 0) results.add(SearchPassage(documentName: document.name, subject: document.subject, text: paragraph, score: score));
        }
      }
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(limit).toList();
  }

  // Build ONE direct answer from chunks - no raw dump
  static String buildDirectAnswer(String question, List<SearchPassage> results) {
    if (results.isEmpty) return 'Library: $documentCount documents • Brain: $chunkCount chunks\n\nNo relevant content found for "$question".\n\nPlease upload the book that contains this topic in Smart Upload Center.';
    final seen = <String>{};
    final sentences = <String>[];
    for (final r in results) {
      final parts = r.text.split(RegExp(r'(?<=[.!?])\s+'));
      for (var s in parts) {
        s = s.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (s.length < 25 || s.length > 320) continue;
        final key = s.toLowerCase().substring(0, s.length > 60 ? 60 : s.length);
        if (seen.contains(key)) continue;
        seen.add(key);
        sentences.add(s);
      }
      if (sentences.length >= 10) break;
    }
    if (sentences.isEmpty) {
      return 'Library: $documentCount documents • Brain: $chunkCount chunks\n\n${results.first.text}';
    }
    final buf = StringBuffer();
    buf.writeln('Library: $documentCount documents • Brain ready: $chunkCount chunks');
    buf.writeln('');
    buf.writeln('ANSWER: ${question.trim()}');
    buf.writeln('');
    buf.writeln(sentences.first);
    buf.writeln('');
    buf.writeln('Key points:');
    for (var i = 1; i < sentences.length && i < 8; i++) {
      buf.writeln('• ${sentences[i]}');
    }
    buf.writeln('');
    buf.writeln('Source: ${results.first.documentName} • ${results.first.subject}');
    return buf.toString();
  }
}

class MTRDFApp extends StatelessWidget {
  const MTRDFApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(debugShowCheckedModeBanner: false, title: 'MTRDF - 2026 AI', theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: brandBlue), scaffoldBackgroundColor: const Color(0xFFF4F7FB), appBarTheme: const AppBarTheme(backgroundColor: brandBlue, foregroundColor: Colors.white)), home: const LoginScreen());
  }
}

class LoginScreen extends StatefulWidget { const LoginScreen({super.key}); @override State<LoginScreen> createState() => _LoginScreenState(); }
class _LoginScreenState extends State<LoginScreen> {
  final emailController = TextEditingController(); final passwordController = TextEditingController(); String error = '';
  void login() {
    final email = emailController.text.trim(); final password = passwordController.text;
    if (email.isEmpty || password.isEmpty) { setState(() => error = 'Please enter your username/email and password.'); return; }
    if (!email.contains('@') || !email.contains('.')) { setState(() => error = 'Enter a valid email address.'); return; }
    if (password.length < 4) { setState(() => error = 'Password must contain at least 4 characters.'); return; }
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const TeacherHome()));
  }
  @override void dispose() { emailController.dispose(); passwordController.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    return Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(22), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Column(children: [
      const SizedBox(height: 18), const CircleAvatar(radius: 48, backgroundColor: brandBlue, child: Text('MTRDF', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20))), const SizedBox(height: 14), const Text('Research and Development Foundation', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)), const SizedBox(height: 5), const Text('MTRDF - 2026 AI', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold, color: brandBlue)), const Text('EDUCATIONAL RESEARCH ASSISTANT', style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, letterSpacing: 1.2)), const SizedBox(height: 8), const Text('Ugandan secondary school teachers - Geography - History - Other subjects', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)), const SizedBox(height: 24),
      TextField(controller: emailController, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email / Username', prefixIcon: Icon(Icons.person_outline), border: OutlineInputBorder())), const SizedBox(height: 12),
      TextField(controller: passwordController, obscureText: true, onSubmitted: (_) => login(), decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline), border: OutlineInputBorder())),
      if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600))),
      const SizedBox(height: 16), SizedBox(width: double.infinity, height: 50, child: FilledButton(onPressed: login, child: const Text('CONTINUE'))), const SizedBox(height: 12), const Text('Demo access: any valid email and password of 4+ characters.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)), const SizedBox(height: 6), const Text('Demo login only - connect secure authentication before public release.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.deepOrange)),
    ]))))));
  }
}

class TeacherHome extends StatelessWidget {
  const TeacherHome({super.key});
  Widget homeCard(BuildContext context, IconData icon, Color color, String title, String subtitle, Widget page) {
    return Card(clipBehavior: Clip.antiAlias, child: InkWell(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)), const Spacer(), Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 4), Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.black54))]))));
  }
  @override Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: const Text('Jambo, Teacher'), actions: [IconButton(tooltip: 'About MTRDF AI', onPressed: () => showAboutDialog(context: context, applicationName: 'MTRDF AI', applicationVersion: appVersion, children: const [Text('Offline document retrieval and academic teaching tools.')]), icon: const Icon(Icons.info_outline))]), body: Padding(padding: const EdgeInsets.all(12), child: GridView.count(crossAxisCount: 2, childAspectRatio: 1.05, crossAxisSpacing: 12, mainAxisSpacing: 12, children: [
      homeCard(context, Icons.upload_file, Colors.blue, 'Smart Upload', 'Import PDF, DOCX and TXT', const UploadScreen()),
      homeCard(context, Icons.folder_open, Colors.green, 'My Organized Library', '${BrainSearch.documentCount} saved documents', const LibraryScreen()),
      homeCard(context, Icons.bookmark, Colors.orange, 'Saved Resources', 'Browse your study library', const LibraryScreen()),
      homeCard(context, Icons.auto_awesome, Colors.purple, 'AI Studio', 'Summaries and study questions', const AIResearchScreen(title: 'AI Studio')),
      homeCard(context, Icons.search, Colors.red, 'AI Research', 'Search your own books offline', const AIResearchScreen(title: 'AI Research Studio')),
      homeCard(context, Icons.school, Colors.teal, 'Mwalimu Guide', 'Teaching support and guidance', const GuideScreen()),
      homeCard(context, Icons.assessment, Colors.indigo, 'Performance Tracker', 'Assessment planning', const PerformanceScreen()),
    ])));
  }
}

class UploadScreen extends StatefulWidget { const UploadScreen({super.key}); @override State<UploadScreen> createState() => _UploadScreenState(); }
class _UploadScreenState extends State<UploadScreen> {
  String classLevel = 'S3'; String subject = 'Geography'; String curriculum = 'UNEB'; String status = 'Select a document to add it to your offline library + brain.json.'; bool importing = false;
  Future<void> importDocument() async {
    setState(() { importing = true; status = 'Selecting and extracting document...'; });
    final success = await BrainSearch.importFile(subject: subject, classLevel: classLevel, curriculum: curriculum);
    if (!mounted) return;
    setState(() { importing = false; status = success ? 'Successfully imported: ${BrainSearch.lastPickedName}\nSaved to Library + brain.json\nLibrary: ${BrainSearch.documentCount} docs • Brain ready: ${BrainSearch.chunkCount} chunks' : 'No document was imported. Check that it is a readable PDF, DOCX or TXT file containing selectable text.'; });
  }
  Future<void> importBrain() async {
    setState(() { importing = true; status = 'Importing brain.json...'; });
    final ok = await BrainSearch.importBrainJson();
    if (!mounted) return;
    setState(() { importing = false; status = ok ? 'Brain.json imported!\nBrain ready: ${BrainSearch.chunkCount} chunks' : 'No new chunks added from brain.json.'; });
  }
  @override Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: const Text('Smart Upload Center')), body: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Organize this document', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), const SizedBox(height: 12),
        DropdownButtonFormField<String>(value: classLevel, decoration: const InputDecoration(labelText: 'Class level', border: OutlineInputBorder()), items: ['S1','S2','S3','S4','S5','S6','General'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => setState(() => classLevel = v ?? classLevel)), const SizedBox(height: 12),
        DropdownButtonFormField<String>(value: subject, decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder()), items: ['Geography','History','CRE','IRE','Biology','Chemistry','Physics','English','Mathematics','General'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => setState(() => subject = v ?? subject)), const SizedBox(height: 12),
        DropdownButtonFormField<String>(value: curriculum, decoration: const InputDecoration(labelText: 'Curriculum / examination', border: OutlineInputBorder()), items: ['CBC','UNEB','UACE','General'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => setState(() => curriculum = v ?? curriculum)),
      ]))), const SizedBox(height: 12),
      FilledButton.icon(onPressed: importing ? null : importDocument, icon: const Icon(Icons.file_open), label: Text(importing ? 'IMPORTING...' : 'SELECT PDF / DOCX / TXT')),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: importing ? null : importBrain, icon: const Icon(Icons.psychology), label: const Text('IMPORT OLD brain.json (OPTIONAL)')),
      const SizedBox(height: 12),
      Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(12)), child: Text(status)), const SizedBox(height: 12),
      Card(child: ListTile(leading: const Icon(Icons.folder_open, color: brandBlue), title: const Text('My Organized Library'), subtitle: Text('${BrainSearch.documentCount} documents • ${BrainSearch.totalCharacters} characters • Brain: ${BrainSearch.chunkCount} chunks'), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LibraryScreen())))),
    ]));
  }
}

class AIResearchScreen extends StatelessWidget {
  final String title; const AIResearchScreen({super.key, required this.title});
  Widget task(BuildContext context, IconData icon, Color color, String label, String prompt) {
    return Card(child: ListTile(leading: CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)), title: Text(label), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AskScreen(title: label, hint: prompt)))));
  }
  @override Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text(title)), body: ListView(padding: const EdgeInsets.all(14), children: [
      TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Start New AI Task...', border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)))), const SizedBox(height: 14),
      Text('Library: ${BrainSearch.documentCount} documents • Brain: ${BrainSearch.chunkCount} chunks', style: const TextStyle(color: Colors.black54)), const SizedBox(height: 8),
      task(context, Icons.description, Colors.blue, 'Summarize to Notes', 'Summarize faulting'),
      task(context, Icons.book, Colors.green, 'PDF to CBC Lesson Plan', 'Create CBC lesson plan on faulting'),
      task(context, Icons.video_collection, Colors.orange, 'PDF to Video', 'Make video script on faulting'),
      task(context, Icons.quiz, Colors.red, 'Solve UNEB Questions', 'define faulting'),
      task(context, Icons.edit_note, Colors.purple, 'Create Tests', 'Create test on faulting'),
    ]));
  }
}

class AskScreen extends StatefulWidget { final String title; final String hint; const AskScreen({super.key, required this.title, required this.hint}); @override State<AskScreen> createState() => _AskScreenState(); }
class _AskScreenState extends State<AskScreen> {
  final ctrl = TextEditingController(); String answer = 'Type your question and tap Ask AI'; bool loading = false;
  Future<void> ask() async {
    if (ctrl.text.trim().isEmpty) return;
    setState(() => loading = true);
    final results = BrainSearch.search(ctrl.text.trim());
    final out = BrainSearch.buildDirectAnswer(ctrl.text.trim(), results);
    setState(() { answer = out; loading = false; });
  }
  @override Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text(widget.title)), body: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
      TextField(controller: ctrl, decoration: InputDecoration(hintText: widget.hint, border: const OutlineInputBorder())), const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: ask, child: const Text('Ask AI'))), const SizedBox(height: 8),
      Row(children: [TextButton.icon(onPressed: () { Clipboard.setData(ClipboardData(text: answer)); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied'))); }, icon: const Icon(Icons.copy), label: const Text('Copy')), TextButton.icon(onPressed: () => setState(() => answer = 'Type your question and tap Ask AI'), icon: const Icon(Icons.delete), label: const Text('Clear'))]), const SizedBox(height: 8),
      Expanded(child: SingleChildScrollView(child: SelectableText(loading ? 'Searching brain.json...' : answer))),
    ])));
  }
}

class LibraryScreen extends StatefulWidget { const LibraryScreen({super.key}); @override State<LibraryScreen> createState() => _LibraryScreenState(); }
class _LibraryScreenState extends State<LibraryScreen> {
  @override Widget build(BuildContext context) {
    final docs = BrainSearch.documents;
    return Scaffold(appBar: AppBar(title: const Text('My Organized Library')), body: docs.isEmpty ? const Center(child: Text('No documents yet.\nGo to Smart Upload to add PDF / DOCX / TXT.', textAlign: TextAlign.center)) : ListView.builder(itemCount: docs.length, itemBuilder: (context, i) { final d = docs[i]; return Card(child: ListTile(title: Text(d.name), subtitle: Text('${d.subject} • ${d.classLevel} • ${d.curriculum}\n${d.text.length} characters'), isThreeLine: true, trailing: IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () async { await BrainSearch.deleteDocument(d.id); setState(() {}); }))); }));
  }
}

class GuideScreen extends StatelessWidget { const GuideScreen({super.key}); @override Widget build(BuildContext context) { return Scaffold(appBar: AppBar(title: const Text('Mwalimu Guide')), body: const Center(child: Text('Mwalimu Guide\nTeaching support, CBC lesson planning and UNEB guidance.'))); } }
class PerformanceScreen extends StatelessWidget { const PerformanceScreen({super.key}); @override Widget build(BuildContext context) { return Scaffold(appBar: AppBar(title: const Text('Performance Tracker')), body: const Center(child: Text('Performance Tracker\nAssessment planning and learner progress.'))); } }
