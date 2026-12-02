import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Bytes sampled from the start, middle and end of a file.
const _sampleBytes = 16 * 1024;

/// Cheap content identity for [path], or null when the file cannot be read.
///
/// Uses the file size plus SHA-256 of three small samples. Identical copies
/// of a book therefore share a fingerprint even when their paths differ,
/// while two different files of the same size are overwhelmingly unlikely to
/// collide. Full-content hashing is avoided because CBZ and PDF files can be
/// hundreds of megabytes.
String? fileFingerprint(String path, {int? size}) {
  try {
    final length = size ?? File(path).lengthSync();
    final starts = <int>{
      0,
      max(0, length ~/ 2 - _sampleBytes ~/ 2),
      max(0, length - _sampleBytes),
    }.toList()..sort();

    final bytes = <int>[...utf8.encode('$length:')];
    final reader = File(path).openSync();
    try {
      for (final start in starts) {
        reader.setPositionSync(start);
        bytes.addAll(reader.readSync(min(_sampleBytes, length - start)));
      }
    } finally {
      reader.closeSync();
    }
    return sha256.convert(bytes).toString();
  } catch (_) {
    return null;
  }
}
