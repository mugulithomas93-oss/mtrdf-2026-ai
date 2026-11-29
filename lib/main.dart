import 'package:flutter/material.dart';
import 'brain_search.dart';

void main() => runApp(MTRDFApp());

class MTRDFApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(debugShowCheckedModeBanner: false, title: 'MTRDF - 2026 AI',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: LoginScreen());
  }
}

// ---------- LOGIN ----------
class LoginScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(body: SafeArea(child: Padding(padding: EdgeInsets.all(20),
      child: Column(children: [
        SizedBox(height: 30),
        CircleAvatar(radius: 55, backgroundColor: Color(0xFF1A4B8A),
          child: Text('@\nmugThomas', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
        SizedBox(height: 12),
        Text('Research and Development Foundation', style: TextStyle(color: Colors.grey)),
        Text('MTRDF - 2026 AI', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Color(0xFF1A4B8A))),
        Text('EDUCATIONAL APP', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, letterSpacing: 2)),
        SizedBox(height: 6),
        Text('Ugandan Secondary School Teachers\nGeography & History', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
        SizedBox(height: 12),
        Container(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(20)),
          child: Text('Be Loved • Be Respected • Be Successful', style: TextStyle(color: Color(0xFF1A4B8A), fontWeight: FontWeight.bold))),
        Spacer(),
        TextField(decoration: InputDecoration(labelText: 'Email / Username', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
        SizedBox(height: 12),
        TextField(obscureText: true, decoration: InputDecoration(labelText: 'Password', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
        SizedBox(height: 16),
        SizedBox(width: double.infinity, height: 50,
          child: ElevatedButton(onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => TeacherHome())),
            style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF1A4B8A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
            child: Text('LOGIN', style: TextStyle(fontSize: 16)))),
        SizedBox(height: 12),
        OutlinedButton(onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => TeacherHome())), child: Text('Continue with Email')),
      ]))),
    );
  }
}

// ---------- JAMBO TEACHER HOME ----------
class TeacherHome extends StatelessWidget {
  Widget card(BuildContext context, IconData icon, Color color, String title, String subtitle, Widget page) {
    return InkWell(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      child: Card(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), elevation: 2,
        child: Padding(padding: EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
          SizedBox(height: 12), Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          SizedBox(height: 2), Text(subtitle, style: TextStyle(color: Colors.grey)),
        ]))));
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(backgroundColor: Color(0xFFEAF0F7),
      appBar: AppBar(backgroundColor: Color(0xFF1A4B8A), title: Text('Jambo, Teacher 👋')),
      body: Padding(padding: EdgeInsets.all(12),
        child: GridView.count(crossAxisCount: 2, childAspectRatio: 0.95, crossAxisSpacing: 12, mainAxisSpacing: 12, children: [
          card(context, Icons.upload_file, Colors.blue, 'Smart Upload', 'PDF / DOCX / Image', UploadScreen()),
          card(context, Icons.folder, Colors.green, 'My Organized\nLibrary', 'S1 - S6 Sorted', LibraryScreen()),
          card(context, Icons.bookmark, Colors.orange, 'My Saved\nResources', 'Lesson Plans', LibraryScreen()),
          card(context, Icons.auto_awesome, Colors.purple, 'AI Studio', 'Summarize • Tests', AIResearchScreen(title: 'AI Studio')),
          card(context, Icons.search, Colors.red, 'AI Research', 'UNEB • CBC', AIResearchScreen(title: 'AI Research Studio')),
          card(context, Icons.school, Colors.teal, 'Mwalimu Guide', 'Teacher Help', GuideScreen()),
          card(context, Icons.bar_chart, Colors.indigo, 'Performance\nTracker', 'Marks • Progress', GuideScreen()),
        ])));
  }
}

// ---------- AI RESEARCH STUDIO - EXACTLY LIKE YOUR SCREENSHOT ----------
class AIResearchScreen extends StatelessWidget {
  final String title;
  AIResearchScreen({required this.title});
  Widget task(BuildContext context, IconData icon, Color color, String label, String prompt) {
    return Card(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), color: Color(0xFFFFF5F5),
      child: ListTile(leading: CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
        title: Text(label, style: TextStyle(fontSize: 17)),
        trailing: Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AskScreen(title: label, hint: prompt)))));
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text(title), backgroundColor: Color(0xFF1A4B8A), leading: BackButton()),
      body: Padding(padding: EdgeInsets.all(14), child: Column(children: [
        TextField(decoration: InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Start New AI Task...', border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)))),
        SizedBox(height: 14),
        task(context, Icons.description, Colors.blue, 'Summarize to Notes', 'Summarize faulting'),
        task(context, Icons.book, Colors.green, 'PDF to CBC Lesson Plan', 'Create CBC lesson plan on faulting'),
        task(context, Icons.video_collection, Colors.orange, 'PDF to Video', 'Make video script on faulting'),
        task(context, Icons.quiz, Colors.red, 'Solve UNEB Questions', 'define faulting'),
        task(context, Icons.edit_note, Colors.purple, 'Create Tests', 'Create test on faulting'),
      ])));
  }
}

