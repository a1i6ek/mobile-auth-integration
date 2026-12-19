# Sign-in in this app

The app signs people in on its own screens through the identity server's native sign-in API
(`/api/v1/native/*`, ADR 0027), and keeps them signed in with the refresh token. The server's
docs are the reference: *Native sign-in* and *Mobile apps* (`web/docs/src/content/en/`).

**The app never decides which ways in exist.** Every sign-in starts with
`POST /api/v1/native/start`, and the screens draw only what its answer offers: the flow's
`login.steps`, `allow_*`, phone channels and countries, and `providers[]` in the server's order.
A change in the admin panel reaches the app at its next sign-in, without a release. The answer
is never cached.

## Layers

```
lib/auth/
  config/       AuthConfig: the app's own config/auth.json, read once at start
  api/          pure Dart, no Flutter: Transport (one http.Client, 15 s timeouts, failures
                as AuthFailure), NativeAuthApi (every /native endpoint), OAuthApi (token,
                refresh, revoke), DTOs field for field as internal/http/native/*.go
  flow/         SignInController (a ChangeNotifier state machine), SignInState (sealed),
                Pkce/SignInSecrets, and ports: Attestor, ProviderSdk, BrowserAuth,
                PasskeyPlatform, TokenSink
  attestation/  PlatformAttestor: App Attest (AppDelegate.swift), Play Integrity (MainActivity.kt)
  social/       GoogleSdk, AppleSdk, TelegramSdk (telegram_app.dart), SystemBrowserAuth,
                PlatformPasskeys
  session/      AuthRepository (Stream<AuthStatus>, single-flight refresh), SecureTokenStore,
                AuthHttpClient (Bearer, one refresh and one retry on 401)
  ui/           one view per state; AuthText (en, ru, ky)
  auth_module.dart  builds all of it from AuthConfig
```

`api` ← `flow` ← `ui`: widgets call the controller, never HTTP. The engine runs in tests with
fakes for every port and a fake server (`test/support/`).

## A sign-in, step by step

1. **Challenge.** `POST /native/challenge`. With `attestation` `monitor` or `required`, the
   platform attests it (App Attest: attest a key the first time and keep its ID in the
   Keychain, assert after; Play Integrity: a classic request with the challenge as nonce).
   A device that cannot attest goes on without in `monitor`, and stops with *attestation
   failed* in `required`. An App Attest key the server refuses is replaced once.
2. **Start.** A new PKCE pair (32 random bytes, S256), `state` and `nonce`, in memory only.
   `POST /native/start`; the screen shows `ChooseMethod` from the answer.
3. **Ways in** (each only where offered):
   - address → emailed code where `email_code` is a step, else the password;
     "use my password instead" when both are;
   - phone (`phone_code` and at least one channel): a country from `phone_countries`
     (`phone_default_country` first), one button per channel in the server's order;
   - passkey, where the flow has `totp` (the server offers passkey sign-in with it);
   - each provider: its SDK where `app_tokens` is true and the app has one for the kind,
     with `app_nonce` passed **as it is** (the server compares it unhashed), then
     `POST /native/social/:slug`; else, if the SDK cannot be used, or the kind is unknown,
     `browser_url` in ASWebAuthenticationSession / a Custom Tab, back at the redirect URI;
     **Google on a phone signs in only with the system's account picker:** never the
     browser. If the picker can't be used (no client ID, an unregistered signing
     certificate), the app shows an error;
   - "Create an account" when `login.allow_registration`, `application.allow_registration`
     and the password step are all there; "Forgot password?" with `allow_password_reset`.
4. **Every answer goes through `handleStep`:**

   | `status`                   | The app                                                         |
   | -------------------------- | --------------------------------------------------------------- |
   | `authorized`               | checks `state` and `iss`, shows `recovery_codes` once if any,   |
   |                            | exchanges the code with the verifier, checks the ID token's     |
   |                            | `iss`, `aud` and `nonce`, keeps the tokens, forgets the secrets |
   | `second_factor`            | loads the options: a code, a recovery code or a passkey; or,    |
   |                            | with `enrol`, sets up an authenticator                          |
   | `agreements` / `consent`   | its own screen; Yes or No goes back to the server               |
   | `password_change_required` | a new password with the reset token, then a new sign-in         |
   | `refused`                  | stops                                                           |
   | anything else              | stops; never guesses                                            |

