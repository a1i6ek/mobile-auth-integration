import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/auth/auth_service.dart';
import 'src/auth/native_api.dart';
import 'src/auth/oauth_client.dart';
import 'src/auth/telegram_app.dart';
import 'src/auth/token_store.dart';
import 'src/config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AppConfig.load();
  final oauth = OAuthClient(config);
  final auth = AuthService(authority: OAuthTokenAuthority(oauth), store: SecureTokenStore());
  final api = NativeApi(oauth);
  final telegramApp = config.socialApp('telegram');
  final telegram = telegramApp == null
      ? null
      : TelegramAppSignIn(clientId: telegramApp.appClientId, redirectUri: telegramApp.redirectUri);

  runApp(AuthScope(auth: auth, api: api, telegram: telegram, child: const AvtotetApp()));

  // Opens signed in from what the device kept, even offline; renews in the background while
  // the app is open, and at once when it comes back.
  AppLifecycleListener(onResume: auth.renewIfDue);
  unawaited(auth.restore());
}
