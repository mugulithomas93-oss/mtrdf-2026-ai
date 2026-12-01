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
            .replaceAll('&apos;',
