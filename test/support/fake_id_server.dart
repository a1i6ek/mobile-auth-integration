import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:store/auth/api/json.dart';

const issuer = 'https://id.example.com';
const clientId = 'mobile-app';
const redirectUri = 'com.example.shop:/oauth2redirect';

String fakeJwt(JsonObject claims) {
  String part(Object json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'RS256', 'typ': 'JWT'})}.${part(claims)}.c2ln';
}

/// The identity server's native sign-in API and token endpoints, answering as its handlers do
/// (internal/http/native, signedin.Fail's problems, the token endpoint's OAuth errors): the
/// status codes, the wrapper keys (`code`, `phone`, `second_factor`, `authenticator`) and the
/// problem bodies.
class FakeIdServer {
  FakeIdServer({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;

  // --- What the server is set to -----------------------------------------------------------

  String attestation = 'off';
  JsonObject login = {
    'steps': ['identifier', 'email_code', 'password', 'social'],
    'allow_sign_in': true,
    'allow_registration': true,
    'allow_password_reset': true,
    'allow_email_change': true,
    'phone_channels': <String>[],
    'phone_countries': <String>[],
    'phone_default_country': '',
  };
  JsonObject application = {
    'name': 'Shop',
    'logo_url': '',
    'website_url': '',
    'privacy_url': 'https://shop.example.com/privacy',
    'terms_url': 'https://shop.example.com/terms',
    'allow_registration': true,
  };
  List<JsonObject> providers = [];
  Duration requestLifetime = const Duration(minutes: 30);

  /// What the next calls that prove someone answer, in order; then `authorized`.
  final afterProof = <JsonObject Function()>[];

  /// The next second-factor options (under `second_factor`).
  JsonObject secondFactorOptions = {
    'methods': ['totp', 'recovery_code'],
    'expires_at': '2030-01-01T00:00:00Z',
    'step_up': false,
    'enrol': false,
  };

  /// Tampering, to prove the app refuses it.
  String? wrongState, wrongIssuer, wrongNonce;

  /// The next call naming a request answers 410 `request_expired`, this many times.
  int expireRequests = 0;

  /// Refuse an App Attest assertion once (a key the server forgot).
  bool forgetAppleKey = false;

  /// What the refresh grant answers: tokens, or an OAuth error.
  String? refreshError;

  // --- What the app sent -------------------------------------------------------------------

  final calls = <String>[];
  final bodies = <String, JsonObject>{};
  final starts = <JsonObject>[];
  final revoked = <String>[];
  int refreshes = 0;
  int startsCount = 0;

  String? _state, _nonce, _challenge, _request;

  /// The state the app sent with its last start.
  String? get state => _state;
  int _codes = 0;

  http.Client get client => MockClient(_handle);

  JsonObject authorized({List<String> recoveryCodes = const []}) => {
    'status': 'authorized',
    'code': 'code-${++_codes}',
    'state': wrongState ?? _state,
    'iss': wrongIssuer ?? issuer,
    if (recoveryCodes.isNotEmpty) 'recovery_codes': recoveryCodes,
  };

  JsonObject _proved() =>
      afterProof.isEmpty ? authorized() : afterProof.removeAt(0)();

  static JsonObject emailChallenge() => {
    'code': {
      'handle': 'email-handle',
      'email': 'a***@example.com',
      'expires_at': '2030-01-01T00:10:00Z',
      'resend_after': 60,
      'attempts_left': 5,
    },
  };

  static JsonObject phoneChallenge(Object? channel) => {
    'phone': {
      'handle': 'phone-handle',
      'phone': '+996 *** *** 789',
      'channel': channel,
      'channels': ['telegram', 'whatsapp'],
      'expires_at': '2030-01-01T00:10:00Z',
      'resend_after': 60,
      'attempts_left': 5,
    },
  };

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    calls.add(path);
    if (path == '/oauth2/token') return _token(request.bodyFields);
    if (path == '/oauth2/revoke') {
      revoked.add(request.bodyFields['token'] ?? '');
      return http.Response('', 200);
    }
    final body = jsonDecode(request.body) as JsonObject;
    bodies[path] = body;
    final native = path.replaceFirst('/api/v1/native', '');

    if (path == '/api/v1/auth/reset-password') {
      return body['token'] == 'reset-1'
          ? _json(200, {'status': 'reset'})
          : _problem(410, 'reset_invalid');
    }
    if (native == '/challenge') {
      return _json(201, {
        'attestation': attestation,
        if (attestation != 'off') ...{
          'challenge': 'challenge-${startsCount + 1}',
          'expires_at': '2030-01-01T00:05:00Z',
        },
      });
    }
    if (native == '/start') return _start(body);

    final named = body['request'];
    if (named is String) {
      if (named != _request) return _problem(410, 'request_expired');
      if (expireRequests > 0) {
        expireRequests--;
        return _problem(410, 'request_expired');
      }
    }

    switch (native) {
      case '/password':
        return body['password'] == 'right password'
            ? _json(200, _proved())
            : _problem(401, 'invalid_credentials');
      case '/register':
        if ((body['password'] as String).length < 12) {
          return _problem(400, 'password_too_short', params: {'min': 12});
        }
        return _json(200, _proved());
      case '/forgot-password':
        return _json(202, {'status': 'sent'});
      case '/login/start':
        // The server's reading: an `@` is an address, anything else a number.
        final identifier = body['identifier'] as String;
        if (identifier.contains('@')) {
          return _json(200, {'kind': 'email', ...emailChallenge()});
        }
        return _json(200, {
          'kind': 'phone',
          ...phoneChallenge(body['channel']),
        });
      case '/email/resend':
        return _json(200, emailChallenge());
      case '/phone/resend':
        return _json(200, phoneChallenge(body['channel']));
      case '/email/code' || '/phone/code':
        if (expireRequests > 0) {
          expireRequests--;
          return _problem(410, 'request_expired');
        }
        return body['code'] == '000000'
            ? _json(200, _proved())
            : _problem(400, 'code_invalid');
      case '/passkey':
        return _json(200, {
          'handle': 'passkey-handle',
          'passkey': {
            'challenge': 'webauthn-challenge',
            'rpId': 'id.example.com',
            'userVerification': 'required',
          },
        });
      case '/passkey/finish':
        return _json(200, _proved());
      case '/second-factor/options':
        return _json(200, {'second_factor': secondFactorOptions});
      case '/second-factor':
        if (body['passkey'] != null) return _json(200, _proved());
        return body['code'] == '123456' || body['code'] == 'recovery-1'
            ? _json(200, _proved())
            : _problem(400, 'second_factor_invalid');
      case '/second-factor/authenticator':
        return _json(200, {
          'authenticator': {
            'secret': 'JBSWY3DPEHPK3PXP',
            'uri': 'otpauth://totp/Shop:ada?secret=JBSWY3DPEHPK3PXP',
          },
        });
      case '/second-factor/authenticator/confirm':
        return body['code'] == '123456'
            ? _json(200, authorized(recoveryCodes: ['rc-1', 'rc-2']))
            : _problem(400, 'second_factor_invalid');
      case '/second-factor/leave':
        return _json(200, {
          'status': 'refused',
          'error': 'access_denied',
          'error_description':
              'the person did not continue with two-step verification',
        });
      case '/agreements' || '/consent':
        return body['yes'] == true
            ? _json(200, _proved())
            : _json(200, {'status': 'refused', 'error': 'access_denied'});
    }
    if (native.startsWith('/social/')) {
      final slug = native.substring('/social/'.length);
      // The SDK was given app_nonce as it is: the token carries it.
      return body['id_token'] == '$slug-token-for-app-nonce-$startsCount'
          ? _json(200, _proved())
          : _problem(400, 'social_upstream');
    }
    return _problem(404, 'not_found');
  }

  http.Response _start(JsonObject body) {
    startsCount++;
    starts.add(body);
    final proof = body['attestation'] as JsonObject?;
    if (attestation == 'required' && proof == null) {
      return _json(400, {
        'error': 'attestation_failed',
        'error_description': 'the app did not attest',
      });
    }
    if (forgetAppleKey && proof?['apple_assertion'] != null) {
      forgetAppleKey = false;
      return _json(400, {'error': 'attestation_failed'});
    }
    if (body['code_challenge_method'] != 'S256' ||
        (body['code_challenge'] as String? ?? '').isEmpty) {
      return _json(400, {'error': 'invalid_request'});
    }
    _state = body['state'] as String?;
    _nonce = body['nonce'] as String?;
    _challenge = body['code_challenge'] as String?;
    _request = 'request-$startsCount';
    return _json(201, {
      'request': _request,
      'expires_at': _now().add(requestLifetime).toUtc().toIso8601String(),
      'application': application,
      'login': login,
      'providers': providers,
      'app_nonce': 'app-nonce-$startsCount',
    });
  }

  http.Response _token(Map<String, String> form) {
    switch (form['grant_type']) {
      case 'authorization_code':
        final verifier = form['code_verifier'] ?? '';
        final challenge = base64Url
            .encode(sha256.convert(ascii.encode(verifier)).bytes)
            .replaceAll('=', '');
        if (challenge != _challenge ||
            form['client_id'] != clientId ||
            form['redirect_uri'] != redirectUri) {
          return _json(400, {'error': 'invalid_grant'});
        }
        return _json(200, _tokens(1));
      case 'refresh_token':
        refreshes++;
        if (refreshError case final error?) return _json(400, {'error': error});
        return _json(200, _tokens(refreshes + 1));
    }
    return _json(400, {'error': 'unsupported_grant_type'});
  }

  JsonObject _tokens(int n) => {
    'access_token': 'access-$n',
    'token_type': 'Bearer',
    'expires_in': 300,
    'refresh_token': 'refresh-$n',
    'id_token': fakeJwt({
      'iss': issuer,
      'aud': clientId,
      'sub': 'user-1',
      'nonce': wrongNonce ?? _nonce,
    }),
    'scope': 'openid profile email offline_access',
  };

  static http.Response _json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  static http.Response _problem(
    int status,
    String code, {
    JsonObject? params,
  }) => http.Response(
    jsonEncode({
      'type': '$issuer/problems/$code',
      'title': 'Problem',
      'status': status,
      'detail': 'A sentence in English that the app never shows.',
      'code': code,
      'params': ?params,
    }),
    status,
    headers: {'content-type': 'application/problem+json'},
  );
}
