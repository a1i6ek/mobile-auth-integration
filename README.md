# Avtotet mobile sign-in (Flutter)

The app signs people in on its own screens, through the identity server's **native sign-in API**
(`/api/v1/native`, docs: *Native sign-in* and *Mobile apps*). It keeps them signed in, renews in
the background, and signs out. It does nothing else, so it can be the start of any app.

## What it does

- **Sign-in, as the application's login flow allows.** The app reads the flow at every start
  (`POST /api/v1/native/start`), so a change in the panel reaches it without a release.
  - An emailed code, which also creates an account for a new address.
  - A password, with *Forgot password?*.
  - A phone code by Telegram or WhatsApp, with *Send by … instead*.
  - Social providers (`browser_url`): a Custom Tab on Android, `ASWebAuthenticationSession` on
    iOS. The browser comes back to `com.avtotet.store:/oauth2redirect` with the code.
  - **Telegram opens the Telegram app** (`lib/src/auth/telegram_app.dart`), as Telegram's Login
    SDK does, but carrying the server's `app_nonce`, which the SDK cannot:
    1. `oauth.telegram.org/crossapp` (with the bot ID, PKCE, the nonce and this app's App Link
       as the redirect) gives a `tg://` link, and the person confirms in Telegram.
    2. Telegram opens the App Link, which only this app receives: `assetlinks.json` at
       `app1724168484-login.tg.dev` names `com.avtotet.store` and its certificate.
    3. The app exchanges the code with its verifier and sends the ID token to
       `POST /api/v1/native/social/telegram`. The server checks Telegram's signature, the
       issuer, the bot ID as audience and the nonce.

    Without Telegram installed, without Telegram in the export's `social`, or without its link
    in `config/provider_apps.json`, it signs in in the browser. Each signing certificate (debug, Play app signing) is registered in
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
- **The account screen:** the profile from the ID token, and the session (expiry, renewals,
  scopes). The access, refresh and ID tokens are hidden until tapped, and copyable.

## Run

```sh
flutter run                                              # config/auth.json: id.avtotet.com
flutter run --dart-define=AUTH_CONFIG=config/auth.dev.json  # this machine, on the phone over:
adb reverse tcp:5173 tcp:5173
```

Everything about the identity server and this app's registration is in **`config/auth.json`**,
the file the admin panel exports (Applications → the app → Export config.json). Replace it
with a new export whenever the app's settings change. Where each provider's app sends this
app back (Telegram's App Link from @BotFather) is the app's own, in
`config/provider_apps.json`: the server keeps none, and an export never touches it. Its format
is in [`config/FORMAT.md`](config/FORMAT.md). Both sides read it:

- **Dart** loads it at start (`lib/src/config.dart`) and refuses another format or version, an
  issuer without https (except localhost in debug), or a redirect that isn't a private-use
  scheme.
- **The Android build** takes from it the application ID (`android.package`), the redirect
  scheme for the browser's way back (`application.redirect_uri`), and the provider's App Link
  (`social[].android_redirect_uri`) for the manifest (`android/app/build.gradle.kts`).

The file holds nothing secret: an app ships everything in it.

## Checks

```sh
flutter analyze && flutter test
# The whole flow against a server in development mode (every code is 000000):
LIVE_ISSUER=http://localhost:5173 LIVE_CLIENT_ID=<an app with native sign-in on> flutter test test/live_test.dart
```

## Code

| File                             | What                                                        |
| -------------------------------- | ----------------------------------------------------------- |
| `lib/src/auth/native_api.dart`   | The native sign-in API: start, every way in, every status   |
| `lib/src/auth/oauth_client.dart` | Discovery, code exchange with ID token checks, refresh, revoke |
| `lib/src/auth/attestation.dart`  | Play Integrity and App Attest, through the platform channel |
| `lib/src/auth/auth_service.dart` | The session: restore, background renewal, sign-out          |
| `lib/src/ui/sign_in_screen.dart` | Every sign-in screen, drawn from the flow                   |
| `lib/src/ui/home_screen.dart`    | Signed in: profile, session, tokens                         |

## iOS

App Attest needs the **App Attest** capability: in Xcode, *Runner → Signing & Capabilities → +
App Attest* (it uses `ios/Runner/Runner.entitlements`). It runs only on a device, not the
simulator. The iOS side is written but has not been built on this machine.
