import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'brain_search.dart';

void main() {
  runApp(const MTRDFApp());
}

class MTRDFApp extends StatelessWidget {
  const MTRDFApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MTRDF AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MTRDF AI'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Welcome to MTRDF',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text('Your UNEB & UACE Study Assistant - Answers from YOUR books.'),
          const SizedBox(height: 20),
          _menuCard(
            context,
            icon: Icons.school,
            title: 'AI Studio - Solve UNEB',
            subtitle: 'Type any question, get answer from MTRDF books',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AIStudioPage()),
            ),
          ),
          _menuCard(
            context,
            icon: Icons.book,
            title: 'MTRDF Books',
            subtitle: 'Your brain.json books are loaded in AI Studio',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AIStudioPage()),
            ),
          ),
          _menuCard(
            context,
            icon: Icons.quiz,
            title: 'Practice Questions',
            subtitle: 'Try: define vulcanicity, define fieldwork, soil erosion',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AIStudioPage()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menuCard(BuildContext context, {required IconData icon, required String title, required String subtitle, required VoidCallback onTap}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(child: Icon(icon)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: onTap,
      ),
    );
  }
}

class AIStudioPage extends StatefulWidget {
  const AIStudioPage({super.key});
  @override
  State<AIStudioPage> createState() => _AIStudioPageState();
}

class _AIStudioPageState extends State<AIStudioPage> {
  final inputController = TextEditingController();
  String output = '';
  String brainStatus = 'Brain not loaded';
  bool isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadBrain();
  }

  Future<void> _loadBrain() async {
    await BrainSearch.load();
    setState(() {
      if (BrainSearch.totalChunks > 0) {
        brainStatus = 'Brain ready: ${BrainSearch.totalChunks} chunks';
      } else {
        brainStatus = 'Brain not found - Tap Pick brain.json';
      }
    });
  }

  Future<void> _pickBrain() async {
    setState(() => isLoading = true);
    bool ok = await BrainSearch.pickAndLoad();
    setState(() {
      isLoading = false;
      if (ok) {
        brainStatus = 'Brain ready: ${BrainSearch.totalChunks} chunks';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Brain loaded: ${BrainSearch.totalChunks} chunks')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No file picked')),
        );
      }
    });
  }

  String generateFallback(String question) {
    return '''$question

STEP 1: Define key terms
Define the main term in your own words from the question.

STEP 2: Explain
Explain the causes / processes / factors in 3-4 points.

STEP 3: Examples from Uganda / East Africa
Give 2-3 real examples.

STEP 4: Importance / Effects / Conclusion
Finish with importance, effects and a short conclusion.

Tip: Load your MTRDF books with "Pick brain.json" to get the exact book answer.''';
  }

  Future<void> _generate() async {
    final q = inputController.text.trim();
    if (q.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please type a question first')),
      );
      return;
    }
    setState(() => isLoading = true);
    // Small delay so UI shows loading
    await Future.delayed(const Duration(milliseconds: 300));
    String brain = '';
    if (BrainSearch.totalChunks > 0) {
      brain = BrainSearch.buildContext(q);
    }
    String result;
    if (brain.isEmpty || brain.contains('No relevant content')) {
      result = generateFallback(q);
    } else {
      // ONLY book answer - no generic STEP template
      result = '✅ ANSWER FROM YOUR MTRDF BOOKS\n\n$brain';
    }
    setState(() {
      output = result;
      isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Studio - Solve UNEB'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.memory, color: Colors.blue),
                  const SizedBox(width: 8),
                  Expanded(child: Text(brainStatus, style: const TextStyle(fontWeight: FontWeight.bold))),
                  TextButton(
                    onPressed: _pickBrain,
                    child: const Text('📂 Pick brain.json'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text('Type your question:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: inputController,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'e.g. define vulcanicity\ndefine fieldwork\nsoil erosion',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: isLoading ? null : _generate,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: isLoading
                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text('Generate Answer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      inputController.text = 'define vulcanicity';
                      _generate();
                    },
                    child: const Text('Try: Vulcanicity'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      inputController.text = 'define fieldwork';
                      _generate();
                    },
                    child: const Text('Try: Fieldwork'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (output.isNotEmpty) ...[
              const Text('Answer:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: SelectableText(output, style: const TextStyle(fontSize: 15, height: 1.5)),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: output));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied!')),
                  );
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy Answer'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
