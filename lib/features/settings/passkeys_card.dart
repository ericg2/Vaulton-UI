import 'package:flutter/material.dart';
import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart';

import '../../core/api_client.dart';
import '../../core/vaulton.dart';

/// Displays and manages WebAuthn passkeys registered to the signed-in account.
class PasskeysCard extends StatefulWidget {
  const PasskeysCard({super.key, required this.v});

  final Vaulton v;

  @override
  State<PasskeysCard> createState() => _PasskeysCardState();
}

class _PasskeysCardState extends State<PasskeysCard> {
  List<Map<String, dynamic>> _passkeys = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.v.listPasskeys();
      if (!mounted) return;
      setState(() {
        _passkeys = list;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = ApiException.from(e).message;
      });
    }
  }

  void _showMessage(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _register() async {
    final controller = TextEditingController(text: 'Passkey');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Passkey'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Passkey name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;

    setState(() => _busy = true);
    try {
      final options = await widget.v.passkeyRegisterOptions();
      final challengeId = '${options['challengeId']}';
      final request = RegisterRequestType.fromJson(options);
      final response = await PasskeyAuthenticator().register(request);
      await widget.v.passkeyRegisterVerify(
        challengeId: challengeId,
        credentialId: response.id,
        clientDataJson: response.clientDataJSON,
        attestationObject: response.attestationObject,
        name: name,
        transports: response.transports.whereType<String>().toList(),
      );
      await _load();
      if (mounted) _showMessage('Passkey added.');
    } catch (e) {
      if (mounted) _showMessage(ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(Map<String, dynamic> passkey) async {
    final id = '${passkey['id']}';
    final controller = TextEditingController(text: '${passkey['name'] ?? 'Passkey'}');
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Passkey'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newName == null || newName.isEmpty) return;
    try {
      await widget.v.renamePasskey(id, newName);
      await _load();
      if (mounted) _showMessage('Passkey renamed.');
    } catch (e) {
      if (mounted) _showMessage(ApiException.from(e).message, error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> passkey) async {
    final id = '${passkey['id']}';
    final name = '${passkey['name'] ?? 'Passkey'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Passkey'),
        content: Text(
          'Remove "$name" from your account? You will no longer be able to sign in with it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.v.deletePasskey(id);
      await _load();
      if (mounted) _showMessage('Passkey removed.');
    } catch (e) {
      if (mounted) _showMessage(ApiException.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.fingerprint),
                const SizedBox(width: 8),
                Text(
                  'Passkeys',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Add passkey',
                  icon: const Icon(Icons.add),
                  onPressed: _busy ? null : _register,
                ),
                IconButton(
                  tooltip: 'Refresh passkeys',
                  icon: const Icon(Icons.refresh),
                  onPressed: _busy ? null : _load,
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Manage WebAuthn passkeys registered on this account. '
              'Enroll new passkeys from a browser or platform authenticator.',
            ),
            const SizedBox(height: 12),
            if (_loading)
              const LinearProgressIndicator()
            else if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (_passkeys.isEmpty)
              const Text('No passkeys registered.')
            else
              for (final p in _passkeys)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.key),
                  title: Text('${p['name'] ?? 'Passkey'}'),
                  subtitle: Text(
                    p['algorithm'] == -7
                        ? 'ES256'
                        : p['algorithm'] == -257
                            ? 'RS256'
                            : 'Algorithm ${p['algorithm']}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Rename',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _rename(p),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _delete(p),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
