// The whole native sign-in against a running identity server in development mode, where every
// emailed code is 000000. Skipped unless LIVE_ISSUER is set:
//
//   LIVE_ISSUER=http://localhost:5173 LIVE_CLIENT_ID=<a mobile app with native sign-in on> \
//     flutter test test/live_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:store/src/auth/native_api.dart';
import 'package:store/src/auth/oauth_client.dart';
import 'package:store/src/auth/session.dart';
import 'package:store/src/config.dart';

import 'fake_server.dart' show FakeAttestor;

void main() {
  final issuer = Platform.environment['LIVE_ISSUER'];
  final clientId = Platform.environment['LIVE_CLIENT_ID'] ?? '';
  final email = Platform.environment['LIVE_EMAIL'] ?? 'mobile-test@example.com';

  test('signs in with an emailed code, renews, and signs out, all over the native API', () async {
    final config = AppConfig(issuer: issuer!, clientId: clientId);
    final oauth = OAuthClient(config);
    final api = NativeApi(oauth, attestor: FakeAttestor()..canAttest = false);

    final attempt = await api.start();
    expect(attempt.options.emailCode, isTrue);

    final sent = await attempt.sendEmailCode(email) as CodeSent;
    await expectLater(
      attempt.proveCode(sent, '111111'),
      throwsA(isA<SignInProblem>().having((p) => p.code, 'code', 'code_invalid')),
    );
    final step = await attempt.proveCode(sent, '000000', acceptTerms: true);
    final grant = await attempt.complete(step as Authorized);
    final claims = jwtClaims(grant.idToken);
    expect(claims['aud'], clientId);
    expect(claims['email'], email);
    expect(grant.refreshToken, isNotNull, reason: 'offline_access');

    final renewed = await oauth.refresh(grant.refreshToken!);
    expect(renewed.refreshToken, isNot(grant.refreshToken), reason: 'rotation');

    await oauth.revoke(renewed.refreshToken!);
    await expectLater(
      oauth.refresh(renewed.refreshToken!),
      throwsA(isA<OAuthError>().having((e) => e.sessionEnded, 'ended', isTrue)),
    );
  }, skip: issuer == null ? 'set LIVE_ISSUER to run against a server' : false);
}
