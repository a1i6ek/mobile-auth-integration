import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../flow/sign_in_controller.dart';
import '../flow/sign_in_state.dart';
import 'auth_text.dart';
import 'code_view.dart';
import 'credential_views.dart';
import 'method_chooser.dart';
import 'second_factor_views.dart';
import 'step_views.dart';

/// The whole sign-in: one controller for its life, one view per state.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.createController, this.notice});

  final SignInController Function() createController;

  /// Why the person is here (their session ended), shown above the first screen.
  final String? notice;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  late final SignInController _controller = widget.createController()..start();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final c = _controller;
      final state = c.state;
      final canGoBack = switch (state) {
        PasswordEntry() ||
        RegisterEntry() ||
        ForgotPassword() ||
        EmailCodeEntry() ||
        PhoneCodeEntry() => !c.busy,
        _ => false,
      };
      return PopScope(
        canPop: !canGoBack,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && canGoBack) c.back();
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              c.menu?.application.name ?? AuthText.of(context).signIn,
            ),
            leading: canGoBack ? BackButton(onPressed: c.back) : null,
            automaticallyImplyLeading: false,
          ),
          body: SafeArea(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: KeyedSubtree(
                key: ValueKey(state.runtimeType),
                child: _view(c, state),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _view(SignInController c, SignInState state) => switch (state) {
    SignInLoading() ||
    PasskeyPending() ||
    SignedIn() => const Center(child: CircularProgressIndicator()),
    ChooseMethod(:final menu) => MethodChooser(
      controller: c,
      menu: menu,
      notice: widget.notice,
    ),
    PasswordEntry(:final email) => PasswordView(controller: c, email: email),
    RegisterEntry() => RegisterView(controller: c),
    ForgotPassword(:final sent) => ForgotPasswordView(
      controller: c,
      sent: sent,
    ),
    EmailCodeEntry(:final challenge) ||
    PhoneCodeEntry(:final challenge) => CodeView(
      key: ValueKey(challenge.handle),
      controller: c,
      challenge: challenge,
    ),
    SecondFactorEntry(:final options) => SecondFactorView(
      controller: c,
      options: options,
    ),
    EnrolAuthenticator(:final setup) => EnrolView(controller: c, setup: setup),
    RecoveryCodesShown(:final codes) => RecoveryCodesView(
      controller: c,
      codes: codes,
    ),
    AgreementsStep(:final termsUrl, :final privacyUrl) => AgreementsView(
      controller: c,
      termsUrl: termsUrl,
      privacyUrl: privacyUrl,
    ),
    ConsentStep(:final application, :final scopes) => ConsentView(
      controller: c,
      application: application,
      scopes: scopes,
    ),
    PasswordChange() => PasswordChangeView(controller: c),
    SignInRefused() => OutcomeView(
      title: AuthText.of(context).refusedTitle,
      body: AuthText.of(context).refusedBody,
      onRetry: c.start,
    ),
    SignInFailed(:final failure) => OutcomeView(
      title: AuthText.of(context).failedTitle,
      body: AuthText.of(context).failure(failure),
      onRetry: c.start,
    ),
  };
}

/// A screen's frame: a scrolling column, the last refusal above the actions.
class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.controller,
    required this.children,
    this.title,
    this.subtitle,
  });

  final SignInController controller;
  final String? title;

  /// A line under the title: whom the sign-in is for.
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final error = controller.error;
    final message = error == null ? '' : AuthText.of(context).failure(error);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title case final title?) ...[
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (subtitle case final subtitle? when subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                ],
                if (message.isNotEmpty) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      key: const Key('auth-error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The primary action, with a spinner while a call is under way.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    child: busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label),
  );
}

/// Terms and privacy pages open in the browser, never in the app.
Future<void> openLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !const {'https', 'http'}.contains(uri.scheme)) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
