import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/vaulton.dart';
import '../../core/widgets.dart';

/// Displays and manages WebAuthn passkeys registered to the signed-in account.
class PasskeysCard extends StatefulWidget {
  const PasskeysCard({super.key, required this.v});

  final VaultonApi v;

  @override
  State<PasskeysCard> createState() => _PasskeysCardState();
}

class _PasskeysCardState extends State<PasskeysCard> {
  List<Json> _passkeys = const [];
  bool _loading = true;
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

  Future<void> _rename(Json passkey) async {
    final id = '${passkey['id']}';
    final f = await formDialog(
      context,
      'Rename Passkey',
      [
        FieldSpec(
          'name',
          'Name',
          initial: '${passkey['name'] ?? 'Passkey'}',
          required: true,
        ),
      ],
      ok: 'Save',
    );
    if (f == null) return;
    try {
      await widget.v.renamePasskey(id, f['name']!.trim());
      await _load();
      if (mounted) toast(context, 'Passkey renamed.');
    } catch (e) {
      if (mounted) toast(context, ApiException.from(e).message, error: true);
    }
  }

  Future<void> _delete(Json passkey) async {
    final id = '${passkey['id']}';
    final name = '${passkey['name'] ?? 'Passkey'}';
    final ok = await confirm(
      context,
      'Remove Passkey',
      'Remove "$name" from your account? You will no longer be able to sign in with it.',
      ok: 'Remove',
      danger: true,
    );
    if (!ok) return;
    try {
      await widget.v.deletePasskey(id);
      await _load();
      if (mounted) toast(context, 'Passkey removed.');
    } catch (e) {
      if (mounted) toast(context, ApiException.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.passkey_outlined),
                const SizedBox(width: 8),
                Text(
                  'Passkeys',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Refresh passkeys',
                  icon: const Icon(Icons.refresh),
                  onPressed: _load,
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
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))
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
