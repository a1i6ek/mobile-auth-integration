// Writes ios/Flutter/Auth.xcconfig from the app's config/auth.json, so the iOS build
// (Info.plist, Runner.entitlements) takes the issuer's host, Google's iOS client and the
// providers' App Link host from the same file as the Dart side. Run it after changing it:
//
//   dart run tool/sync_ios_config.dart [config/auth.json]
//
// test/config/ios_config_test.dart fails while the two disagree.
import 'dart:convert';
import 'dart:io';

const output = 'ios/Flutter/Auth.xcconfig';

/// A host never served, for a setting the build needs a value for when no provider has one.
const noHost = 'no-provider-app.invalid';

void main(List<String> args) {
  final path = args.isNotEmpty ? args.first : 'config/auth.json';
  File(output).writeAsStringSync(iosConfig(path));
  stdout.writeln('wrote $output from $path');
}

String iosConfig(String path) {
  final config =
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  final host = Uri.parse(config['issuer']! as String).host;
  var google = '';
  var appLinkHost = noHost;
  final providers = (config['providers'] as Map<String, Object?>? ?? const {})
      .values
      .cast<Map<String, Object?>>();
  for (final provider in providers) {
    final iosClient = provider['ios_client_id'] as String? ?? '';
    if (google.isEmpty && iosClient.endsWith('.apps.googleusercontent.com')) {
      google = iosClient;
    }
    final link = provider['ios_app_link'] as String? ?? '';
    if (link.isNotEmpty && appLinkHost == noHost) {
      appLinkHost = Uri.parse(link).host;
    }
  }
  // 123-abc.apps.googleusercontent.com → com.googleusercontent.apps.123-abc
  final reversed = google.isEmpty ? '' : google.split('.').reversed.join('.');
  return '''
// Written by tool/sync_ios_config.dart from $path: do not edit.
AUTH_ISSUER_HOST = $host
GOOGLE_IOS_CLIENT_ID = $google
GOOGLE_REVERSED_CLIENT_ID = $reversed
PROVIDER_APP_LINK_HOST = $appLinkHost
''';
}
