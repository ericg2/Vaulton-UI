part of 'admin_page.dart';

class _NewUserDraft {
  const _NewUserDraft({
    required this.username,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.sendWelcomeEmail,
  });

  final String username;
  final String firstName;
  final String lastName;
  final String email;
  final bool sendWelcomeEmail;
}

class _NewUserDialog extends StatefulWidget {
  const _NewUserDialog();

  @override
  State<_NewUserDialog> createState() => _NewUserDialogState();
}

class _NewUserDialogState extends State<_NewUserDialog> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _email = TextEditingController();
  bool _sendWelcomeEmail = false;

  @override
  void dispose() {
    _username.dispose();
    _firstName.dispose();
    _lastName.dispose();
    _email.dispose();
    super.dispose();
  }

  void _create() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      _NewUserDraft(
        username: _username.text.trim(),
        firstName: _firstName.text.trim(),
        lastName: _lastName.text.trim(),
        email: _email.text.trim(),
        sendWelcomeEmail: _sendWelcomeEmail,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      title: const Text('Create User'),
      content: SizedBox(
        width: 480,
        height:
            (MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom -
                    220)
                .clamp(180.0, 500.0)
                .toDouble(),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.person_add_alt_1_outlined, color: cs.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Create a Vaulton account. A temporary password appears once after creation.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text('Account', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              TextFormField(
                controller: _username,
                autofocus: true,
                textCapitalization: TextCapitalization.none,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  prefixIcon: Icon(Icons.alternate_email),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a username.'
                    : null,
              ),
              const SizedBox(height: 18),
              Text('Profile', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              TextFormField(
                controller: _firstName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'First Name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _lastName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Last Name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Email Address (Optional)',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (email.isNotEmpty &&
                      (!email.contains('@') ||
                          !email.split('@').last.contains('.'))) {
                    return 'Enter a valid email address.';
                  }
                  return null;
                },
                onChanged: (value) => setState(() {
                  if (value.trim().isEmpty) _sendWelcomeEmail = false;
                }),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Send Welcome Email'),
                subtitle: Text(
                  _email.text.trim().isEmpty
                      ? 'Add an email address to enable this option.'
                      : 'Send the account welcome message to this address.',
                ),
                value: _sendWelcomeEmail,
                onChanged: _email.text.trim().isEmpty
                    ? null
                    : (value) => setState(() => _sendWelcomeEmail = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _create,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Create User'),
        ),
      ],
    );
  }
}
