import 'package:flutter/material.dart';

import '../../../core/theme/underground_theme.dart';
import '../../marketplace/data/marketplace_api.dart';

class PlayerAuthScreen extends StatefulWidget {
  const PlayerAuthScreen({super.key});

  @override
  State<PlayerAuthScreen> createState() => _PlayerAuthScreenState();
}

class _PlayerAuthScreenState extends State<PlayerAuthScreen> {
  final _api = MarketplaceApi();
  final _emailOrUsername = TextEditingController();
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _registering = false;
  bool _busy = false;
  bool _loadingProfile = true;
  bool _obscurePassword = true;
  String? _error;
  Map<String, dynamic>? _profile;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await _api.currentProfile();
      if (mounted) setState(() => _profile = profile);
    } catch (_) {
      if (mounted) setState(() => _profile = null);
    } finally {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  Future<void> _submit() async {
    final password = _password.text;
    if (_registering) {
      final email = _email.text.trim();
      final username = _username.text.trim();
      if (!email.contains('@') || !email.substring(email.indexOf('@') + 1).contains('.')) {
        setState(() => _error = 'Enter a valid email address.');
        return;
      }
      if (username.length < 3 || username.length > 24) {
        setState(() => _error = 'Username must be between 3 and 24 characters.');
        return;
      }
      if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(username)) {
        setState(() => _error = 'Username can contain only letters, numbers and underscores.');
        return;
      }
      if (password.length < 10 || password.length > 72) {
        setState(() => _error = 'Password must be between 10 and 72 characters.');
        return;
      }
    } else if (_emailOrUsername.text.trim().isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter your email or username and password.');
      return;
    }

    setState(() { _busy = true; _error = null; });
    try {
      if (_registering) {
        await _api.register(
          email: _email.text.trim(),
          username: _username.text.trim(),
          password: password,
        );
      } else {
        await _api.login(_emailOrUsername.text.trim(), password);
      }
      final profile = await _api.currentProfile();
      if (mounted) {
        setState(() {
          _profile = profile;
          _password.clear();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    setState(() { _busy = true; _error = null; });
    try {
      await _api.logout();
      if (mounted) setState(() => _profile = null);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _api.dispose();
    _emailOrUsername.dispose();
    _email.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingProfile) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: UndergroundColors.gold)));
    }
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(title: Text(profile == null ? (_registering ? 'Create account' : 'Sign in') : 'My account')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: profile != null ? _accountView(profile) : _authView(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _authView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: UndergroundMark(size: 76, withGlow: true)),
      const SizedBox(height: 20),
      Text(_registering ? 'Create your account' : 'Welcome back', textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: UndergroundColors.ivory)),
      const SizedBox(height: 7),
      Text(_registering ? 'Join the Chess Underground community.' : 'Sign in to enter the arena.',
        textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted, fontSize: 13)),
      const SizedBox(height: 26),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: UndergroundColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_registering) ...[
              TextField(controller: _email, keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email address', prefixIcon: Icon(Icons.mail_outline_rounded))),
              const SizedBox(height: 13),
              TextField(controller: _username, decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.alternate_email_rounded))),
            ] else
              TextField(controller: _emailOrUsername, decoration: const InputDecoration(labelText: 'Email or username', prefixIcon: Icon(Icons.person_outline_rounded))),
            const SizedBox(height: 13),
            TextField(
              controller: _password,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
            ),
            if (_registering)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Use 10–72 characters. Email verification is not yet enabled.',
                  style: TextStyle(color: UndergroundColors.muted, fontSize: 11)),
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: UndergroundColors.danger, fontSize: 12)),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                ? const SizedBox(height: 19, width: 19, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                : Text(_registering ? 'CREATE ACCOUNT' : 'SIGN IN'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => setState(() { _registering = !_registering; _error = null; }),
              child: Text(_registering ? 'Already registered? Sign in' : 'New to the arena? Create account'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      const Row(children: [
        Icon(Icons.shield_outlined, color: UndergroundColors.gold, size: 17),
        SizedBox(width: 8),
        Expanded(child: Text('Your session tokens are stored securely on this device.', style: TextStyle(color: UndergroundColors.muted, fontSize: 11))),
      ]),
      const SizedBox(height: 8),
      const Text('Email verification, password recovery and account deletion are still being implemented.',
        textAlign: TextAlign.center, style: TextStyle(color: UndergroundColors.muted, fontSize: 10)),
    ],
  );

  Widget _accountView(Map<String, dynamic> profile) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: UndergroundMark(size: 76)),
      const SizedBox(height: 18),
      Text(profile['displayName']?.toString() ?? profile['username']?.toString() ?? 'Player',
        textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
      const SizedBox(height: 5),
      Text('@${profile['username'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted)),
      Text(profile['email']?.toString() ?? '', textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted, fontSize: 12)),
      const SizedBox(height: 24),
      _AccountInfoTile(icon: Icons.security_rounded, title: 'Account security', detail: 'Secure token storage and refresh-token rotation are enabled.'),
      const SizedBox(height: 9),
      _AccountInfoTile(icon: Icons.mark_email_unread_outlined, title: 'Email verification', detail: 'Verification is not yet enabled. Complete this before public launch.'),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: UndergroundColors.danger))),
      const SizedBox(height: 22),
      OutlinedButton.icon(
        onPressed: _busy ? null : _logout,
        icon: const Icon(Icons.logout_rounded),
        label: Text(_busy ? 'Signing out…' : 'Sign out'),
      ),
    ],
  );
}

