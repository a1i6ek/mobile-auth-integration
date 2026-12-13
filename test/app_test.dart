import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:store/src/app.dart';
import 'package:store/src/auth/auth_service.dart';
import 'package:store/src/auth/oauth_client.dart';
import 'package:store/src/config.dart';

import 'auth_service_test.dart' show MemoryTokenStore;
import 'fake_server.dart';

void main() {
  testWidgets('signs in with an emailed code on the app\'s own screens, then signs out', (
    tester,
  ) async {
    final server = FakeServer();
    final oauth = OAuthClient(
      const AppConfig(issuer: issuer, clientId: clientId),
      client: server.client,
    );
    final auth = AuthService(authority: OAuthTokenAuthority(oauth), store: MemoryTokenStore());
    await tester.pumpWidget(AuthScope(auth: auth, api: server.api(), child: const AvtotetApp()));
    await tester.runAsync(auth.restore);
    await tester.pumpAndSettle();

    // What the flow offers: email (code or password), Telegram, registration.
    expect(find.text('Sign in to Avtotet Mobile'), findsOneWidget);
    expect(find.text('Continue with Telegram'), findsOneWidget);
    expect(find.text('Use a password'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'not-an-address');
    await tester.tap(find.text('Continue with email'));
    await tester.pumpAndSettle();
    expect(find.text('Type a valid email address.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'ada@example.com');
    await tester.tap(find.text('Continue with email'));
    await tester.pumpAndSettle();
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.text('We sent a code to a•••@example.com.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Code'), '111111');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('detail of code_invalid'), findsOneWidget, reason: "the server's sentence");

    await tester.enterText(find.widgetWithText(TextField, 'Code'), '000000');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(auth.isSignedIn, isTrue);
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('ada@example.com'), findsWidgets);

    await tester.scrollUntilVisible(
      find.text('Sign out'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Sign out')),
    );
    await tester.pumpAndSettle();
    expect(auth.status, AuthStatus.signedOut);
    expect(server.revoked, ['refresh-1']);
    auth.dispose();
  });

  testWidgets('a phone flow offers Telegram and WhatsApp, starting on the country code', (
    tester,
  ) async {
    final server = FakeServer()
      ..login = {
        'steps': ['identifier', 'phone_code'],
        'allow_sign_in': true,
        'phone_channels': ['telegram', 'whatsapp'],
        'phone_default_country': 'KG',
      }
      ..providers = [];
    final oauth = OAuthClient(
      const AppConfig(issuer: issuer, clientId: clientId),
      client: server.client,
    );
    final auth = AuthService(authority: OAuthTokenAuthority(oauth), store: MemoryTokenStore());
    await tester.pumpWidget(AuthScope(auth: auth, api: server.api(), child: const AvtotetApp()));
    await tester.runAsync(auth.restore);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 'Phone number'), findsOneWidget);
    expect(find.text('+996 '), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Create an account'), findsNothing, reason: 'registration needs a password');

    await tester.tap(find.text('WhatsApp'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '+996 555 123 456');
    await tester.tap(find.text('Send code by WhatsApp'));
    await tester.pumpAndSettle();
    expect(server.requests['/api/v1/native/phone']?['channel'], 'whatsapp');
    expect(find.text('Check WhatsApp'), findsOneWidget);
    expect(find.text('Send by Telegram instead'), findsOneWidget);
    auth.dispose();
  });
}
