import 'package:code_proxy/util/auth_token_util.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('masks long tokens keeping prefix and suffix', () {
    expect(
      maskAuthToken('cp-Frjr3JIQXa7Lm2Qk9VzTn8WyB4Hs6Pd1eR0uC-WA-g'),
      'cp-Frjr••••••••WA-g',
    );
  });

  test('hides short tokens entirely', () {
    expect(maskAuthToken('local-test-token'), 'local-t••••••••oken');
    expect(maskAuthToken('short-token'), '•••••••••••');
    expect(maskAuthToken(''), '');
  });
}
