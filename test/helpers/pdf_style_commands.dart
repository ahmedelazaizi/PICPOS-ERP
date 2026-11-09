import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Page content operators, excluding font/image streams that could mimic colors.
String pdfPageDrawingCommands(Uint8List bytes) {
  final source = latin1.decode(bytes);
  final references = RegExp(
    r'/Contents\s+(\d+)\s+0\s+R',
  ).allMatches(source).map((match) => match[1]!).toSet();
  if (references.isEmpty)
    throw const FormatException('No PDF page content streams');
  return references.map((id) => _drawingStream(source, id)).join('\n');
}

String _drawingStream(String source, String id) {
  final object = RegExp(
    '(?:^|\\n)$id 0 obj([\\s\\S]*?)endobj',
  ).firstMatch(source);
  if (object == null) throw FormatException('Missing content object $id');
  final content = object[1]!;
  final stream = RegExp(
    r'stream\r?\n([\s\S]*?)\r?\nendstream',
  ).firstMatch(content);
  if (stream == null) throw FormatException('Missing stream in object $id');
  final encoded = latin1.encode(stream[1]!);
  final dictionary = content.substring(0, stream.start);
  return latin1.decode(
    dictionary.contains('/FlateDecode')
        ? ZLibDecoder().convert(encoded)
        : encoded,
  );
}
