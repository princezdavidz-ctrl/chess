import 'package:flutter/material.dart';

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
  String? _error;

  Future<void> _submit() async {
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
      if (mounted) Navigator.pop(context, true);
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
    return Scaffold(
      appBar: AppBar(title: Text(_registering ? 'Create player account' : 'Player sign in')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.sports_esports, size: 58, color: Color(0xFFB98B45)),
                const SizedBox(height: 18),
                Text(
                  _registering ? 'Join Chess Underground' : 'Welcome back',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 24),
                if (_registering) ...[
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email address', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _username,
                    decoration: const InputDecoration(labelText: 'Username (3–24 characters)', border: OutlineInputBorder()),
                  ),
                ] else
                  TextField(
                    controller: _emailOrUsername,
                    decoration: const InputDecoration(labelText: 'Email or username', border: OutlineInputBorder()),
                  ),
                const SizedBox(height: 14),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                ),
                if (_registering)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Use 10–72 characters. Email verification will be added before public launch.',
                        style: TextStyle(color: Colors.white54, fontSize: 12)),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_registering ? 'Create account' : 'Sign in'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => setState(() { _registering = !_registering; _error = null; }),
                  child: Text(_registering ? 'Already have an account? Sign in' : 'New player? Create an account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
