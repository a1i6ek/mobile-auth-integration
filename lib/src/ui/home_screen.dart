import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../../auth/api/json.dart';
import '../../auth/flow/ports.dart';
import '../../auth/session/auth_repository.dart';
import '../../auth/session/session.dart';

/// Who is signed in, and how the session stands: the tokens, how they renew, signing out.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final Timer _tick;

  /// The profile from the server's userinfo; until it answers, the ID token's.
  JsonObject? _profile;
  bool _profileFailed = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    // Keeps "expires in" true.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      unawaited(_loadProfile());
    }
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final scope = AuthScope.of(context);
    final subject = scope.auth.session?.subject ?? '';
    try {
      final profile = await scope.module.userInfo.fetch(subject: subject);
      if (mounted) {
        setState(() {
          _profile = profile;
          _profileFailed = false;
        });
      }
    } on SignInRequired {
      // The server ended the session: the gate shows the sign-in.
    } on Object {
      if (mounted) setState(() => _profileFailed = true);
    }
  }

  Future<void> _renew(AuthRepository auth) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await auth.accessToken(force: true);
      await _loadProfile();
      messenger.showSnackBar(const SnackBar(content: Text('Session renewed')));
    } on SignInRequired {
      // Signed out (or the token cannot renew): the gate shows the sign-in.
    } on Object {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not reach the server. Will retry.'),
        ),
      );
    }
  }

  Future<void> _signOut(AuthRepository auth) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('This also ends the session on the server.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes ?? false) await auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context).auth;
    final session = auth.session;
    if (session == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final claims = {...session.idClaims, ...?_profile};
    final email = _row(
      'Email',
      _verified(claims['email'], claims['email_verified']),
    );
    final phone = _row(
      'Phone',
      _verified(claims['phone_number'], claims['phone_number_verified']),
    );
    final left = session.accessExpiresAt.difference(DateTime.now());

    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: RefreshIndicator(
        onRefresh: () => _renew(auth),
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (auth.offline)
              const MaterialBanner(
                leading: Icon(Icons.cloud_off),
                content: Text(
                  'Offline. You are still signed in; the session renews when the connection is back.',
                ),
                actions: [SizedBox.shrink()],
              ),
            if (auth.expired)
              MaterialBanner(
                leading: const Icon(Icons.lock_clock),
                content: const Text(
                  'Your sign-in expired and cannot renew by itself (no refresh token).',
                ),
                actions: [
                  TextButton(
                    onPressed: auth.signOut,
                    child: const Text('Sign in again'),
                  ),
                ],
              ),
            ListTile(
              leading: CircleAvatar(child: Text(_initial(session.displayName))),
              title: Text(
                session.displayName,
                style: theme.textTheme.titleLarge,
              ),
              subtitle: Text(
                contactOf(claims, session.signedInWith) ?? '',
                key: const Key('contact'),
              ),
            ),
            const Divider(),
            _section('Profile'),
            _row(
              'Source',
              _profile != null
                  ? 'the identity server (userinfo)'
                  : _profileFailed
                  ? 'the ID token (the server could not be reached)'
                  : 'the ID token, until the server answers',
            ),
            // What the person signed in with comes first.
            for (final row
                in session.signedInWith == SignedInWith.email
                    ? [email, phone]
                    : [phone, email])
              row,
            _row('Signed in with', switch (session.signedInWith) {
              SignedInWith.phone => 'a code to the phone number',
              SignedInWith.email => 'the email address',
              SignedInWith.other => 'a provider or a passkey',
            }),
            _row('Username', '${claims['preferred_username'] ?? '—'}'),
            _row(
              'Roles',
              session.roles.isEmpty ? '—' : session.roles.join(', '),
            ),
            _row('User ID', session.subject),
            const Divider(),
            _section('Session'),
            _row(
              'Access token',
              left.isNegative ? 'expired' : 'valid for ${_duration(left)}',
            ),
            _row(
              'Renews',
              auth.canRenew
                  ? 'by itself, a minute before it expires'
                  : 'cannot (no refresh token: offline_access is not granted)',
            ),
            _row('Renewed', '${session.refreshCount} times since opening'),
            _row('Scopes', session.scopes.join(' ')),
            _TokenTile(label: 'Access token', token: session.accessToken),
            _TokenTile(label: 'Refresh token', token: session.refreshToken),
            _TokenTile(label: 'ID token', token: session.idToken),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: OutlinedButton.icon(
                onPressed: auth.canRenew ? () => _renew(auth) : null,
                icon: const Icon(Icons.refresh),
                label: const Text('Renew now'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: FilledButton.tonalIcon(
                onPressed: () => _signOut(auth),
                icon: const Icon(Icons.logout),
                label: const Text('Sign out'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(title, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );

  static String _initial(String name) =>
      name.isEmpty ? '?' : name.characters.first.toUpperCase();

  static String _verified(Object? value, Object? verified) {
    if (value is! String || value.isEmpty) return '—';
    return verified == true ? '$value  (verified)' : value;
  }

  static String _duration(Duration d) => d.inMinutes >= 1
      ? '${d.inMinutes} min ${d.inSeconds % 60} s'
      : '${d.inSeconds} s';
}

/// A token, hidden until asked for, and copied only on purpose: a refresh token lets whoever
/// holds it act as the person for weeks.
class _TokenTile extends StatefulWidget {
  const _TokenTile({required this.label, required this.token});
  final String label;
  final String? token;

  @override
  State<_TokenTile> createState() => _TokenTileState();
}

class _TokenTileState extends State<_TokenTile> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final token = widget.token;
    final mono = Theme.of(context).textTheme.bodySmall
        ?.copyWith(fontFamily: 'monospace', fontSize: 11);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              if (token != null) ...[
                IconButton(
                  tooltip: _shown ? 'Hide' : 'Show',
                  icon: Icon(_shown ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _shown = !_shown),
                ),
                IconButton(
                  tooltip: 'Copy',
                  icon: const Icon(Icons.copy),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: token));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${widget.label} copied')),
                      );
                    }
                  },
                ),
              ],
            ],
          ),
          if (token == null)
            Text('none', style: mono)
          else if (_shown)
            SelectableText(token, style: mono)
          else
            Text(
              '${token.substring(0, token.length < 12 ? token.length : 12)}••••••  (${token.length} characters)',
              style: mono,
            ),
        ],
      ),
    );
  }
}
