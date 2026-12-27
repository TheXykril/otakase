import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_updates.dart';
import 'components.dart';
import 'update_page.dart';
import '../words/words.dart';

/// The version in About & updates: what is installed, a check on request,
/// and the way to an update's own page.
class AppUpdatePanel extends StatefulWidget {
  const AppUpdatePanel({
    super.key,
    required this.updates,
    required this.isTV,
    required this.autoCheck,
    required this.onOpen,
  });
  final AppUpdates updates;
  final VoidCallback onOpen;
  final bool isTV, autoCheck;
  @override
  State<AppUpdatePanel> createState() => _AppUpdatePanelState();
}

class _AppUpdatePanelState extends State<AppUpdatePanel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.autoCheck && widget.updates.phase == UpdatePhase.idle) {
        unawaited(widget.updates.check());
      } else if (widget.updates.installed == null) {
        unawaited(widget.updates.loadInstalled());
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.updates,
    builder: (context, _) {
      final updates = widget.updates;
      final phase = updates.phase;
      final message = switch (phase) {
        UpdatePhase.idle => updates.platform.idleText,
        UpdatePhase.checking => tr('Checking for updates…'),
        UpdatePhase.current =>
          isDevBuild(updates.installed) && !updates.devBuilds
              ? tr(
                  'You are on a dev build. The next stable release replaces it.',
                )
              : tr('Your app is up to date.'),
        UpdatePhase.unpublished => tr(
          'No in-app update has been published yet.',
        ),
        UpdatePhase.downloading => tr('Downloading the update · {progress}', {
          'progress': updateWord(updates),
        }),
        _ when updates.available =>
          updates.update!.isDev
              ? tr('Dev build {name} is out.', {'name': updates.update!.name})
              : tr('Otakase {name} is out.', {'name': updates.update!.name}),
        _ => updates.error ?? tr('Update failed. Please retry.'),
      };
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Otakase', style: uiStyle(context, weight: FontWeight.w600)),
            if (updates.installed case final installed?)
              Text(
                tr('Installed: {label}', {'label': installed.label}),
                style: uiStyle(context, size: 15, color: muted),
              ),
            const SizedBox(height: 12),
            Text(message, style: uiStyle(context)),
            const SizedBox(height: 16),
            if (updates.available)
              AppButton(
                key: const Key('see-update'),
                label: tr("See what's new and update"),
                icon: LucideIcons.download,
                filled: true,
                isTV: widget.isTV,
                autofocus: widget.isTV,
                onPressed: widget.onOpen,
              )
            else if (phase == UpdatePhase.checking)
              AppButton(
                key: const Key('cancel-update'),
                label: tr('Cancel'),
                isTV: widget.isTV,
                autofocus: widget.isTV,
                onPressed: updates.cancel,
              )
            else
              AppButton(
                key: const Key('check-update'),
                label: tr('Check for updates'),
                icon: LucideIcons.refreshCw,
                isTV: widget.isTV,
                autofocus: widget.isTV,
                onPressed: updates.check,
              ),
          ],
        ),
      );
    },
  );
}
