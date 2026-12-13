# Mobile auth config (`id-mobile-config`, version 1)

The file the identity server's admin panel exports for a mobile application
(**Applications → the app → Export config.json**). Its Flutter app reads it in two places:

- **Dart**, as an asset, at start (`lib/src/config.dart`);
- **the Android build**, which takes the application ID, the redirect scheme and the App Link
  hosts from it (`android/app/build.gradle.kts`).

Drop the exported file in as `config/auth.json`, unchanged.

**The app's own file, `config/provider_apps.json`,** holds where each provider's app sends
this app's builds back. The server keeps none of these (they are issued per app, e.g. by
@BotFather → Login Widget for Telegram), so the export leaves `android_redirect_uri` and
`ios_redirect_uri` empty and a new export never overwrites them:

```json
{ "telegram": { "android_redirect_uri": "https://app123-login.tg.dev/tglogin", "ios_redirect_uri": "" } }
```

It applies only to providers the export lists; a value in the export wins. Each must be https.
 A second file is chosen with
`--dart-define=AUTH_CONFIG=config/auth.dev.json`. Every value is public: an app ships it, so
the export holds no secrets, no Play Integrity keys, and no provider secrets.

```json
{
  "format": "id-mobile-config",
  "version": 1,
  "issuer": "https://id.example.com",
  "application": {
    "client_id": "…",
    "name": "Shop",
    "redirect_uri": "com.example.shop:/oauth2redirect",
    "scopes": ["openid", "profile", "email", "phone", "offline_access"],
    "native_sign_in": true
  },
  "android": { "package": "com.example.shop", "play_cloud_project_number": "" },
  "ios": { "bundle_id": "com.example.shop", "team_id": "ABCDE12345" },
  "social": [
    {
      "slug": "telegram",
      "kind": "telegram",
      "name": "Telegram",
      "app_client_id": "7491884325",
      "android_redirect_uri": "https://app123-login.tg.dev/tglogin",
      "ios_redirect_uri": ""
    }
  ]
}
```

| Field                                 | What                                                                                       |
| ------------------------------------- | ------------------------------------------------------------------------------------------ |
| `format`, `version`                   | Always `id-mobile-config` and `1`; the app refuses anything else                           |
| `issuer`                              | The identity server, exactly as its `iss`; https (http only to localhost, in debug builds) |
| `application.client_id`               | The mobile application's client ID (a public client, PKCE)                                  |
| `application.name`                    | Its name, for display                                                                      |
| `application.redirect_uri`            | One of its registered redirect URIs, a private-use scheme; social sign-in comes back to it |
| `application.scopes`                  | What sign-in asks for: the application's allowed scopes                                    |
| `application.native_sign_in`          | Whether the app may sign in on its own screens (`native_sign_in` in the panel)             |
| `android.package`                     | The Android application ID, as listed under the app's Android apps                         |
| `android.play_cloud_project_number`   | Play Integrity's Google Cloud project, for builds not installed from Play; may be empty    |
| `ios.bundle_id`, `ios.team_id`        | From the app's iOS app IDs (`TEAMID.bundle.id`); may be empty                              |
| `social[]`                            | The social providers the application's flow offers, with what an app needs for each        |
| `social[].slug`, `kind`, `name`       | As the server's providers have them (`/api/v1/native/start` lists the same)                |
| `social[].app_client_id`              | The provider's client ID its app SDK or app flow uses (Telegram: the bot ID); may be empty |
| `social[].android_redirect_uri`       | Empty in an export; the app's `provider_apps.json` supplies it                             |
| `social[].ios_redirect_uri`           | Empty in an export; the same, for iOS                                                      |

What the server says at each sign-in still decides what is offered: the flow's steps and its
providers come from `POST /api/v1/native/start`. A provider in `social` but not in the flow is
not shown; one in the flow but without app settings here signs in in the browser.
