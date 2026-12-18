import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'auth/auth_module.dart';
import 'auth/config/auth_config.dart';
import 'src/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final module = AuthModule(await AuthConfig.load());

  runApp(AuthScope(module: module, child: const AvtotetApp()));

  // Opens signed in from what the device kept, offline too; renews in the background while
  // the app is open, and at once when it comes back.
  AppLifecycleListener(onResume: module.repository.renewIfDue);
  unawaited(module.repository.restore());
}
