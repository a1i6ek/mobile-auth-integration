import 'package:store/auth/api/auth_failure.dart';
import 'package:store/auth/api/json.dart';
import 'package:store/auth/api/models.dart';
import 'package:store/auth/api/native_auth_api.dart';
import 'package:store/auth/api/oauth_api.dart';
import 'package:store/auth/api/transport.dart';
import 'package:store/auth/flow/ports.dart';
import 'package:store/auth/flow/sign_in_controller.dart';

import 'fake_id_server.dart';

class FakeAttestor implements Attestor {
  bool canAttest = true;
  String? keyId;
  int forgotten = 0;

  @override
  Future<AttestationProof?> attest(String challenge) async {
    if (!canAttest) return null;
    if (keyId == null) {
      keyId = 'key-1';
      return AttestationProof(
        challenge: challenge,
        appleKeyId: keyId!,
        appleAttestation: 'attestation',
      );
    }
    return AttestationProof(
      challenge: challenge,
      appleKeyId: keyId!,
      appleAssertion: 'assertion',
    );
  }

  @override
  Future<void> forgetKey() async {
    forgotten++;
    keyId = null;
  }
}

class FakeBrowser implements BrowserAuth {
  FakeBrowser(this.answer);

  /// The URL the browser comes back to, given the one it opened.
  Uri Function(Uri opened) answer;
  final opened = <Uri>[];

  @override
  Future<Uri> open(Uri url, {required String callbackScheme}) async {
    opened.add(url);
    return answer(url);
  }
}

/// A provider SDK that hands back a token naming the nonce it was given.
class FakeSdk implements ProviderSdk {
  FakeSdk(
    this.kind, {
    this.unavailable = false,
    this.cancel = false,
    this.fallsBackToBrowser = true,
  });

  @override
  final bool fallsBackToBrowser;

  final ProviderKind kind;
  bool unavailable;
  bool cancel;
  final nonces = <String>[];

  @override
  bool supports(ProviderOption provider) => provider.knownKind == kind;

  @override
  Future<ProviderToken> signIn(
    ProviderOption provider, {
    required String nonce,
  }) async {
    nonces.add(nonce);
    if (cancel) throw const Cancelled();
    if (unavailable) throw const ProviderUnavailable('not installed');
    return ProviderToken(idToken: '${provider.slug}-token-for-$nonce');
  }
}

class FakePasskeys implements PasskeyPlatform {
  final requests = <JsonObject>[];

  @override
  Future<JsonObject> get(JsonObject options) async {
    requests.add(options);
    return {
      'id': 'cred',
      'rawId': 'cred',
      'type': 'public-key',
      'response': {
        'clientDataJSON': 'e30',
        'authenticatorData': 'AA',
        'signature': 'AA',
      },
    };
  }
}

class RecordingSink implements TokenSink {
  final tokens = <TokenResponse>[];
  final via = <SignedInWith>[];

  @override
  Future<void> signedIn(
    TokenResponse tokens, {
    SignedInWith via = SignedInWith.other,
  }) async {
    this.tokens.add(tokens);
    this.via.add(via);
  }
}

class Harness {
  Harness({
    FakeIdServer? server,
    DateTime Function()? clock,
    this._sdks = const [],
    FakeBrowser? browser,
    this.resource = '',
  }) : server = server ?? FakeIdServer(clock: clock),
       browser =
           browser ??
           FakeBrowser((_) => Uri.parse('$redirectUri?error=access_denied')),
       _clock = clock;

  final FakeIdServer server;
  final FakeBrowser browser;
  final String resource;
  final attestor = FakeAttestor();
  final passkeys = FakePasskeys();
  final sink = RecordingSink();
  final DateTime Function()? _clock;
  final List<ProviderSdk> _sdks;

  late final transport = Transport(
    issuer: Uri.parse(issuer),
    client: server.client,
  );
  late final controller = SignInController(
    api: NativeAuthApi(transport),
    oauth: OAuthApi(transport, clientId: clientId, redirectUri: redirectUri),
    issuer: issuer,
    clientId: clientId,
    redirectUri: redirectUri,
    scope: 'openid profile email offline_access',
    resource: resource,
    sink: sink,
    attestor: attestor,
    browser: browser,
    providerSdks: _sdks,
    passkeys: passkeys,
    clock: _clock,
  );
}
