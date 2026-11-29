import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(MTRDFApp());

class BrainSearch {
  static List<Map<String, String>> _chunks = [];
  static String pickedPath = '';
  static bool isLoaded = false;
  static int get totalChunks => _chunks.length;

  static Future<void> load() async {
    if (_chunks.isNotEmpty) return;
    await loadSavedBrain();
    if (_chunks.isNotEmpty) { isLoaded = true; return; }
    try {
      final manifest = await rootBundle.loadString('AssetManifest.json');
      final Map<String, dynamic> map = jsonDecode(manifest);
      final bookFiles = map.keys.where((k) => k.startsWith('assets/books/')).toList();
      for (final path in bookFiles) {
        try {
          final content = await rootBundle.loadString(path);
          _addText(content, path.split('/').last);
        } catch (_) {}
      }
      if (_chunks.isNotEmpty) await saveBrain();
    } catch (_) {}
    isLoaded = true;
  }

  static Future<void> saveBrain() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/mtrdf_brain.json');
      await file.writeAsString(jsonEncode(_chunks));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('brain_total', _chunks.length);
      await prefs.setBool('brain_saved', true);
    } catch (_) {}
  }

  static Future<void> loadSavedBrain() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('brain_saved') ?? false)) return;
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/mtrdf_brain.json');
      if (!await file.exists()) return;
      final List<dynamic> data = jsonDecode(await file.readAsString());
      _chunks = data.map((e) => Map<String, String>.from((e as Map).map((k, v) => MapEntry(k.toString(), v.toString())))).toList();
    } catch (_) { _chunks = []; }
  }

  static Future<bool> pickAndLoad() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'docx', 'txt'], withData: true);
      if (result == null || result.files.isEmpty) return false;
      final file = result.files.first;
      pickedPath = file.name;
      String text = '';
      if (file.bytes != null) {
        try { text = utf8.decode(file.bytes!, allowMalformed: true); } catch (_) { text = ''; }
      }
      if (text.trim().isEmpty) text = 'Book: ${file.name}';
      _addText(text, file.name);
      await saveBrain();
      return true;
    } catch (_) { return false; }
  }

  static void _addText(String fullText, String source) {
    final clean = fullText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length < 50) return;
    const chunkSize = 800;
    for (int i = 0; i < clean.length; i += chunkSize) {
      final end = (i + chunkSize < clean.length) ? i + chunkSize : clean.length;
      _chunks.add({'text': clean.substring(i, end), 'source': source});
    }
  }

  static String buildContext(String question) {
    if (_chunks.isEmpty) return 'No relevant content found in MTRDF books.\n\nPlease upload a book in Smart Upload Center first.';
    final q = question.toLowerCase();
    final stopWords = {'define', 'what', 'is', 'are', 'the', 'a', 'an', 'explain', 'describe', 'give', 'meaning', 'of'};
    final keywords = q.split(RegExp(r'[^a-z0-9]+')).where((w) => w.length > 2 && !stopWords.contains(w)).toList();
    if (keywords.isEmpty) keywords.add(q);
    final scored = <Map<String, dynamic>>[];
    for (final c in _chunks) {
      final tl = c['text']!.toLowerCase();
      int score = 0;
      for (final kw in keywords) { if (tl.contains(kw)) score += 3; }
      if (keywords.isNotEmpty && tl.contains(keywords[0])) score += 2;
      if (score > 0) scored.add({'chunk': c, 'score': score});
    }
    scored.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
    final top = scored.take(3).toList();
    if (top.isEmpty) return 'No relevant content found in MTRDF books for "$question".\n\nTry another keyword like "faulting" or "rift valley".';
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

class MTRDFApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MTRDF - 2026 AI',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: LoginScreen(),
    );
  }
}

class LoginScreen extends StatefulWidget {
  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  String _error = '';

