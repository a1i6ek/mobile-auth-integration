import 'package:material_ui/material_ui.dart';

import 'auth/auth_service.dart';
import 'auth/native_api.dart';
import 'auth/telegram_app.dart';
import 'ui/home_screen.dart';
import 'ui/sign_in_screen.dart';

/// The services the screens use.
class AuthScope extends InheritedNotifier<AuthService> {
  const AuthScope({
    super.key,
    required AuthService auth,
    required this.api,
    this.telegram,
    required super.child,
  }) : super(notifier: auth);

  final NativeApi api;

  /// Telegram in the Telegram app, when configured.
  final TelegramAppSignIn? telegram;

  AuthService get auth => notifier!;

  static AuthScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()!;

  /// For actions (and initState): the services, without rebuilding when they change.
  static AuthScope read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AuthScope>()!;
}

class AvtotetApp extends StatelessWidget {
  const AvtotetApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2962FF), brightness: brightness),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    );
    return MaterialApp(
      title: 'Avtotet',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: const _AuthGate(),
    );
  }
}

/// Signed in or not decides the whole app: the sign-in screens, or the account.
class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context).auth;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (auth.status) {
        AuthStatus.starting => const Scaffold(
          key: ValueKey('starting'),
          body: Center(child: CircularProgressIndicator()),
        ),
        AuthStatus.signedOut => SignInScreen(
          key: const ValueKey('signedOut'),
          notice: auth.message,
        ),
        AuthStatus.signedIn => const HomeScreen(key: ValueKey('signedIn')),
      },
    );
  }
}
