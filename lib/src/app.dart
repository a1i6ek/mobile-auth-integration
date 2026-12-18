import 'package:material_ui/material_ui.dart';

import '../auth/api/auth_failure.dart';
import '../auth/auth_module.dart';
import '../auth/session/auth_repository.dart';
import '../auth/ui/auth_text.dart';
import '../auth/ui/sign_in_screen.dart';
import 'ui/home_screen.dart';

/// The auth module for the screens; rebuilds them when the session changes.
class AuthScope extends InheritedNotifier<AuthRepository> {
  AuthScope({super.key, required this.module, required super.child})
    : super(notifier: module.repository);

  final AuthModule module;

  AuthRepository get auth => notifier!;

  static AuthScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()!;
}

class AvtotetApp extends StatelessWidget {
  const AvtotetApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF2962FF),
        brightness: brightness,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
    return MaterialApp(
      title: 'Avtotet',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      supportedLocales: AuthText.supported,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const _AuthGate(),
    );
  }
}

/// Signed in or not decides the whole app.
class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final scope = AuthScope.of(context);
    final auth = scope.auth;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (auth.status) {
        AuthStatus.starting => const Scaffold(
          key: ValueKey('starting'),
          body: Center(child: CircularProgressIndicator()),
        ),
        AuthStatus.signedOut => SignInScreen(
          key: const ValueKey('signedOut'),
          createController: scope.module.newSignIn,
          notice: auth.sessionEnded
              ? AuthText.of(context).failure(const InvalidGrant())
              : null,
        ),
        AuthStatus.signedIn => const HomeScreen(key: ValueKey('signedIn')),
      },
    );
  }
}
