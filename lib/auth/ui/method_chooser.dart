import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../flow/sign_in_controller.dart';
import '../flow/sign_in_state.dart';
import 'auth_text.dart';
import 'identifier.dart';
import 'phone_countries.dart';
import 'sign_in_screen.dart';

/// The first screen, laid out as Telegram's is: the phone number first, with its country, and
/// email as the other way; one action, then passkeys and each provider. Everything on it is what
/// the server's answer to the start offers.
class MethodChooser extends StatefulWidget {
  const MethodChooser({
    super.key,
    required this.controller,
    required this.menu,
    this.notice,
  });

  final SignInController controller;
  final SignInMenu menu;
  final String? notice;

  @override
  State<MethodChooser> createState() => _MethodChooserState();
}

class _MethodChooserState extends State<MethodChooser> {
  /// Phone first; email where it is all there is, or where the person was signing in by email.
  late bool _byPhone =
      _menu.phone &&
      !(_menu.email &&
          widget.controller.draft.phone.isEmpty &&
          widget.controller.draft.email.isNotEmpty);
  late final _field = TextEditingController(
    text: _byPhone
        ? widget.controller.draft.phone
        : widget.controller.draft.email,
  )..addListener(_typed);
  late final _countries = phoneCountries(
    allowed: widget.menu.login.phoneCountries,
    preferred: widget.controller.draft.country.isNotEmpty
        ? widget.controller.draft.country
        : widget.menu.login.phoneDefaultCountry,
  );
  late PhoneCountry? _country = _countries.initial;
  bool _unreadable = false;

  SignInController get _c => widget.controller;
  SignInMenu get _menu => widget.menu;

  late bool _ownCode = hasCountryCode(_field.text);

  /// Redraws only when the country code's place changes, or an error is cleared.
  void _typed() {
    final ownCode = hasCountryCode(_field.text);
    if (ownCode != _ownCode || _unreadable) {
      setState(() {
        _ownCode = ownCode;
        _unreadable = false;
      });
    }
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  /// The country code shows unless the number is typed with its own `+`.
  bool get _showsCountry => _byPhone && !_ownCode;

  /// Switches between the phone number and email, keeping what was typed in each.
  void _switch() {
    if (_byPhone) {
      _c.draft.phone = _field.text.trim();
    } else {
      _c.draft.email = _field.text.trim();
    }
    setState(() {
      _byPhone = !_byPhone;
      _unreadable = false;
      _field.text = _byPhone ? _c.draft.phone : _c.draft.email;
    });
  }

  void _continue([PhoneChannel? channel]) {
    final typed = _field.text;
    if (!(_byPhone ? looksLikePhone(typed) : looksLikeEmail(typed))) {
      if (typed.trim().isNotEmpty) setState(() => _unreadable = true);
      return;
    }
    if (!_byPhone) {
      _c.draft.phone = '';
      _c.continueWithEmail(typed);
      return;
    }
    final country = _country;
    if (country == null && !hasCountryCode(typed)) return;
    _c.draft
      ..phone = typed.trim()
      ..country = country?.region ?? _c.draft.country;
    final e164 = (country ?? const PhoneCountry('', '')).e164(typed);
    _c.sendPhoneCode(e164, channel ?? _menu.phoneChannels.first);
  }

  Future<void> _pickCountry() async {
    final picked = await showModalBottomSheet<PhoneCountry>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _CountrySheet(countries: _countries.countries, selected: _country),
    );
    if (picked != null && mounted) setState(() => _country = picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    if (_menu.closed) {
      return AuthPage(
        controller: _c,
        title: t.closedTitle,
        children: [Text(t.closedBody, key: const Key('sign-in-closed'))],
      );
    }
    final busy = _c.busy;
    final providers = _menu.providers;
    final identifier = _menu.email || _menu.phone;
    final appName = _menu.application.name;
    return AuthPage(
      controller: _c,
      title: t.signIn,
      subtitle: appName.isEmpty ? null : t.signInTo(appName),
      children: [
        if (widget.notice case final notice?) ...[
          Text(notice),
          const SizedBox(height: 16),
        ],
        if (identifier) ..._identifier(t, busy),
        if (_menu.passkey) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('passkey'),
            onPressed: busy ? null : _c.signInWithPasskey,
            icon: const Icon(Icons.key),
            label: Text(t.passkey),
          ),
        ],
        if (providers.isNotEmpty) ...[
          if (identifier || _menu.passkey) _OrDivider(label: t.orContinueWith),
          for (final provider in providers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ProviderButton(
                key: Key('provider-${provider.slug}'),
                provider: provider,
                label: t.continueWith(
                  provider.name.isEmpty ? provider.slug : provider.name,
                ),
                onPressed: busy ? null : () => _c.signInWithProvider(provider),
              ),
            ),
        ],
        if (_menu.canRegister || _menu.canResetPassword) ...[
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (_menu.canResetPassword)
                TextButton(
                  key: const Key('forgot-password'),
                  onPressed: busy ? null : _c.showForgotPassword,
                  child: Text(t.forgotPassword),
                ),
              if (_menu.canRegister)
                TextButton(
                  key: const Key('create-account'),
                  onPressed: busy ? null : _c.showRegister,
                  child: Text(t.createAccount),
                ),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _identifier(AuthText t, bool busy) {
    final channels = _menu.phoneChannels;
    final byChannel = _byPhone && channels.length > 1;
    final country = _country;
    return [
      TextField(
        key: const Key('identifier-field'),
        controller: _field,
        enabled: !busy,
        keyboardType: _byPhone
            ? TextInputType.phone
            : TextInputType.emailAddress,
        textInputAction: byChannel ? TextInputAction.done : TextInputAction.go,
        autofillHints: _byPhone
            ? const [AutofillHints.telephoneNumber]
            : const [AutofillHints.email, AutofillHints.username],
        autocorrect: false,
        inputFormatters: _byPhone
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9 +()\-.]'))]
            : null,
        decoration: InputDecoration(
          labelText: _byPhone ? t.phone : t.email,
          errorText: _unreadable
              ? (_byPhone ? t.phoneInvalid : t.emailInvalid)
              : null,
          prefixIcon: _showsCountry && country != null
              ? Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  child: TextButton(
                    key: const Key('country'),
                    onPressed: busy ? null : _pickCountry,
                    child: Text(
                      '${country.flag} +${country.dialCode}',
                      semanticsLabel:
                          '${t.country}: ${country.region} +${country.dialCode}',
                    ),
                  ),
                )
              : null,
        ),
        onSubmitted: byChannel ? null : (_) => _continue(),
      ),
      const SizedBox(height: 16),
      if (byChannel)
        for (final channel in channels)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: channel == channels.first
                ? PrimaryButton(
                    key: Key('send-${channel.wire}'),
                    label: t.sendBy(channel),
                    busy: busy,
                    onPressed: () => _continue(channel),
                  )
                : OutlinedButton(
                    key: Key('send-${channel.wire}'),
                    onPressed: busy ? null : () => _continue(channel),
                    child: Text(t.sendBy(channel)),
                  ),
          )
      else
        PrimaryButton(
          key: const Key('continue'),
          label: t.continueLabel,
          busy: busy,
          onPressed: _continue,
        ),
      if (_menu.email && _menu.phone)
        TextButton(
          key: Key(_byPhone ? 'use-email' : 'use-phone'),
          onPressed: busy ? null : _switch,
          child: Text(_byPhone ? t.useEmailInstead : t.usePhoneInstead),
        ),
      if (_menu.emailCode && _menu.password && !_byPhone)
        TextButton(
          key: const Key('use-password'),
          onPressed: busy
              ? null
              : () {
                  _c.draft.email = _field.text.trim();
                  _c.usePassword();
                },
          child: Text(t.usePassword),
        ),
    ];
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const Expanded(child: Divider()),
      ],
    ),
  );
}

