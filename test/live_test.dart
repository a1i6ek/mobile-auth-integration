// The whole native sign-in against a running identity server in development mode
// (MODE=dev), where every emailed code is 000000. Skipped unless LIVE_ISSUER is set:
//
//   LIVE_ISSUER=http://localhost:5173 LIVE_CLIENT_ID=<a native app with native sign-in on> \
//     flutter test test/live_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/api/auth_failure.dart';
import 'package:store/auth/api/json.dart';
import 'package:store/auth/api/native_auth_api.dart';
import 'package:store/auth/api/oauth_api.dart';
import 'package:store/auth/api/transport.dart';
import 'package:store/auth/flow/sign_in_controller.dart';
import 'package:store/auth/flow/sign_in_state.dart';

import 'support/harness.dart';

void main() {
  final issuer = Platform.environment['LIVE_ISSUER'];
  final clientId = Platform.environment['LIVE_CLIENT_ID'] ?? '';
  final redirectUri =
      Platform.environment['LIVE_REDIRECT_URI'] ??
      'com.avtotet.store:/oauth2redirect';
  final email = Platform.environment['LIVE_EMAIL'] ?? 'mobile-test@example.com';

  test(
    'signs in with an emailed code, renews, and signs out, over the native API',
    () async {
      final transport = Transport(issuer: Uri.parse(issuer!));
      final oauth = OAuthApi(
        transport,
        clientId: clientId,
        redirectUri: redirectUri,
      );
      final sink = RecordingSink();
      final controller = SignInController(
        api: NativeAuthApi(transport),
        oauth: oauth,
        issuer: issuer,
        clientId: clientId,
        redirectUri: redirectUri,
        scope: 'openid profile email offline_access',
        sink: sink,
        attestor: FakeAttestor()..canAttest = false,
      );

      await controller.start();
      final menu = (controller.state as ChooseMethod).menu;
      expect(
        menu.emailCode,
        isTrue,
        reason: 'the default flow offers emailed codes',
      );

      await controller.continueWithEmail(email);
      expect(controller.state, isA<EmailCodeEntry>());
      await controller.submitCode('111111');
      expect(controller.error, isA<CodeInvalid>());
      await controller.submitCode('000000', acceptTerms: true);
      expect(controller.state, isA<SignedIn>());

      final tokens = sink.tokens.single;
      expect(jwtClaims(tokens.idToken)['aud'], clientId);
      expect(tokens.refreshToken, isNotNull, reason: 'offline_access');

      final renewed = await oauth.refresh(tokens.refreshToken!);
      expect(
        renewed.refreshToken,
        isNot(tokens.refreshToken),
        reason: 'rotation',
      );

      await oauth.revoke(renewed.refreshToken!);
      await expectLater(
        oauth.refresh(renewed.refreshToken!),
        throwsA(isA<InvalidGrant>()),
      );
    },
    skip: issuer == null ? 'set LIVE_ISSUER to run against a server' : false,
  );
}