class _AccountInfoTile extends StatelessWidget {
  const _AccountInfoTile({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: UndergroundColors.surface, borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white10)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: UndergroundColors.gold),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(detail, style: const TextStyle(color: UndergroundColors.muted, fontSize: 11, height: 1.4)),
      ])),
    ]),
  );
}
).hasMatch(email)) {
        setState(() => _error = 'Enter a valid email address.');
        return;
      }
      if (username.length < 3 || username.length > 24) {
        setState(() => _error = 'Username must be between 3 and 24 characters.');
        return;
      }
      if (!RegExp(r'^[a-zA-Z0-9_]+
      if (_registering) {
        await _api.register(
          email: _email.text.trim(),
          username: _username.text.trim(),
          password: _password.text,
        );
      } else {
        await _api.login(_emailOrUsername.text.trim(), _password.text);
      }
      final profile = await _api.currentProfile();
      if (mounted) {
        setState(() {
          _profile = profile;
          _password.clear();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    setState(() { _busy = true; _error = null; });
    try {
      await _api.logout();
      if (mounted) setState(() => _profile = null);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _api.dispose();
    _emailOrUsername.dispose();
    _email.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingProfile) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: UndergroundColors.gold)));
    }
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(title: Text(profile == null ? (_registering ? 'Create account' : 'Sign in') : 'My account')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: profile != null ? _accountView(profile) : _authView(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _authView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: UndergroundMark(size: 76, withGlow: true)),
      const SizedBox(height: 20),
      Text(_registering ? 'Create your account' : 'Welcome back', textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: UndergroundColors.ivory)),
      const SizedBox(height: 7),
      Text(_registering ? 'Join the Chess Underground community.' : 'Sign in to enter the arena.',
        textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted, fontSize: 13)),
      const SizedBox(height: 26),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: UndergroundColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_registering) ...[
              TextField(controller: _email, keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email address', prefixIcon: Icon(Icons.mail_outline_rounded))),
              const SizedBox(height: 13),
              TextField(controller: _username, decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.alternate_email_rounded))),
            ] else
              TextField(controller: _emailOrUsername, decoration: const InputDecoration(labelText: 'Email or username', prefixIcon: Icon(Icons.person_outline_rounded))),
            const SizedBox(height: 13),
            TextField(
              controller: _password,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
            ),
            if (_registering)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Use 10–72 characters. Email verification is not yet enabled.',
                  style: TextStyle(color: UndergroundColors.muted, fontSize: 11)),
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: UndergroundColors.danger, fontSize: 12)),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                ? const SizedBox(height: 19, width: 19, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                : Text(_registering ? 'CREATE ACCOUNT' : 'SIGN IN'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => setState(() { _registering = !_registering; _error = null; }),
              child: Text(_registering ? 'Already registered? Sign in' : 'New to the arena? Create account'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      const Row(children: [
        Icon(Icons.shield_outlined, color: UndergroundColors.gold, size: 17),
        SizedBox(width: 8),
        Expanded(child: Text('Your session tokens are stored securely on this device.', style: TextStyle(color: UndergroundColors.muted, fontSize: 11))),
      ]),
      const SizedBox(height: 8),
      const Text('Email verification, password recovery and account deletion are still being implemented.',
        textAlign: TextAlign.center, style: TextStyle(color: UndergroundColors.muted, fontSize: 10)),
    ],
  );

  Widget _accountView(Map<String, dynamic> profile) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: UndergroundMark(size: 76)),
      const SizedBox(height: 18),
      Text(profile['displayName']?.toString() ?? profile['username']?.toString() ?? 'Player',
        textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
      const SizedBox(height: 5),
      Text('@${profile['username'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted)),
      Text(profile['email']?.toString() ?? '', textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted, fontSize: 12)),
      const SizedBox(height: 24),
      _AccountInfoTile(icon: Icons.security_rounded, title: 'Account security', detail: 'Secure token storage and refresh-token rotation are enabled.'),
      const SizedBox(height: 9),
      _AccountInfoTile(icon: Icons.mark_email_unread_outlined, title: 'Email verification', detail: 'Verification is not yet enabled. Complete this before public launch.'),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: UndergroundColors.danger))),
      const SizedBox(height: 22),
      OutlinedButton.icon(
        onPressed: _busy ? null : _logout,
        icon: const Icon(Icons.logout_rounded),
        label: Text(_busy ? 'Signing out…' : 'Sign out'),
      ),
    ],
  );
}

