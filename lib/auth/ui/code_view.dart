import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../flow/sign_in_controller.dart';
import 'auth_text.dart';
import 'credential_views.dart';
import 'sign_in_screen.dart';

/// An emailed or phone code: autofilled where the platform offers it, another one after the
/// server's wait, by another channel where the number has one.
class CodeView extends StatefulWidget {
  const CodeView({
    super.key,
    required this.controller,
    required this.challenge,
  });

  final SignInController controller;
  final CodeChallenge challenge;

  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends State<CodeView> {
  final _code = TextEditingController();
  Timer? _timer;
  late int _wait = widget.challenge.resendAfter;
  bool _accepted = false;

  @override
  void initState() {
    super.initState();
    _countDown();
  }

  void _countDown() {
    _timer?.cancel();
    if (_wait <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _wait--);
      if (_wait <= 0) timer.cancel();
    });
  }

  @override
  void didUpdateWidget(CodeView old) {
    super.didUpdateWidget(old);
    if (old.challenge != widget.challenge) {
      _wait = widget.challenge.resendAfter;
      _countDown();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (_code.text.trim().isEmpty) return;
    widget.controller.submitCode(_code.text, acceptTerms: _accepted);
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = widget.controller;
    final challenge = widget.challenge;
    final application = c.menu?.application;
    final others = challenge.channels
        .where((ch) => ch != challenge.channel && ch != PhoneChannel.unknown)
        .toList();
    return AuthPage(
      controller: c,
      title: t.code,
      children: [
        Text(t.codeSentTo(challenge.sentTo), key: const Key('code-sent-to')),
        const SizedBox(height: 16),
        TextField(
          key: const Key('code-field'),
          controller: _code,
          enabled: !c.busy,
          autofocus: true,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(16),
          ],
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: t.code),
        ),
        if (challenge.attemptsLeft case final left?) ...[
          const SizedBox(height: 4),
          Text(
            t.attemptsLeft(left),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (application != null &&
            application.hasTerms &&
            application.allowRegistration)
          TermsCheckbox(
            value: _accepted,
            termsUrl: application.termsUrl,
            privacyUrl: application.privacyUrl,
            onChanged: (v) => setState(() => _accepted = v),
          ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('code-submit'),
          label: t.verify,
          busy: c.busy,
          onPressed: _submit,
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const Key('resend'),
          onPressed: c.busy || _wait > 0 ? null : () => c.resendCode(),
          child: Text(_wait > 0 ? t.resendIn(_wait) : t.resend),
        ),
        for (final channel in others)
          TextButton(
            key: Key('resend-${channel.wire}'),
            onPressed: c.busy || _wait > 0
                ? null
                : () => c.resendCode(channel: channel),
            child: Text(t.sendBy(channel)),
          ),
      ],
    );
  }
}
