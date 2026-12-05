import 'package:flutter_test/flutter_test.dart';

import 'logic/logic_cases.dart';

void main() {
  runLogicCases(
    (name, body) => test(name, body),
    (actual, expected, [reason]) => expect(actual, equals(expected), reason: reason),
  );
}
