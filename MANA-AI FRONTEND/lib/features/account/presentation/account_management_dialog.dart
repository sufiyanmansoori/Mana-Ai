import 'package:flutter/material.dart';

import '../data/account_management_api_data_source.dart';

class AccountManagementDialog extends StatefulWidget {
  const AccountManagementDialog({
    required this.dataSource,
    super.key,
  });

  final AccountManagementApiDataSource dataSource;

  @override
  State<AccountManagementDialog> createState() =>
      _AccountManagementDialogState();
}

class _AccountManagementDialogState extends State<AccountManagementDialog> {
  late Future<AccountProfile> _profile;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _profile = widget.dataSource.load();
  }

  Future<void> _resetPreferences() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset preferences?'),
        content: const Text(
          'Your saved language, theme, and default model preferences will be '
          'restored to their defaults.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _statusMessage = null;
      _profile = _resetAndReload();
    });
  }

  Future<AccountProfile> _resetAndReload() async {
    await widget.dataSource.resetPreferences();
    if (mounted) setState(() => _statusMessage = 'Preferences were reset.');
    return widget.dataSource.load();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.manage_accounts_outlined),
      title: const Text('Account management'),
      content: SizedBox(
        width: 380,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.6,
          ),
          child: SingleChildScrollView(
            child: FutureBuilder<AccountProfile>(
              future: _profile,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    heightFactor: 2,
                    child: CircularProgressIndicator(),
                  );
                }
                if (snapshot.hasError) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        snapshot.error.toString(),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () {
                            setState(() {
                              _profile = widget.dataSource.load();
                            });
                          },
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  );
                }

                final profile = snapshot.data!;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.check_circle, color: Colors.green, size: 18),
                        SizedBox(width: 8),
                        Text('Connected to Mana AI backend'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _AccountDetail(label: 'Session', value: profile.subject),
                    _AccountDetail(label: 'Language', value: profile.locale),
                    _AccountDetail(label: 'Theme', value: profile.themeMode),
                    _AccountDetail(
                      label: 'Default model',
                      value: profile.defaultModel,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'This is a local development session. Sign-up, password '
                      'management, and cloud accounts are not enabled here.',
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _statusMessage!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _resetPreferences,
                        child: const Text('Reset preferences'),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _AccountDetail extends StatelessWidget {
  const _AccountDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 105,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }
}