// ---------- ASK SCREEN - USES FIXED BRAIN ----------
class AskScreen extends StatefulWidget {
  final String title; final String hint;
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
    setState(() { _answer = 'Brain ready: ${BrainSearch.totalChunks} chunks\n\n✅ ANSWER FROM YOUR MTRDF BOOKS\n\n$ctx'; _loading = false; });
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text(widget.title), backgroundColor: Color(0xFF1A4B8A)),
      body: Padding(padding: EdgeInsets.all(16), child: Column(children: [
        TextField(controller: _ctrl, decoration: InputDecoration(hintText: widget.hint, border: OutlineInputBorder())),
        SizedBox(height: 12),
        SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _ask, child: Text('Ask AI'))),
        SizedBox(height: 12),
        Expanded(child: SingleChildScrollView(child: Text(_loading ? 'Searching books...' : _answer))),
      ])));
  }
}

// ---------- SMART UPLOAD CENTER - EXACTLY LIKE YOUR SCREENSHOT ----------
class UploadScreen extends StatefulWidget {
  @override
  _UploadScreenState createState() => _UploadScreenState();
}
class _UploadScreenState extends State<UploadScreen> {
  String? _classLevel, _subject, _curriculum;
  String _status = '';
  Widget uploadBtn(IconData icon, String label) {
    return InkWell(onTap: () async {
      final ok = await BrainSearch.pickAndLoad();
      setState(() => _status = ok ? '✅ File picked: ${BrainSearch.pickedPath}\nTap Process to add to Library' : 'No file picked');
    }, child: Card(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Column(children: [Icon(icon, color: Color(0xFF1A4B8A), size: 32), SizedBox(height: 8), Text(label, style: TextStyle(fontWeight: FontWeight.bold))]))));
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text('Smart Upload Center'), backgroundColor: Color(0xFF1A4B8A), leading: BackButton()),
      body: SingleChildScrollView(padding: EdgeInsets.all(14), child: Column(children: [
        Row(children: [Expanded(child: uploadBtn(Icons.picture_as_pdf, 'Upload PDF')), SizedBox(width: 12), Expanded(child: uploadBtn(Icons.description, 'Upload DOCX'))]),
        SizedBox(height: 12),
        Row(children: [Expanded(child: uploadBtn(Icons.image, 'Upload Image')), SizedBox(width: 12), Expanded(child: uploadBtn(Icons.camera_alt, 'Camera Scan'))]),
        SizedBox(height: 12),
        SizedBox(width: 180, child: uploadBtn(Icons.text_fields, 'Paste Text')),
        SizedBox(height: 16),
        Text('Auto-Sort Settings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        DropdownButtonFormField<String>(value: _classLevel, hint: Text('Class Level'), items: ['S1','S2','S3','S4','S5','S6'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setState(() => _classLevel = v)),
        DropdownButtonFormField<String>(value: _subject, hint: Text('Subject'), items: ['Geography','History','CRE','English'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setState(() => _subject = v)),
        DropdownButtonFormField<String>(value: _curriculum, hint: Text('Curriculum'), items: ['CBC','UNEB','UACE'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setState(() => _curriculum = v)),
        SizedBox(height: 16),
        SizedBox(width: double.infinity, height: 50, child: ElevatedButton(
          onPressed: () => setState(() => _status = '✅ Processed & Sorted to Library\nClass: $_classLevel | Subject: $_subject | Curriculum: $_curriculum'),
          style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF1A4B8A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
          child: Text('Process & Sort to Library'))),
        SizedBox(height: 12),
        Text(_status, textAlign: TextAlign.center),
      ])));
  }
}

class LibraryScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text('My Organized Library'), backgroundColor: Color(0xFF1A4B8A)), body: Center(child: Text('My Organized Library\nS1 - S6 Sorted')));
}
class GuideScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text('Mwalimu Guide'), backgroundColor: Color(0xFF1A4B8A)), body: Center(child: Text('Mwalimu Guide\nTeacher Help • Performance Tracker')));
}