5. **Expiry.** A request about to expire (30 s margin) is replaced before it is sent; one the
   server says expired is replaced and the call made again. A code's or second factor's sign-in
   that expired goes back to the first screen with what was typed.

## Tokens

- The refresh and ID tokens are in the Keychain (`first_unlock_this_device`) or the Android
  Keystore; the access token only in memory. A restored session refreshes before its first call.
- One refresh at a time for the whole app; the new refresh token is saved before the new access
  token is used. `invalid_grant` wipes the tokens and shows the sign-in.
- `AuthModule.apiClient()` is the `http.Client` for this app's own APIs.
- Sign-out revokes the refresh token, then wipes the device, even offline.

## The server's endpoints

Every sign-in, token and profile goes through the one identity server:

| What                              | Endpoint                                                      |
| --------------------------------- | ------------------------------------------------------------- |
| What a sign-in offers, each step  | `POST /api/v1/native/start`, then `/api/v1/native/*`          |
| A code to a number or an address  | `POST /api/v1/native/login/start`: the server reads which     |
| The code for tokens (PKCE)        | `POST /oauth2/token` (`authorization_code`)                   |
| Staying signed in                 | `POST /oauth2/token` (`refresh_token`, rotated on every use)  |
| The profile as the server has it  | `GET /oauth2/userinfo`, with the access token                 |
| Signing out                       | `POST /oauth2/revoke`: ends the session on the server         |
| A forgotten password              | `POST /api/v1/auth/reset-password`                            |

## Changing `config/auth.json`

The app keeps its own settings (`config/FORMAT.md`): the issuer, its client ID and redirect, the
scopes, and each provider's SDK settings (Google's clients, Telegram's App Link).

1. Edit `config/auth.json`.
2. `dart run tool/sync_ios_config.dart`: writes `ios/Flutter/Auth.xcconfig` (the issuer's host
   for passkeys, Google's iOS client, the App Link host). `flutter test` fails until it is run.
3. `flutter test`.

Nothing else in the app names a host, a client ID or a provider.

## Platform setup

| What              | iOS                                                                   | Android                                    |
| ----------------- | --------------------------------------------------------------------- | ------------------------------------------ |
| App attestation   | App Attest capability (entitlement is there)                          | Play Integrity in the Play Console         |
| Google            | an iOS OAuth client as `ios_client_id`, then the sync tool; listed on the provider's App client IDs | an Android OAuth client (package + signing SHA-1) in the web client's Google Cloud project, listed on the provider's App client IDs |
| Apple             | *Sign in with Apple* capability on the App ID; the server takes the bundle ID from the app's iOS app IDs | the browser (no SDK)          |
| Passkeys          | Associated Domains: `webcredentials:` the issuer (entitlement there)  | the server's `assetlinks.json` lists the app |
| Telegram          | its iOS App Link as `ios_app_link`                                    | its Android App Link as `android_app_link`, and each signing certificate in @BotFather |

Without one of these, that way in still works through the browser, except passkeys.

## Against a local server

On the server, `MODE=dev` in `.env.local` makes every emailed and phone code `000000` and sends
none (`make dev`). In the panel, make a **native** application, turn on **Native sign-in**, add
`com.avtotet.store:/oauth2redirect` as a redirect URI, put its client ID in `config/auth.dev.json`, then:

```sh
adb reverse tcp:5173 tcp:5173                                # Android, over USB
flutter run --dart-define=AUTH_CONFIG=config/auth.dev.json
LIVE_ISSUER=http://localhost:5173 LIVE_CLIENT_ID=<its client_id> flutter test test/live_test.dart
```

Plain `http` is accepted only for localhost and only in a debug build.

## Checks

`flutter analyze` (no issues) and `flutter test`: PKCE (RFC 7636's vector), the DTOs against the
docs' examples, every failure code, every `status`, `state`/`iss`/`nonce` refusals, the
single-flight refresh, `invalid_grant`, the chooser drawing only what it is given, and the
full flows against `test/support/fake_id_server.dart`.