/// A provider's full-width button, with its mark: its initial in its colours, as the app ships
/// no provider artwork.
class _ProviderButton extends StatelessWidget {
  const _ProviderButton({
    super.key,
    required this.provider,
    required this.label,
    required this.onPressed,
  });

  final ProviderOption provider;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (provider.knownKind) {
      ProviderKind.google => (Colors.white, const Color(0xFF4285F4)),
      ProviderKind.apple => (Colors.black, Colors.white),
      ProviderKind.telegram => (const Color(0xFF229ED9), Colors.white),
      ProviderKind.unknown => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
    };
    final name = provider.name.isEmpty ? provider.slug : provider.name;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                shape: BoxShape.circle,
                border: background == Colors.white
                    ? Border.all(color: scheme.outlineVariant)
                    : null,
              ),
              child: Text(
                name.characters.first.toUpperCase(),
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          Expanded(child: Text(label, textAlign: TextAlign.center)),
          // Balances the mark, so the label sits in the middle.
          const SizedBox(width: 24),
        ],
      ),
    );
  }
}

/// The regions the server allows, searchable by region or dial code.
class _CountrySheet extends StatefulWidget {
  const _CountrySheet({required this.countries, required this.selected});

  final List<PhoneCountry> countries;
  final PhoneCountry? selected;

  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final query = _query.trim().toUpperCase().replaceAll('+', '');
    final shown = query.isEmpty
        ? widget.countries
        : widget.countries
              .where(
                (c) => c.region.contains(query) || c.dialCode.startsWith(query),
              )
              .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const Key('country-search'),
              autofocus: true,
              decoration: InputDecoration(
                labelText: t.searchCountry,
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) {
                final c = shown[i];
                return ListTile(
                  key: Key('country-${c.region}'),
                  leading: Text(c.flag, style: const TextStyle(fontSize: 22)),
                  title: Text(c.region),
                  trailing: Text('+${c.dialCode}'),
                  selected: c.region == widget.selected?.region,
                  onTap: () => Navigator.pop(context, c),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
