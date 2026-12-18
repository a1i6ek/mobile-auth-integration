import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:store/auth/api/auth_failure.dart';
import 'package:store/auth/api/models.dart';
import 'package:store/auth/flow/sign_in_state.dart';
import 'package:store/auth/ui/auth_text.dart';
import 'package:store/auth/ui/sign_in_screen.dart';

import '../support/fake_id_server.dart';
import '../support/harness.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    Harness h, {
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AuthText.supported,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: SignInScreen(createController: () => h.controller),
      ),
    );
    await tester.pumpAndSettle();
  }

  const google = {
    'slug': 'google',
    'name': 'Google',
    'kind': 'google',
    'app_tokens': true,
    'browser_url': '$issuer/oauth2/social/google/start?request=request-1',
  };

  testWidgets('draws only what the flow offers', (tester) async {
    final h = Harness();
    h.server.login = {
      ...h.server.login,
      'steps': ['identifier', 'password'],
      'allow_registration': false,
      'allow_password_reset': false,
    };
    await show(tester, h);

    expect(find.byKey(const Key('identifier-field')), findsOneWidget);
    for (final hidden in [
      'country',
      'passkey',
      'create-account',
      'forgot-password',
      'use-password',
      'provider-google',
    ]) {
      expect(find.byKey(Key(hidden)), findsNothing, reason: hidden);
    }
  });

  testWidgets(
    'a method the server leaves out never appears, whatever the app could do',
    (tester) async {
      final h = Harness(sdks: [FakeSdk(ProviderKind.google)]);
      // Google is listed, but the flow has no social step; registration is on for the flow but
      // off for the application.
      h.server.providers = [google];
      h.server.login = {
        ...h.server.login,
        'steps': ['identifier', 'email_code', 'password'],
      };
      h.server.application = {
        ...h.server.application,
        'allow_registration': false,
      };
      await show(tester, h);

      expect(find.byKey(const Key('provider-google')), findsNothing);
      expect(find.byKey(const Key('create-account')), findsNothing);
      expect(find.byKey(const Key('use-password')), findsOneWidget);
      expect(find.byKey(const Key('forgot-password')), findsOneWidget);
    },
  );

  testWidgets('everything the server offers, providers in its order', (
    tester,
  ) async {
    final h = Harness();
    h.server.providers = [
      {...google, 'slug': 'telegram', 'name': 'Telegram', 'kind': 'telegram'},
      google,
    ];
    h.server.login = {
      ...h.server.login,
      'steps': [
        'identifier',
        'email_code',
        'password',
        'phone_code',
        'social',
        'totp',
      ],
      'phone_channels': ['telegram', 'whatsapp'],
    };
    await show(tester, h);

    expect(find.byKey(const Key('passkey')), findsOneWidget);
    expect(find.byKey(const Key('create-account')), findsOneWidget);
    final telegram = tester.getTopLeft(
      find.byKey(const Key('provider-telegram')),
    );
    final googleAt = tester.getTopLeft(
      find.byKey(const Key('provider-google')),
    );
    expect(telegram.dy, lessThan(googleAt.dy));

    // The phone number first, with its country and each channel; email on request.
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.byKey(const Key('country')), findsOneWidget);
    expect(find.byKey(const Key('send-telegram')), findsOneWidget);
    expect(find.byKey(const Key('send-whatsapp')), findsOneWidget);
    expect(find.byKey(const Key('continue')), findsNothing);
    expect(find.byKey(const Key('use-password')), findsNothing);

    await tester.tap(find.byKey(const Key('use-email')));
    await tester.pumpAndSettle();
    expect(find.text('Email'), findsOneWidget);
    expect(find.byKey(const Key('country')), findsNothing);
    expect(find.byKey(const Key('continue')), findsOneWidget);
    expect(find.byKey(const Key('use-password')), findsOneWidget);
    expect(find.byKey(const Key('use-phone')), findsOneWidget);
  });

  group('the phone number first, email on request', () {
    Harness phoneAndEmail() {
      final h = Harness();
      h.server.login = {
        ...h.server.login,
        'steps': ['identifier', 'email_code', 'phone_code'],
        'phone_channels': ['telegram'],
        'phone_default_country': 'KG',
      };
      return h;
    }

    testWidgets('an address goes on as an address', (tester) async {
      final h = phoneAndEmail();
      await show(tester, h);
      await tester.tap(find.byKey(const Key('use-email')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('identifier-field')),
        ' a@example.com ',
      );
      await tester.tap(find.byKey(const Key('continue')));
      await tester.pumpAndSettle();
      expect(
        h.server.bodies['/api/v1/native/email']?['email'],
        'a@example.com',
      );
      expect(h.server.bodies['/api/v1/native/phone'], isNull);
    });

    testWidgets('a number takes the country picked, in E.164', (tester) async {
      final h = phoneAndEmail();
      await show(tester, h);
      await tester.enterText(
        find.byKey(const Key('identifier-field')),
        '0555 123 456',
      );
      await tester.pumpAndSettle();
      expect(find.text('🇰🇬 +996'), findsOneWidget);
      await tester.tap(find.byKey(const Key('continue')));
      await tester.pumpAndSettle();
      expect(h.server.bodies['/api/v1/native/phone'], {
        'phone': '+996555123456',
        'channel': 'telegram',
        'request': 'request-1',
      });
    });

    testWidgets('a number with its own + keeps it, and shows no picker', (
      tester,
    ) async {
      final h = phoneAndEmail();
      await show(tester, h);
      await tester.enterText(
        find.byKey(const Key('identifier-field')),
        '+7 700 000 0000',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('country')), findsNothing);
      await tester.tap(find.byKey(const Key('continue')));
      await tester.pumpAndSettle();
      expect(h.server.bodies['/api/v1/native/phone']?['phone'], '+77000000000');
    });

    testWidgets('the picker changes the country code', (tester) async {
      final h = phoneAndEmail();
      await show(tester, h);
      await tester.enterText(find.byKey(const Key('identifier-field')), '555');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('country')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('country-search')), 'KZ');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('country-KZ')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('continue')));
      await tester.pumpAndSettle();
      expect(h.server.bodies['/api/v1/native/phone']?['phone'], '+7555');
    });

    testWidgets('what is not a number, or not an address, is said so', (
      tester,
    ) async {
      final h = phoneAndEmail();
      await show(tester, h);
      // Letters never reach the number's field; a lone + is no number.
      await tester.enterText(find.byKey(const Key('identifier-field')), '+');
      await tester.tap(find.byKey(const Key('continue')));
      await tester.pumpAndSettle();
      expect(find.text('That phone number is not valid.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('use-email')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('identifier-field')), 'bob');
      await tester.tap(find.byKey(const Key('continue')));
      await tester.pumpAndSettle();
      expect(find.text('Enter an email address'), findsOneWidget);
      expect(h.server.bodies['/api/v1/native/email'], isNull);
      expect(h.server.bodies['/api/v1/native/phone'], isNull);
    });

    testWidgets('a flow with numbers alone asks for a number', (tester) async {
      final h = Harness();
      h.server.login = {
        ...h.server.login,
        'steps': ['identifier', 'phone_code'],
        'phone_channels': ['whatsapp'],
      };
      await show(tester, h);
      expect(find.text('Phone number'), findsOneWidget);
      expect(find.byKey(const Key('country')), findsOneWidget);
      expect(find.byKey(const Key('use-email')), findsNothing);
    });

    testWidgets('a flow with addresses alone asks for an address', (
      tester,
    ) async {
      final h = Harness();
      h.server.login = {
        ...h.server.login,
        'steps': ['identifier', 'email_code'],
      };
      await show(tester, h);
      expect(find.text('Email'), findsOneWidget);
      expect(find.byKey(const Key('country')), findsNothing);
      expect(find.byKey(const Key('use-phone')), findsNothing);
    });
  });

  testWidgets('a closed door says so and offers nothing', (tester) async {
    final h = Harness();
    h.server.login = {...h.server.login, 'allow_sign_in': false};
    h.server.providers = [google];
    await show(tester, h);
    expect(find.byKey(const Key('sign-in-closed')), findsOneWidget);
    expect(find.byKey(const Key('identifier-field')), findsNothing);
    expect(find.byKey(const Key('provider-google')), findsNothing);
  });

  testWidgets('an unknown provider signs in in the browser', (tester) async {
    late Harness h;
    h = Harness(
      sdks: [FakeSdk(ProviderKind.google)],
      browser: FakeBrowser(
        (_) => Uri.parse(
          '$redirectUri?code=c&state=${h.server.state}&iss=$issuer',
        ),
      ),
    );
    h.server.providers = [
      {
        'slug': 'yandex',
        'name': 'Yandex',
        'kind': 'yandex',
        'app_tokens': true,
        'browser_url': '$issuer/oauth2/social/yandex/start?request=request-1',
      },
    ];
    await show(tester, h);
    await tester.tap(find.byKey(const Key('provider-yandex')));
    // Signed in, the screen spins until the app's gate replaces it.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(h.browser.opened.single.path, '/oauth2/social/yandex/start');
    expect(h.controller.state, isA<SignedIn>());
  });

  testWidgets(
    'a wrong password and an unknown account read the same, in every language',
    (tester) async {
      for (final language in ['en', 'ru', 'ky']) {
        final h = Harness();
        h.server.login = {
          ...h.server.login,
          'steps': ['identifier', 'password'],
        };
        await show(tester, h, locale: Locale(language));
        await tester.enterText(
          find.byKey(const Key('identifier-field')),
          'nobody@example.com',
        );
        await tester.tap(find.byKey(const Key('continue')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const Key('password-field')),
            matching: find.byType(EditableText),
          ),
          'x',
        );
        await tester.tap(find.byKey(const Key('password-submit')));
        await tester.pumpAndSettle();
        final shown = tester
            .widget<Text>(find.byKey(const Key('auth-error')))
            .data;
        expect(
          shown,
          AuthText.forLanguage(language).failure(const InvalidCredentials()),
        );
        expect(
          shown,
          isNot(contains('never shows')),
          reason: 'the server\'s detail is never shown',
        );
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
