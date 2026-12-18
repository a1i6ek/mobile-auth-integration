import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/config/auth_config.dart';

Map<String, Object?> shipped() =>
    jsonDecode(File('config/auth.json').readAsStringSync());

Map<String, Object?> providersOf(Map<String, Object?> json) =>
    json['providers']! as Map<String, Object?>;

void main() {
  final refused = throwsA(isA<AuthConfigError>());
  AuthConfig config(String issuer) => AuthConfig(
    issuer: issuer,
    clientId: 'x',
    redirectUri: 'com.example.app:/cb',
    scopes: const ['openid'],
  );
  void check(String issuer, {bool release = false}) =>
      config(issuer).check(release: release);

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('https anywhere; http only to this machine, and never in a release', () {
    check('https://id.avtotet.com');
    check('http://localhost:5173');
    expect(() => check('http://localhost:5173', release: true), refused);
    expect(() => check('http://id.avtotet.com'), refused);
    expect(() => check(''), refused);
  });

  test('reads the files the app ships', () {
    final config = AuthConfig.fromJson(shipped())..check(release: true);
    expect(config.issuer, 'https://id.avtotet.com');
    expect(config.clientId, isNotEmpty);
    expect(config.redirectScheme, 'com.avtotet.store');
    expect(config.scopes, contains('offline_access'));
    expect(config.provider('telegram')!.clientId, '7491884325');
    expect(
      config.provider('google')!.clientId,
      endsWith('.apps.googleusercontent.com'),
    );

    final dev = AuthConfig.fromJson(
      jsonDecode(File('config/auth.dev.json').readAsStringSync()),
    )..check(release: false);
    expect(dev.issuer, 'http://localhost:5173');
    expect(dev.providers, isEmpty);
  });

  test('each platform takes its own provider settings', () {
    final config = AuthConfig.fromJson({
      'issuer': 'https://id.example.com',
      'client_id': 'client',
      'redirect_uri': 'com.example.shop:/oauth2redirect',
      'scopes': ['openid'],
      'android': {'play_cloud_project_number': '123456789012'},
      'providers': {
        'google': {
          'client_id': 'web.apps.googleusercontent.com',
          'ios_client_id': 'ios.apps.googleusercontent.com',
        },
        'telegram': {
          'client_id': '7491884325',
          'android_app_link': 'https://app1-login.tg.dev/tglogin',
        },
      },
    })..check(release: true);
    expect(config.playCloudProjectNumber, '123456789012');
    final google = config.provider('google')!;
    final telegram = config.provider('telegram')!;

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(
      google.appClientId,
      isEmpty,
      reason: 'Android signs in as the web client',
    );
    expect(telegram.appLink, 'https://app1-login.tg.dev/tglogin');

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(google.appClientId, 'ios.apps.googleusercontent.com');
    expect(telegram.appLink, isEmpty, reason: 'no App Link for iOS');
  });

  test('refuses what is missing or malformed', () {
    expect(() => AuthConfig.fromJson(shipped()..['scopes'] = []), refused);
    expect(() => AuthConfig.fromJson(shipped()..remove('issuer')), refused);
    expect(() => AuthConfig.fromJson(shipped()..['client_id'] = ''), refused);
    expect(() => AuthConfig.fromJson(shipped()..['providers'] = []), refused);
    expect(() => AuthConfig.fromJson([]), refused);
  });

  test('the redirect is a private-use scheme, and App Links are https', () {
    for (final redirect in [
      'https://evil.example/cb',
      'store:/cb',
      'com.a.b:/cb?x=1',
    ]) {
      expect(
        () =>
            AuthConfig.fromJson(shipped()..['redirect_uri'] = redirect)
                .check(release: true),
        refused,
      );
    }
    for (final link in ['tg://login', 'http://app1-login.tg.dev/tglogin']) {
      final json = shipped();
      providersOf(json)['telegram'] = {
        'client_id': '7491884325',
        'android_app_link': link,
      };
      expect(() => AuthConfig.fromJson(json).check(release: true), refused);
    }
  });

  test(
    'the API: its resource names the token, and its URL is held to https',
    () {
      final config = AuthConfig.fromJson(
        shipped()
          ..['api'] = {
            'resource': 'https://api.example.com',
            'url': 'https://api.example.com/v1',
          },
      )..check(release: true);
      expect(config.apiResource, 'https://api.example.com');
      expect(config.tokenOrigins, {
        'https://id.avtotet.com',
        'https://api.example.com',
      });
      expect(AuthConfig.fromJson(shipped()).tokenOrigins, {
        'https://id.avtotet.com',
      });

      for (final api in [
        {'resource': 'x', 'url': 'http://api.example.com'},
        {'url': 'https://api.example.com'},
      ]) {
        expect(
          () =>
              AuthConfig.fromJson(shipped()..['api'] = api)
                  .check(release: true),
          refused,
          reason: '$api',
        );
      }
    },
  );

  test('a provider the app has no settings for has none', () {
    expect(
      AuthConfig.fromJson(shipped()..['providers'] = <String, Object?>{})
          .provider('google'),
      isNull,
    );
  });
}
