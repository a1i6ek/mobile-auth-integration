import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../flow/sign_in_controller.dart';
import 'auth_text.dart';
import 'sign_in_screen.dart';

class AgreementsView extends StatelessWidget {
  const AgreementsView({
    super.key,
    required this.controller,
    required this.termsUrl,
    required this.privacyUrl,
  });

  final SignInController controller;
  final String termsUrl;
  final String privacyUrl;

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = controller;
    return AuthPage(
      controller: c,
      title: t.agreementsTitle,
      children: [
        Text(t.agreementsBody),
        const SizedBox(height: 8),
        if (termsUrl.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.description_outlined),
            title: Text(t.terms),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openLink(termsUrl),
          ),
        if (privacyUrl.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(t.privacy),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openLink(privacyUrl),
          ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('agreements-yes'),
          label: t.accept,
          busy: c.busy,
          onPressed: () => c.answerAgreements(yes: true),
        ),
        TextButton(
          key: const Key('agreements-no'),
          onPressed: c.busy ? null : () => c.answerAgreements(yes: false),
          child: Text(t.decline),
        ),
      ],
    );
  }
}

class ConsentView extends StatelessWidget {
  const ConsentView({
    super.key,
    required this.controller,
    required this.application,
    required this.scopes,
  });

  final SignInController controller;
  final PublicApplication application;
  final List<RequestedScope> scopes;

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = controller;
    return AuthPage(
      controller: c,
      title: t.consentTitle(application.name),
      children: [
        for (final scope in scopes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.check_circle_outline),
            title: Text(
              scope.description.isEmpty ? scope.name : scope.description,
            ),
            subtitle: scope.api.isEmpty ? null : Text(scope.api),
          ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('consent-yes'),
          label: t.allow,
          busy: c.busy,
          onPressed: () => c.answerConsent(yes: true),
        ),
        TextButton(
          key: const Key('consent-no'),
          onPressed: c.busy ? null : () => c.answerConsent(yes: false),
          child: Text(t.deny),
        ),
      ],
    );
  }
}

/// The end of a sign-in without one: refused, or impossible. Only starting again goes on.
class OutcomeView extends StatelessWidget {
  const OutcomeView({
    super.key,
    required this.title,
    required this.body,
    required this.onRetry,
  });

  final String title;
  final String body;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            body,
            key: const Key('outcome-body'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('try-again'),
            onPressed: onRetry,
            child: Text(AuthText.of(context).tryAgain),
          ),
        ],
      ),
    ),
  );
}
