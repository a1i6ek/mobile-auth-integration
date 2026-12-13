import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:store/src/config.dart';

Map<String, Object?> exported() => jsonDecode(File('config/auth.json').readAsStringSync());
Map<String, Object?> providerApps() =>
    jsonDecode(File('config/provider_apps.json').readAsStringSync());

void main() {
  void check(String issuer, {bool release = false}) =>
      AppConfig(issuer: issuer, clientId: 'x').check(release: release);

  test('https anywhere; http only to this machine, and never in a release', () {
    check('https://id.avtotet.com');
    check('http://localhost:5173');
    expect(() => check('http://localhost:5173', release: true), throwsStateError);
    expect(() => check('http://id.avtotet.com'), throwsStateError);
    expect(() => check(''), throwsStateError);
    expect(
      () => AppConfig(issuer: 'https://a.b', clientId: '').check(release: true),
      throwsStateError,
    );
  });

  test('reads the exported files the app ships', () {
    final config = AppConfig.fromJson(exported(), providerApps: providerApps())
      ..check(release: true);
    expect(config.issuer, 'https://id.avtotet.com');
    expect(config.clientId, '0b588543bd425ce62930f3b3005e4c38');
    expect(config.redirectUri, 'com.avtotet.store:/oauth2redirect');
    expect(config.redirectScheme, 'com.avtotet.store');
    expect(config.androidPackage, 'com.avtotet.store');
    expect(config.scopes, contains('offline_access'));
    final telegram = config.socialApp('telegram')!;
    expect(telegram.appClientId, '7491884325');
    expect(telegram.redirectUri, 'https://app1724168484-login.tg.dev/tglogin');
    expect(config.socialApp('google'), isNull);

    final dev = AppConfig.fromJson(jsonDecode(File('config/auth.dev.json').readAsStringSync()))
      ..check(release: false);
    expect(dev.issuer, 'http://localhost:5173');
    expect(dev.social, isEmpty);
  });

  test('refuses another format or version, and missing essentials', () {
    expect(() => AppConfig.fromJson(exported()..['version'] = 2), throwsFormatException);
    expect(() => AppConfig.fromJson(exported()..['format'] = 'x'), throwsFormatException);
    expect(() => AppConfig.fromJson(exported()..remove('issuer')), throwsFormatException);
    expect(() => AppConfig.fromJson([]), throwsFormatException);
    final noClient = exported();
    (noClient['application']! as Map)['client_id'] = '';
    expect(() => AppConfig.fromJson(noClient), throwsFormatException);
  });

  test('the redirect is a private-use scheme, and provider links are https', () {
    for (final redirect in ['https://evil.example/cb', 'store:/cb', 'com.a.b:/cb?x=1']) {
      final json = exported();
      (json['application']! as Map)['redirect_uri'] = redirect;
      expect(() => AppConfig.fromJson(json).check(release: true), throwsStateError);
    }
    final json = exported();
    ((json['social']! as List).single as Map)['android_redirect_uri'] = 'tg://login';
    expect(() => AppConfig.fromJson(json).check(release: true), throwsStateError);
    expect(
      () => AppConfig.fromJson(
        exported(),
        providerApps: {
          'telegram': {'android_redirect_uri': 'http://app1-login.tg.dev/tglogin'},
        },
      ).check(release: true),
      throwsStateError,
    );
  });

  test('a provider without its app settings signs in in the browser', () {
    final json = exported();
    ((json['social']! as List).single as Map)['app_client_id'] = '';
    expect(AppConfig.fromJson(json, providerApps: providerApps()).socialApp('telegram'), isNull);
    // The export alone: the server keeps no provider app links.
    expect(AppConfig.fromJson(exported()).socialApp('telegram'), isNull);
  });

  test('the app\'s own provider links apply only to providers the export offers', () {
    final json = exported()..['social'] = <Object?>[];
    final config = AppConfig.fromJson(json, providerApps: providerApps());
    expect(config.socialApp('telegram'), isNull);
  });

  test('an export\'s own provider link wins over the app\'s', () {
    final json = exported();
    ((json['social']! as List).single as Map)['android_redirect_uri'] =
        'https://app9-login.tg.dev/tglogin';
    final config = AppConfig.fromJson(json, providerApps: providerApps());
    expect(config.socialApp('telegram')!.redirectUri, 'https://app9-login.tg.dev/tglogin');
  });

  test('reads what the server exports (its mobile_config_test, verbatim)', () {
    const export =
        '{"format":"id-mobile-config","version":1,"issuer":"https://id.example.com",'
        '"application":{"client_id":"client","name":"Shop","redirect_uri":"com.example.shop:/oauth2redirect",'
        '"scopes":["openid","profile","email","phone","offline_access"],"native_sign_in":true},'
        '"android":{"package":"com.example.shop","play_cloud_project_number":""},'
        '"ios":{"bundle_id":"com.example.shop","team_id":"ABCDE12345"},'
        '"social":[{"slug":"telegram","kind":"telegram","name":"Telegram","app_client_id":"7491884325",'
        '"android_redirect_uri":"","ios_redirect_uri":""}]}';
    final config = AppConfig.fromJson(
      jsonDecode(export),
      providerApps: {
        'telegram': {'android_redirect_uri': 'https://app1-login.tg.dev/tglogin'},
      },
    )..check(release: true);
    expect(config.redirectScheme, 'com.example.shop');
    expect(config.androidPackage, 'com.example.shop');
    expect(config.scopes, ['openid', 'profile', 'email', 'phone', 'offline_access']);
    expect(config.socialApp('telegram')!.appClientId, '7491884325');
    expect(config.socialApp('telegram')!.redirectUri, 'https://app1-login.tg.dev/tglogin');
  });
}