class _AccountInfoTile extends StatelessWidget {
  const _AccountInfoTile({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: UndergroundColors.surface, borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white10)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: UndergroundColors.gold),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(detail, style: const TextStyle(color: UndergroundColors.muted, fontSize: 11, height: 1.4)),
      ])),
    ]),
  );
}
).hasMatch(username)) {
        setState(() => _error = 'Username can contain only letters, numbers and underscores.');
        return;
      }
      if (password.length < 10 || password.length > 72) {
        setState(() => _error = 'Password must be between 10 and 72 characters.');
        return;
      }
    } else {
      if (_emailOrUsername.text.trim().isEmpty || password.isEmpty) {
        setState(() => _error = 'Enter your email or username and password.');
        return;
      }
    }
    setState(() { _busy = true; _error = null; });
    try {
      if (_registering) {
        await _api.register(
          email: _email.text.trim(),
          username: _username.text.trim(),
          password: _password.text,
        );
      } else {
        await _api.login(_emailOrUsername.text.trim(), _password.text);
      }
      final profile = await _api.currentProfile();
      if (mounted) {
        setState(() {
          _profile = profile;
          _password.clear();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    setState(() { _busy = true; _error = null; });
    try {
      await _api.logout();
      if (mounted) setState(() => _profile = null);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _api.dispose();
    _emailOrUsername.dispose();
    _email.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingProfile) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: UndergroundColors.gold)));
    }
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(title: Text(profile == null ? (_registering ? 'Create account' : 'Sign in') : 'My account')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: profile != null ? _accountView(profile) : _authView(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _authView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: UndergroundMark(size: 76, withGlow: true)),
      const SizedBox(height: 20),
      Text(_registering ? 'Create your account' : 'Welcome back', textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: UndergroundColors.ivory)),
      const SizedBox(height: 7),
      Text(_registering ? 'Join the Chess Underground community.' : 'Sign in to enter the arena.',
        textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted, fontSize: 13)),
      const SizedBox(height: 26),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: UndergroundColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_registering) ...[
              TextField(controller: _email, keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email address', prefixIcon: Icon(Icons.mail_outline_rounded))),
              const SizedBox(height: 13),
              TextField(controller: _username, decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.alternate_email_rounded))),
            ] else
              TextField(controller: _emailOrUsername, decoration: const InputDecoration(labelText: 'Email or username', prefixIcon: Icon(Icons.person_outline_rounded))),
            const SizedBox(height: 13),
            TextField(
              controller: _password,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
            ),
            if (_registering)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Use 10–72 characters. Email verification is not yet enabled.',
                  style: TextStyle(color: UndergroundColors.muted, fontSize: 11)),
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: UndergroundColors.danger, fontSize: 12)),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                ? const SizedBox(height: 19, width: 19, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                : Text(_registering ? 'CREATE ACCOUNT' : 'SIGN IN'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => setState(() { _registering = !_registering; _error = null; }),
              child: Text(_registering ? 'Already registered? Sign in' : 'New to the arena? Create account'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      const Row(children: [
        Icon(Icons.shield_outlined, color: UndergroundColors.gold, size: 17),
        SizedBox(width: 8),
        Expanded(child: Text('Your session tokens are stored securely on this device.', style: TextStyle(color: UndergroundColors.muted, fontSize: 11))),
      ]),
      const SizedBox(height: 8),
      const Text('Email verification, password recovery and account deletion are still being implemented.',
        textAlign: TextAlign.center, style: TextStyle(color: UndergroundColors.muted, fontSize: 10)),
    ],
  );

  Widget _accountView(Map<String, dynamic> profile) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: UndergroundMark(size: 76)),
      const SizedBox(height: 18),
      Text(profile['displayName']?.toString() ?? profile['username']?.toString() ?? 'Player',
        textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
      const SizedBox(height: 5),
      Text('@${profile['username'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted)),
      Text(profile['email']?.toString() ?? '', textAlign: TextAlign.center, style: const TextStyle(color: UndergroundColors.muted, fontSize: 12)),
      const SizedBox(height: 24),
      _AccountInfoTile(icon: Icons.security_rounded, title: 'Account security', detail: 'Secure token storage and refresh-token rotation are enabled.'),
      const SizedBox(height: 9),
      _AccountInfoTile(icon: Icons.mark_email_unread_outlined, title: 'Email verification', detail: 'Verification is not yet enabled. Complete this before public launch.'),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: UndergroundColors.danger))),
      const SizedBox(height: 22),
      OutlinedButton.icon(
        onPressed: _busy ? null : _logout,
        icon: const Icon(Icons.logout_rounded),
        label: Text(_busy ? 'Signing out…' : 'Sign out'),
      ),
    ],
  );
}

class _AccountInfoTile extends StatelessWidget {
  const _AccountInfoTile({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: UndergroundColors.surface, borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white10)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: UndergroundColors.gold),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(detail, style: const TextStyle(color: UndergroundColors.muted, fontSize: 11, height: 1.4)),
      ])),
    ]),
  );
}