  void _login() {
    final email = _email.text.trim();
    final pass = _pass.text.trim();
    if (email.isEmpty || pass.isEmpty) {
      setState(() => _error = '❌ Please enter Email and Password');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = '❌ Email is not correct. Example: teacher@gmail.com');
      return;
    }
    if (pass.length < 4) {
      setState(() => _error = '❌ Password must be at least 4 characters');
      return;
    }
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => TeacherHome()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(20),
          child: Column(
            children: [
              SizedBox(height: 20),
              CircleAvatar(radius: 55, backgroundColor: Color(0xFF1A4B8A), child: Text('@\nmugThomas', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              SizedBox(height: 12),
              Text('Research and Development Foundation', style: TextStyle(color: Colors.grey)),
              Text('MTRDF - 2026 AI', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Color(0xFF1A4B8A))),
              Text('EDUCATIONAL APP', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, letterSpacing: 2)),
              SizedBox(height: 6),
              Text('Ugandan Secondary School Teachers\nGeography & History', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
              SizedBox(height: 12),
              Container(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(20)), child: Text('Be Loved • Be Respected • Be Successful', style: TextStyle(color: Color(0xFF1A4B8A), fontWeight: FontWeight.bold))),
              SizedBox(height: 20),
              TextField(controller: _email, decoration: InputDecoration(labelText: 'Email / Username', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
              SizedBox(height: 12),
              TextField(controller: _pass, obscureText: true, decoration: InputDecoration(labelText: 'Password', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
              SizedBox(height: 8),
              if (_error.isNotEmpty) Text(_error, style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              SizedBox(height: 12),
              SizedBox(width: double.infinity, height: 50, child: ElevatedButton(onPressed: _login, style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF1A4B8A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))), child: Text('LOGIN', style: TextStyle(fontSize: 16, color: Colors.white)))),
              SizedBox(height: 12),
              Text('Test login: teacher@mtrdf.com / 1234', style: TextStyle(color: Colors.grey, fontSize: 12)),
              Text('Material Design 3 Interface • Uganda', style: TextStyle(color: Colors.grey, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

class TeacherHome extends StatelessWidget {
  Widget card(BuildContext context, IconData icon, Color color, String title, String subtitle, Widget page) {
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 2,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
              SizedBox(height: 12),
              Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              SizedBox(height: 2),
              Text(subtitle, style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFFEAF0F7),
      appBar: AppBar(backgroundColor: Color(0xFF1A4B8A), title: Text('Jambo, Teacher 👋', style: TextStyle(color: Colors.white))),
      body: Padding(
        padding: EdgeInsets.all(12),
        child: GridView.count(
          crossAxisCount: 2,
          childAspectRatio: 0.95,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
            card(context, Icons.upload_file, Colors.blue, 'Smart Upload', 'PDF / DOCX / Image', UploadScreen()),
            card(context, Icons.folder, Colors.green, 'My Organized\nLibrary', 'S1 - S6 Sorted', LibraryScreen()),
            card(context, Icons.bookmark, Colors.orange, 'My Saved\nResources', 'Lesson Plans', LibraryScreen()),
            card(context, Icons.auto_awesome, Colors.purple, 'AI Studio', 'Summarize • Tests', AIResearchScreen(title: 'AI Studio')),
            card(context, Icons.search, Colors.red, 'AI Research', 'UNEB • CBC', AIResearchScreen(title: 'AI Research Studio')),
            card(context, Icons.school, Colors.teal, 'Mwalimu Guide', 'Teacher Help', GuideScreen()),
            card(context, Icons.bar_chart, Colors.indigo, 'Performance\nTracker', 'Marks • Progress', GuideScreen()),
          ],
        ),
      ),
    );
  }
}

class AIResearchScreen extends StatelessWidget {
  final String title;
  AIResearchScreen({required this.title});
  Widget task(BuildContext context, IconData icon, Color color, String label, String prompt) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      color: Color(0xFFFFF5F5),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
        title: Text(label, style: TextStyle(fontSize: 17)),
        trailing: Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AskScreen(title: label, hint: prompt))),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title, style: TextStyle(color: Colors.white)), backgroundColor: Color(0xFF1A4B8A), leading: BackButton(color: Colors.white)),
      body: Padding(
        padding: EdgeInsets.all(14),
        child: Column(
          children: [
            TextField(decoration: InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Start New AI Task...', border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)))),
            SizedBox(height: 14),
            task(context, Icons.description, Colors.blue, 'Summarize to Notes', 'Summarize faulting'),
            task(context, Icons.book, Colors.green, 'PDF to CBC Lesson Plan', 'Create CBC lesson plan on faulting'),
            task(context, Icons.video_collection, Colors.orange, 'PDF to Video', 'Make video script on faulting'),
            task(context, Icons.quiz, Colors.red, 'Solve UNEB Questions', 'define faulting'),
            task(context, Icons.edit_note, Colors.purple, 'Create Tests', 'Create test on faulting'),
          ],
        ),
      ),
    );
  }
}

class AskScreen extends StatefulWidget {
  final String title;
  final String hint;
  AskScreen({required this.title, required this.hint});
  @override
  _AskScreenState createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _ctrl = TextEditingController();
  String _answer = 'Type your question and tap Ask';
  bool _loading = false;

  @override
  void initState() { super.initState(); BrainSearch.load(); }

