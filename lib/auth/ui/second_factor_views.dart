import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../flow/sign_in_controller.dart';
import 'auth_text.dart';
import 'sign_in_screen.dart';

/// A second factor, from what the person has: an authenticator's code, a recovery code, or a
/// passkey.
class SecondFactorView extends StatefulWidget {
  const SecondFactorView({
    super.key,
    required this.controller,
    required this.options,
  });

  final SignInController controller;
  final SecondFactorOptions options;

  @override
  State<SecondFactorView> createState() => _SecondFactorViewState();
}

class _SecondFactorViewState extends State<SecondFactorView> {
  final _code = TextEditingController();
  late bool _recovery = !widget.options.offers(SecondFactorMethod.totp);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (_code.text.trim().isNotEmpty) {
      widget.controller.submitSecondFactor(_code.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = widget.controller;
    final options = widget.options;
    final totp = options.offers(SecondFactorMethod.totp);
    final recovery = options.offers(SecondFactorMethod.recoveryCode);
    final passkey =
        options.offers(SecondFactorMethod.passkey) && options.passkey != null;
    final codeField = (totp && !_recovery) || (recovery && _recovery);
    return AuthPage(
      controller: c,
      title: t.secondFactorTitle,
      children: [
        if (codeField) ...[
          TextField(
            key: const Key('second-factor-code'),
            controller: _code,
            enabled: !c.busy,
            autofocus: true,
            keyboardType: _recovery ? TextInputType.text : TextInputType.number,
            autofillHints: _recovery ? null : const [AutofillHints.oneTimeCode],
            autocorrect: false,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: _recovery ? t.recoveryCode : t.authenticatorCode,
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(label: t.verify, busy: c.busy, onPressed: _submit),
        ],
        if (passkey)
          OutlinedButton.icon(
            key: const Key('second-factor-passkey'),
            onPressed: c.busy ? null : c.secondFactorWithPasskey,
            icon: const Icon(Icons.key),
            label: Text(t.usePasskey),
          ),
        if (totp && recovery)
          TextButton(
            onPressed: c.busy
                ? null
                : () => setState(() => _recovery = !_recovery),
            child: Text(_recovery ? t.useAuthenticator : t.useRecoveryCode),
          ),
        TextButton(
          onPressed: c.busy ? null : c.leaveSecondFactor,
          child: Text(t.notNow),
        ),
      ],
    );
  }
}

/// Setting an authenticator up while signing in, where the flow requires a second factor.
class EnrolView extends StatefulWidget {
  const EnrolView({super.key, required this.controller, required this.setup});

  final SignInController controller;
  final AuthenticatorSetup setup;

  @override
  State<EnrolView> createState() => _EnrolViewState();
}

class _EnrolViewState extends State<EnrolView> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (_code.text.trim().isNotEmpty) {
      widget.controller.confirmAuthenticator(_code.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = widget.controller;
    final setup = widget.setup;
    final uri = Uri.tryParse(setup.uri);
    return AuthPage(
      controller: c,
      title: t.enrolTitle,
      children: [
        Text(t.enrolBody),
        const SizedBox(height: 16),
        if (uri != null && uri.scheme == 'otpauth')
          OutlinedButton(
            key: const Key('open-authenticator'),
            onPressed: () =>
                launchUrl(uri, mode: LaunchMode.externalApplication),
            child: Text(t.openAuthenticator),
          ),
        const SizedBox(height: 8),
        Text(t.secret, style: Theme.of(context).textTheme.labelMedium),
        Row(
          children: [
            Expanded(
              child: SelectableText(
                setup.secret,
                key: const Key('authenticator-secret'),
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ),
            IconButton(
              tooltip: t.copy,
              icon: const Icon(Icons.copy),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: setup.secret)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('enrol-code'),
          controller: _code,
          enabled: !c.busy,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: t.authenticatorCode),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('enrol-submit'),
          label: t.verify,
          busy: c.busy,
          onPressed: _submit,
        ),
        TextButton(
          onPressed: c.busy ? null : c.leaveSecondFactor,
          child: Text(t.notNow),
        ),
      ],
    );
  }
}

/// Recovery codes, once: the sign-in finishes only when the person says they have them.
class RecoveryCodesView extends StatelessWidget {
  const RecoveryCodesView({
    super.key,
    required this.controller,
    required this.codes,
  });

  final SignInController controller;
  final List<String> codes;

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    return AuthPage(
      controller: controller,
      title: t.recoveryTitle,
      children: [
        Text(t.recoveryBody),
        const SizedBox(height: 16),
        SelectableText(
          codes.join('\n'),
          key: const Key('recovery-codes'),
          style: const TextStyle(fontFamily: 'monospace', height: 1.6),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: codes.join('\n'))),
            icon: const Icon(Icons.copy),
            label: Text(t.copy),
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('recovery-saved'),
          label: t.savedThem,
          busy: controller.busy,
          onPressed: controller.acknowledgeRecoveryCodes,
        ),
      ],
    );
  }
}
