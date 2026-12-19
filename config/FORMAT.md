# config/auth.json

The app's own sign-in settings. They belong to this project, as in any app with sign-in screens
of its own: the identity server exports nothing for it. Everything here is public (an app ships
it); no secret ever goes in.

What a sign-in offers is **not** configured here: every sign-in starts with
`POST /api/v1/native/start`, and the server answers the flow's steps and its providers.

It is read in three places:

- **Dart**, as an asset, at start (`lib/auth/config/auth_config.dart`);
- **the iOS build**, through `ios/Flutter/Auth.xcconfig`, which `tool/sync_ios_config.dart`
  writes from it (the issuer's host for passkeys, Google's iOS client, the App Link host);
- **the Android build**, which takes the redirect scheme and the App Links from it
  (`android/app/build.gradle.kts`).

`--dart-define=AUTH_CONFIG=config/auth.dev.json` picks another file, for a server on this
machine.

```json
{
  "issuer": "https://id.example.com",
  "client_id": "0b588543bd425ce62930f3b3005e4c38",
  "redirect_uri": "com.example.shop:/oauth2redirect",
  "scopes": ["openid", "profile", "phone", "email", "offline_access"],
  "android": { "play_cloud_project_number": "" },
  "api": { "resource": "https://api.example.com", "url": "https://api.example.com" },
  "providers": {
    "google": {
      "client_id": "1234-web.apps.googleusercontent.com",
      "ios_client_id": "1234-ios.apps.googleusercontent.com"
    },
    "telegram": {
      "client_id": "7491884325",
      "android_app_link": "https://app123-login.tg.dev/tglogin",
      "ios_app_link": ""
    }
  }
}
```

| Field                               | What, and where it comes from                                                                     |
| ----------------------------------- | ------------------------------------------------------------------------------------------------- |
| `issuer`                            | The identity server, exactly as its `iss`; https (plain http only to localhost, in debug builds)  |
| `client_id`                         | The app's client ID: admin panel → Applications → the app                                         |
| `redirect_uri`                      | One of its Redirect URIs, with the app's own scheme; a sign-in in the browser comes back to it   |
| `scopes`                            | What sign-in asks for: the application's allowed scopes, or fewer                                 |
| `android.play_cloud_project_number` | Play Integrity's Google Cloud project, for builds Play did not install; may be empty             |
| `api.resource`                      | The app's API as registered at the identity server (APIs → Identifier): the access token's `aud`; optional |
| `api.url`                           | Where the API is called; the access token is sent only there and to the issuer (`AuthModule.apiClient`) |
| `providers`                         | Each provider's SDK settings, keyed by the provider's slug on the server (Social in the panel)    |
| `….client_id`                       | The provider's web client (Google: the SDK's `serverClientId`; Telegram: the bot ID)              |
| `….ios_client_id`                   | Google's iOS OAuth client, which iOS signs in as                                                  |
| `….android_app_link`, `ios_app_link` | Where the provider's app sends the sign-in back (Telegram: @BotFather → Login Widget); https     |

With an API, ask for its scopes too (the store API's `store.read` and `store.write`), and allow
the application to call it in the admin panel (the API → Applications), or the start is refused
with `invalid_target`.

A provider the server offers but this file has nothing for signs in through the browser
(Google, which signs in only in its own sheet on a phone, says what is missing instead).

**On the server**, for a provider's SDK to sign in from the app, its own clients are listed on
the provider: admin panel → Social → the provider → **App client IDs** (Google's iOS and Android
OAuth clients, Apple's bundle IDs). The server takes an ID token only for the provider's web
client or one of these.