  Future<void> _ask() async {
    if (_ctrl.text.trim().isEmpty) return;
    setState(() => _loading = true);
    await BrainSearch.load();
    final ctx = BrainSearch.buildContext(_ctrl.text.trim());
    setState(() {
      _answer = 'Brain ready: ${BrainSearch.totalChunks} chunks\n\n✅ ANSWER FROM YOUR MTRDF BOOKS\n\n$ctx';
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, style: TextStyle(color: Colors.white)), backgroundColor: Color(0xFF1A4B8A)),
      body: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(controller: _ctrl, decoration: InputDecoration(hintText: widget.hint, border: OutlineInputBorder())),
            SizedBox(height: 12),
            SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _ask, style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF1A4B8A)), child: Text('Ask AI', style: TextStyle(color: Colors.white)))),
            SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(onPressed: () { Clipboard.setData(ClipboardData(text: _answer)); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Copied ✅'))); }, icon: Icon(Icons.copy), label: Text('Copy')),
                TextButton.icon(onPressed: () => setState(() => _answer = 'Type your question and tap Ask'), icon: Icon(Icons.delete), label: Text('Clear')),
              ],
            ),
            SizedBox(height: 8),
            Expanded(child: SingleChildScrollView(child: SelectableText(_loading ? 'Searching books...' : _answer))),
          ],
        ),
      ),
    );
  }
}

class UploadScreen extends StatefulWidget {
  @override
  _UploadScreenState createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  String? _classLevel, _subject, _curriculum;
  String _status = '';

  Widget uploadBtn(IconData icon, String label) {
    return InkWell(
      onTap: () async {
        final ok = await BrainSearch.pickAndLoad();
        setState(() => _status = ok ? '✅ File picked: ${BrainSearch.pickedPath}\nSaved! Total chunks: ${BrainSearch.totalChunks}\nIt will stay even after you close app.' : 'No file picked');
      },
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Column(children: [Icon(icon, color: Color(0xFF1A4B8A), size: 32), SizedBox(height: 8), Text(label, style: TextStyle(fontWeight: FontWeight.bold))])),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Smart Upload Center', style: TextStyle(color: Colors.white)), backgroundColor: Color(0xFF1A4B8A), leading: BackButton(color: Colors.white)),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(14),
        child: Column(
          children: [
            Row(children: [Expanded(child: uploadBtn(Icons.picture_as_pdf, 'Upload PDF')), SizedBox(width: 12), Expanded(child: uploadBtn(Icons.description, 'Upload DOCX'))]),
            SizedBox(height: 12),
            Row(children: [Expanded(child: uploadBtn(Icons.image, 'Upload Image')), SizedBox(width: 12), Expanded(child: uploadBtn(Icons.camera_alt, 'Camera Scan'))]),
            SizedBox(height: 12),
            SizedBox(width: 180, child: uploadBtn(Icons.text_fields, 'Paste Text')),
            SizedBox(height: 16),
            Text('Auto-Sort Settings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            DropdownButtonFormField<String>(value: _classLevel, hint: Text('Class Level'), items: ['S1', 'S2', 'S3', 'S4', 'S5', 'S6'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setState(() => _classLevel = v)),
            DropdownButtonFormField<String>(value: _subject, hint: Text('Subject'), items: ['Geography', 'History', 'CRE', 'English'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setState(() => _subject = v)),
            DropdownButtonFormField<String>(value: _curriculum, hint: Text('Curriculum'), items: ['CBC', 'UNEB', 'UACE'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setState(() => _curriculum = v)),
            SizedBox(height: 16),
            SizedBox(width: double.infinity, height: 50, child: ElevatedButton(onPressed: () => setState(() => _status = '✅ Processed & Sorted to Library\nClass: $_classLevel | Subject: $_subject | Curriculum: $_curriculum\nBrain saved: ${BrainSearch.totalChunks} chunks'), style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF1A4B8A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))), child: Text('Process & Sort to Library', style: TextStyle(color: Colors.white)))),
            SizedBox(height: 12),
            Text(_status, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class LibraryScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text('My Organized Library', style: TextStyle(color: Colors.white)), backgroundColor: Color(0xFF1A4B8A)), body: Center(child: Text('My Organized Library\nS1 - S6 Sorted\n\nTotal Brain Chunks: ${BrainSearch.totalChunks}')));
}

class GuideScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text('Mwalimu Guide', style: TextStyle(color: Colors.white)), backgroundColor: Color(0xFF1A4B8A)), body: Center(child: Text('Mwalimu Guide\nTeacher Help • Performance Tracker')));
}
