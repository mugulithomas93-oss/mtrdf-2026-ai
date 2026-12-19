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
    'what',
    'when',
    'where',
    'which',
    'who',
    'why',
    'how',
    'the',
    'and',
    'for',
    'with',
    'from',
    'that',
    'this',
    'are',
    'was',
    'were',
    'is',
    'of',
    'in',
    'to',
    'a',
    'an',
    'on',
    'by',
    'it',
    'its',
    'as',
    'at',
    'be',
    'can',
    'could',
    'would',
    'should',
    'do',
    'does',
    'did',
    'has',
    'have',
    'had',
    'will',
    'shall',
    'briefly',
    'following',
    'above',
    'below',
    'their',
    'them',
    'these',
    'those',
    'you',
    'your',
    'each',
    'some',
    'any',
    'many',
    'much',
    'into',
    'through',
    'about',
    'between',
    'within',
    'give',
    'given',
    'using',
    'use',
    'used',
    'one',
    'list',
    'state',
    'mention',
    'identify',
    'outline',
    'explain',
    'describe',
    'discuss',
    'examine',
    'assess',
    'evaluate',
    'account',
    'show',
    'write',
    'name',
    'provide'
  };

  static const Map<String, List<String>> _synonyms = {
    'importance': [
      'importances',
      'benefits',
      'benefit',
      'advantages',
      'advantage',
      'value',
      'significance',
      'usefulness',
      'contribution',
      'role',
      'roles'
    ],
    'causes': [
      'cause',
      'factors',
      'factor',
      'reasons',
      'reason',
      'origin',
      'origins',
      'source',
      'sources'
    ],
    'effects': [
      'effect',
      'impacts',
      'impact',
      'consequences',
      'consequence',
      'outcomes',
      'influence'
    ],
    'problems': [
      'problem',
      'challenges',
      'challenge',
      'difficulties',
      'disadvantages',
      'limitations',
      'obstacles'
    ],
    'solutions': [
      'solution',
      'measures',
      'measure',
      'remedies',
      'methods',
      'strategies',
      'control',
      'management'
    ],
    'ways': [
      'way',
      'methods',
      'means',
      'approaches',
      'techniques',
      'strategies'
    ],
    'characteristics': [
      'characteristic',
      'features',
      'properties',
      'attributes',
      'qualities',
      'nature'
    ],
    'difference': [
      'differences',
      'distinguish',
      'contrast'
    ],
    'similarities': [
      'similarity',
      'alike',
      'common'
    ]
  };

  static String _normalise(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static List<String> keywords(String question) => _normalise(question)
      .split(' ')
      .where((word) => word.length >= 3 && !stopWords.contains(word))
      .toSet()
      .toList();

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
        '\\b${RegExp.escape(word)}\\b',
        caseSensitive: false,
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

    void scoreText({
      required String text,
      required String documentName,
      required String itemSubject,
      required String itemClass,
      required String itemCurriculum,
    }) {
      if (subject != 'All' && itemSubject != subject) return;
      if (classLevel != 'All' && itemClass != classLevel) return;
      if (curriculum != 'All' && itemCurriculum != curriculum) return;

      final lower = _normalise(text);
      final title = _normalise(documentName);

      int score = 0;
      int matched = 0;

      for (final word in originalWords) {
        final count = _wordCount(lower, word);

        if (count > 0) {
          matched++;
          score += 10 + (count > 4 ? 4 : count);
        }

        if (_wordCount(title, word) > 0) score += 14;
      }

      for (final word in expandedWords) {
        if (originalWords.contains(word)) continue;

        final count = _wordCount(lower, word);

        if (count > 0) {
          score += 3 + (count > 3 ? 2 : count);
        }
      }

      score += matched * 7;

      if (normalQuestion.length >= 5 &&
          lower.contains(normalQuestion)) {
        score += 25;
      }

      if (text.trim().length < 70) {
        score = (score * 0.65).round();
      }

      if (score <= 0) return;

      candidates.add(
        SearchPassage(
          documentName: documentName,
          subject: itemSubject,
          classLevel: itemClass,
          text: text,
          score: score,
        ),
      );
    }

    for (final chunk in _chunks) {
      scoreText(
        text: chunk.text,
        documentName: chunk.docName,
        itemSubject: chunk.subject,
        itemClass: chunk.classLevel,
        itemCurriculum: chunk.curriculum,
      );
    }

    // Search individual document paragraphs as well, without duplicating
    // the entire document into the index.
    for (final document in _documents) {
      final paragraphs = document.text
          .split(RegExp(r'\n+|(?<=[.!?])\s+'))
          .map((item) => item.trim())
          .where((item) => item.length >= 35);

      for (final paragraph in paragraphs) {
        scoreText(
          text: paragraph,
          documentName: document.name,
          itemSubject: document.subject,
          itemClass: document.classLevel,
          itemCurriculum: document.curriculum,
        );
      }
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));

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

    if (q.contains('define') ||
        q.startsWith('what is ') ||
        q.startsWith('what are ')) {
      return 'definition';
    }

    if (q.contains('compare') ||
        q.contains('distinguish') ||
        q.contains('difference')) {
      return 'comparison';
    }

    if (q.contains('importance') ||
        q.contains('benefit') ||
        q.contains('advantage')) {
      return 'importance';
    }

    if (q.contains('cause') ||
        q.contains('factor') ||
        q.contains('reason')) {
      return 'causes';
    }

    if (q.contains('effect') ||
        q.contains('impact') ||
        q.contains('consequence')) {
      return 'effects';
    }

    if (q.contains('solution') ||
        q.contains('measure') ||
        q.contains('control') ||
        q.contains('how can')) {
      return 'solutions';
    }

    return 'general';
  }

  static List<String> _extractEvidenceSentences(
    String question,
    List<SearchPassage> results,
  ) {
    final words = _expandedKeywords(question);
    final scored = <MapEntry<String, int>>[];
    final seen = <String>{};

    for (final passage in results) {
      for (final sentence in passage.text.split(
        RegExp(r'(?<=[.!?])\s+|\n+|•'),
      )) {
        final clean = sentence
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceAll(RegExp(r'^[\d\W]+'), '')
            .trim();

        if (clean.length < 35 || clean.length > 420) continue;

        final key = _normalise(clean);

        if (key.length < 25 || !seen.add(key)) continue;

        int score = 0;
        final lower = _normalise(clean);

        for (final word in words) {
          if (_wordCount(lower, word) > 0) score += 5;
        }

        if (RegExp(
          r'\b(is|are|was|were|because|therefore|leads|causes|helps|enables|provides|results)\b',
          caseSensitive: false,
        ).hasMatch(clean)) {
          score += 3;
        }

        if (clean.endsWith('.') || clean.endsWith('?')) score++;

        if (score > 0) scored.add(MapEntry(clean, score));
      }
    }

    scored.sort((a, b) => b.value.compareTo(a.value));

    return scored.map((item) => item.key).toList();
  }

  static String buildDirectAnswer(
    String question,
    List<SearchPassage> results,
  ) {
    final requested = _requestedPointCount(question);
    final evidence = _extractEvidenceSentences(question, results);

    if (evidence.isEmpty) {
      return '''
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
    }

    final output = StringBuffer();
    final type = _commandType(question);
    final target =
        requested > 0 ? requested : evidence.length.clamp(1, 8).toInt();
    final selected = evidence.take(target).toList();

    output.writeln('MTRDF AI 19.0');
    output.writeln('OFFLINE SOURCE-BASED RESEARCH');
    output.writeln();
    output.writeln('Question: $question');
    output.writeln();

    if (type == 'definition') {
      output.writeln('CK - CONTENT KNOWLEDGE');

      final definition = evidence.firstWhere(
        (sentence) => RegExp(
          r'\b(is defined as|refers to|is the process|is a process|means|is the study of)\b',
          caseSensitive: false,
        ).hasMatch(sentence),
        orElse: () => evidence.first,
      );

      output.writeln(definition);
      output.writeln();
      output.writeln('CU - CONCEPTUAL UNDERSTANDING');

      for (final sentence
          in evidence.where((item) => item != definition).take(5)) {
        output.writeln('• $sentence');
      }
    } else {
      final heading = switch (type) {
        'importance' => 'IMPORTANCE / BENEFITS',
        'causes' => 'CAUSES / CONTRIBUTING FACTORS',
        'effects' => 'EFFECTS / CONSEQUENCES',
        'solutions' => 'POSSIBLE MEASURES / SOLUTIONS',
        'comparison' => 'COMPARATIVE INFORMATION',
        _ => 'RELEVANT ANSWER POINTS',
      };

      output.writeln(heading);
      output.writeln();

      for (int i = 0; i < selected.length; i++) {
        output.writeln('${i + 1}. ${selected[i]}');
        output.writeln();
      }

      if (requested > selected.length) {
        output.writeln(
          'SOURCE LIMITATION: The available sources yielded ${selected.length} distinct relevant statements, not $requested sufficiently supported points. Import additional notes or textbooks to complete the answer reliably.',
        );
        output.writeln();
      }
    }

    output.writeln('CK - CONTENT KNOWLEDGE');
    output.writeln(
      'Identify and state the relevant geographical or historical concept.',
    );
    output.writeln();
    output.writeln('CU - CONCEPTUAL UNDERSTANDING');
    output.writeln(
      'Explain the point clearly, showing how or why it is relevant.',
    );
    output.writeln();
    output.writeln('AP - APPLICATION');
    output.writeln(
      'Use an appropriate real-life example or local situation where the source provides sufficient evidence. Do not treat an invented example as a textbook quotation.',
    );
    output.writeln();
    output.writeln('SOURCE REFERENCES');

    for (final name in results.map((item) => item.documentName).toSet()) {
      output.writeln('• $name');
    }

    output.writeln();
    output.writeln('Library: $documentCount documents');
    output.writeln('Brain: $chunkCount passages');
    output.writeln();
    output.writeln(
      'Note: This answer is composed offline from retrieved local source material. Where the sources are incomplete, MTRDF reports the limitation rather than inventing evidence.',
    );

    return output.toString();
  }
}
