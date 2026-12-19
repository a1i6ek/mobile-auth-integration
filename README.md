# Avtotet mobile sign-in (Flutter)

The app signs people in on its own screens, through the identity server's **native sign-in API**
(`/api/v1/native`, docs: *Native sign-in* and *Mobile apps*). It keeps them signed in, renews in
the background, and signs out. It does nothing else, so it can be the start of any app.

## What it does

- **Sign-in, as the application's login flow allows.** The app reads the flow at every start
  (`POST /api/v1/native/start`), so a change in the panel reaches it without a release.
  - **The phone number first:** a code by Telegram or WhatsApp, the country picked from those
    the server allows, which also creates an account for a new number.
  - Email on request (*Use email instead*): an emailed code, which also creates an account for
    a new address, or a password, with *Forgot password?*.
  - Both codes start at one endpoint, `POST /api/v1/native/login/start`, with what was typed
    as `identifier`: the server reads an `@` as an address and anything else as a number, and
    its reading decides which code screen follows.
  - Social providers (`browser_url`): a Custom Tab on Android, `ASWebAuthenticationSession` on
    iOS. The browser comes back to `com.avtotet.store:/oauth2redirect` with the code.
  - **Telegram opens the Telegram app** (`lib/auth/social/telegram_app.dart`), as Telegram's Login
    SDK does, but carrying the server's `app_nonce`, which the SDK cannot:
    1. `oauth.telegram.org/crossapp` (with the bot ID, PKCE, the nonce and this app's App Link
       as the redirect) gives a `tg://` link, and the person confirms in Telegram.
    2. Telegram opens the App Link, which only this app receives: `assetlinks.json` at
       `app1724168484-login.tg.dev` names `com.avtotet.store` and its certificate.
    3. The app exchanges the code with its verifier and sends the ID token to
       `POST /api/v1/native/social/telegram`. The server checks Telegram's signature, the
       issuer, the bot ID as audience and the nonce.

    Without Telegram installed, or without its App Link in `config/auth.json`, it signs in in
    the browser. Each signing certificate (debug, Play app signing) is registered in
    @BotFather → Bot Settings → Login Widget.
  - *Create an account* with a password, when the flow and the application both allow
    registration. It has a terms box when the application sets terms or privacy URLs.
- **Answered on the way, on the app's screens:**
  - a second factor (an authenticator or a recovery code);
  - setting one up when the flow requires it, with the recovery codes shown once;
  - the organisation's terms; consent; a new password when the old one was temporary.
- **Checks before the code is spent:** the answer's `state` (this sign-in) and `iss` (this
  server), then PKCE (S256) at the token endpoint, then the ID token's `iss`, `aud` and `nonce`.
  Every sign-in has a new verifier, `state` and `nonce`, kept in memory only.
- **App attestation:** before each start the app asks for a challenge
  (`POST /api/v1/native/challenge`). If the application checks attestation, it has it vouched for:
  - Play Integrity on Android (classic request, the challenge as its nonce): `MainActivity.kt`;
  - App Attest on iOS, with a key attested once and asserted after: `AppDelegate.swift`.
- **Staying signed in:** tokens in the Android Keystore or iOS Keychain (`flutter_secure_storage`),
  never in backups.
  - The access token renews a minute before it expires, and when the app comes back to the
    foreground, one refresh at a time (refresh tokens rotate).
  - Offline or a server error keeps the session and retries (15 s, doubling to 5 min).
  - Only `invalid_grant` signs the person out: they signed out elsewhere, the account was blocked,
    or the refresh token expired.
- **Sign-out:** revokes the refresh token (`POST /oauth2/revoke`), which ends the session on the
  server, then forgets the tokens, even offline.
- **The account screen:** the phone number or the address the person signed in with, first; the
  profile from the server's `/oauth2/userinfo` (the ID token's until it answers); and the session (expiry, renewals,
  scopes). The access, refresh and ID tokens are hidden until tapped, and copyable.

## Run

```sh
flutter run                                              # config/auth.json: id.avtotet.com
flutter run --dart-define=AUTH_CONFIG=config/auth.dev.json  # this machine, on the phone over:
adb reverse tcp:5173 tcp:5173
```

The app keeps its own sign-in settings in **`config/auth.json`**: the identity server, its
client ID and redirect there, the scopes, and each provider's SDK settings (Google's clients,
Telegram's App Link). The server exports nothing for it; it answers what each sign-in offers.
The format is in [`config/FORMAT.md`](config/FORMAT.md). Both sides read it:

- **Dart** loads it at start (`lib/auth/config/auth_config.dart`) and refuses an issuer without
  https (except localhost in debug), a redirect that isn't a private-use scheme, or an App
  Link that isn't https.
- **The Android build** takes from it the redirect scheme for the browser's way back
  (`redirect_uri`) and the providers' App Links (`providers.*.android_app_link`) for the
  manifest (`android/app/build.gradle.kts`). The application ID is the build's own.

The file holds nothing secret: an app ships everything in it.

## Checks

```sh
flutter analyze && flutter test
# The whole flow against a server in development mode (every code is 000000):
LIVE_ISSUER=http://localhost:5173 LIVE_CLIENT_ID=<an app with native sign-in on> flutter test test/live_test.dart
```

## Code

The architecture, how to update the config and how to run against a local server are in
[`docs/AUTH.md`](docs/AUTH.md).

| Folder                  | What                                                                   |
| ----------------------- | ---------------------------------------------------------------------- |
| `lib/auth/config/`      | `AuthConfig`: the app's own `config/auth.json`, read once, checked     |
| `lib/auth/api/`         | Pure Dart: every native endpoint, the token endpoint, DTOs, failures   |
| `lib/auth/flow/`        | The sign-in state machine (`SignInController`), PKCE, the platform ports |
| `lib/auth/attestation/` | Play Integrity and App Attest, through the platform channel            |
| `lib/auth/social/`      | Google, Apple and Telegram SDKs, the system browser, passkeys          |
| `lib/auth/session/`     | Tokens in secure storage, single-flight refresh, the API client, userinfo |
| `lib/auth/ui/`          | Every sign-in screen, drawn from the server's options; en, ru, ky      |
| `lib/src/ui/home_screen.dart` | Signed in: profile, session, tokens                              |

## iOS

App Attest needs the **App Attest** capability: in Xcode, *Runner → Signing & Capabilities → +
App Attest* (it uses `ios/Runner/Runner.entitlements`). It runs only on a device, not the
simulator. Sign in with Apple and passkeys need their capabilities too (docs/AUTH.md).
