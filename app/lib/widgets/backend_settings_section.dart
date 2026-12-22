/// The settings that need a server: catering and the two kinds of sync.
library;

import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show E2ePassphraseButton;
import 'package:diet_guard_app/screens/settings_kuchnia.dart';
import 'package:diet_guard_app/services/sync_e2e.dart';
import 'package:material_ui/material_ui.dart';

/// Shown in the app, left out of the public browser build.
class BackendSettingsSection extends StatelessWidget {
  /// Creates the section.
  const BackendSettingsSection({
    required this.onSync,
    required this.onGitHub,
    super.key,
  });

  /// Opens the sync settings.
  final VoidCallback onSync;

  /// Opens the GitHub mirror settings.
  final VoidCallback onGitHub;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const KuchniaSettingsSection(),
      const SizedBox(height: 24),
      const Divider(),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(
          Icons.cloud_sync_outlined,
          semanticLabel: 'Sync settings',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onSync,
      ),
      // End-to-end encryption passphrase: closed lock while the last
      // sync found no usable key, so nothing syncs until it is set.
      ValueListenableBuilder<bool>(
        valueListenable: syncLocked,
        builder: (_, locked, _) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: E2ePassphraseButton(locked: locked),
        ),
      ),
      // Legacy mirror: muted tint marks it as the secondary path.
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          Icons.code,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          semanticLabel: 'Advanced sync (GitHub)',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onGitHub,
      ),
    ],
  );
}
