import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/sync_ios_config.dart';

void main() {
  test('the iOS build takes its auth values from config/auth.json', () {
    expect(
      File(output).readAsStringSync(),
      iosConfig('config/auth.json'),
      reason: 'run: dart run tool/sync_ios_config.dart',
    );
  });
}
