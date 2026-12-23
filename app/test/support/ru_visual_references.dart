// SHA-256 of the reviewed PNGs for fork-specific screens (Actions 51284077185).
// Keep official reference images intact. Each RU snapshot has exactly one
// accepted encoding, with no pixel tolerance. An upstream match also fails
// if the reviewed RU elements have disappeared.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void useRussianVisualReferences() {
  final current = goldenFileComparator;
  if (current is LocalFileComparator) {
    goldenFileComparator = _EditionComparator(current);
  }
}

class _EditionComparator extends GoldenFileComparator {
  _EditionComparator(this.standard);
  final LocalFileComparator standard;

  static final _references = (jsonDecode(
    File('test/support/ru_visual_references.json').readAsStringSync(),
  ) as Map).cast<String, String>();

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final absolute = standard.basedir.resolveUri(golden);
    final path = absolute.path;
    final root = path.lastIndexOf('/test/');
    final key = root < 0 ? path : path.substring(root + 1);
    final expected = _references[key];
    if (expected == null) return standard.compare(imageBytes, golden);
    final actual = sha256.convert(imageBytes).toString();
    if (actual != expected) {
      throw TestFailure('RU visual reference changed for $key. Expected $expected, got $actual.');
    }
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) => standard.update(golden, imageBytes);
}
