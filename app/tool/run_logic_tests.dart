// Uruchamia testy logiki bez Fluttera:  dart run tool/run_logic_tests.dart
// ignore_for_file: avoid_print
import 'dart:io';

import '../test/logic/logic_cases.dart';

Future<void> main() async {
  final tests = <(String, Future<void> Function())>[];
  runLogicCases((name, body) => tests.add((name, body)), (actual, expected, [reason]) {
    if (!_deepEquals(actual, expected)) {
      throw StateError('oczekiwano <$expected>, jest <$actual>${reason == null ? '' : ' ($reason)'}');
    }
  });

  var failed = 0;
  for (final (name, body) in tests) {
    try {
      await body();
      print('  ✓ $name');
    } catch (e) {
      failed++;
      print('  ✗ $name\n      $e');
    }
  }
  print(failed == 0 ? '\nWszystkie testy (${tests.length}) zaliczone.' : '\n$failed z ${tests.length} testów nie przeszło.');
  exit(failed == 0 ? 0 : 1);
}

bool _deepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _deepEquals(a[k], b[k]));
  }
  if (a is Set && b is Set) return a.length == b.length && a.containsAll(b);
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
