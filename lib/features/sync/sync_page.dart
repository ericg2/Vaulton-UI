import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../background/background_api.dart';
import '../../core/models.dart';
import '../../core/data_folder_encryption.dart';
import '../../core/providers.dart';
import '../../core/util.dart';
import '../../core/cron_picker.dart';
import '../../core/timezones.dart';
import '../../core/widgets.dart';
import '../../platform/desktop_window.dart';
import 'sync_models.dart';
import 'sync_service.dart';
import 'sync_source.dart';
import '../files/folder_picker.dart';

part 'sync_page_state.dart';

Widget _syncEditorHeading(BuildContext context, String title, String help) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleSmall),
        Text(
          help,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _SettingSwitch extends StatelessWidget {
  const _SettingSwitch({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        Transform.scale(
          scale: 0.82,
          child: Switch(value: value, onChanged: onChanged),
        ),
      ],
    ),
  );
}

/// A labelled path row (Source / Destination). Stacks the Browse button under the
/// text on narrow screens so nothing gets squeezed or cut off.
class _PathRow extends StatelessWidget {
  const _PathRow({
    required this.label,
    required this.value,
    required this.onBrowse,
  });
  final String label;
  final String value;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, c) {
        final narrow = c.maxWidth < 380;
        final text = Text(
          value,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        );
        final button = OutlinedButton.icon(
          onPressed: onBrowse,
          icon: const Icon(Icons.folder_open_outlined),
          label: const Text('Browse'),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: tt.titleSmall),
            const SizedBox(height: 4),
            if (narrow) ...[
              text,
              const SizedBox(height: 8),
              button,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: text),
                  const SizedBox(width: 10),
                  button,
                ],
              ),
          ],
        );
      },
    );
  }
}

class _RootWarning extends StatelessWidget {
  const _RootWarning();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.error, width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: cs.error, shape: BoxShape.circle),
            child: Icon(
              Icons.priority_high_rounded,
              size: 18,
              color: cs.onError,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Root Folder Selected',
                  style: tt.titleSmall?.copyWith(
                    color: cs.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'This syncs to the data folder root. Files outside your source may be overwritten or deleted. '
                  'Choose a subfolder unless you intend to sync everything.',
                  style: tt.bodySmall?.copyWith(
                    color: cs.onErrorContainer,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SyncPage extends ConsumerStatefulWidget {
  const SyncPage({super.key, this.settingsSyncId});

  final String? settingsSyncId;
  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}
