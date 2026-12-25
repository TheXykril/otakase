import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_updates.dart';
import '../data/release_notes.dart';
import '../desktop/desktop_updates.dart';
import '../desktop/open_link.dart';
import '../services.dart';
import 'components.dart';
import 'device_status.dart';
import 'seal.dart';

Future<void> openUpdate(
  BuildContext context,
  AppServices services,
  bool isTV,
) => openSubPage<void>(
  context,
  UpdatePage(updates: services.updates, isTV: isTV),
  isTV: isTV,
  label: 'Update',
);

String _megabytes(int bytes) => (bytes / 1024 / 1024).toStringAsFixed(0);

/// What a waiting update says in one or two words, on the button that opens
/// its page.
String updateWord(AppUpdates updates) => switch (updates.phase) {
  UpdatePhase.downloading => '${((updates.progress ?? 0) * 100).floor()}%',
  UpdatePhase.installing => 'Installing',
  _ when updates.downloaded => 'Install',
  _ => 'Update',
};

/// A new version: what it brings, and one button that downloads and
/// installs it.
class UpdatePage extends StatelessWidget {
  const UpdatePage({super.key, required this.updates, required this.isTV});
  final AppUpdates updates;
  final bool isTV;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: const AppBackButton(),
      title: const Text('Update'),
      actions: [
        TopBarEnd(isTV: isTV),
        const SizedBox(width: 16),
      ],
    ),
    body: UpdateView(updates: updates, isTV: isTV),
  );
}

class UpdateView extends StatefulWidget {
  const UpdateView({super.key, required this.updates, required this.isTV});
  final AppUpdates updates;
  final bool isTV;
  @override
  State<UpdateView> createState() => _UpdateViewState();
}

class _UpdateViewState extends State<UpdateView> with WidgetsBindingObserver {
  AppUpdates get updates => widget.updates;
  bool get isTV => widget.isTV;

  /// Read once per version, not on every step of the download.
  String? _read;
  List<ReleaseNoteGroup> _notes = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!updates.available) {
        unawaited(updates.check());
      } else if (updates.installed == null) {
        unawaited(updates.loadInstalled());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(updates.resume());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void start() => unawaited(updates.updateNow(here: () => mounted));

  List<ReleaseNoteGroup> notesOf(AppUpdate? update) {
    final text = update?.notes ?? '';
    if (text != _read) {
      _read = text;
      _notes = releaseNotes(text);
    }
    return _notes;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) {
      final update = updates.available ? updates.update : null;
      final notes = notesOf(update);
      return ListView(
        padding: EdgeInsets.fromLTRB(
          KageSpace.s5,
          KageSpace.s2,
          KageSpace.s5,
          MediaQuery.paddingOf(context).bottom + KageSpace.s6,
        ),
        children: [
          heading(update),
          const SizedBox(height: KageSpace.s5),
          ...state(update),
          if (notes.isNotEmpty) ...[
            const GroupHeading(
              "What's new",
              padding: EdgeInsets.only(top: KageSpace.s6, bottom: KageSpace.s2),
            ),
            for (final group in notes) ...[
              if (group.heading.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(
                    top: KageSpace.s4,
                    bottom: KageSpace.s1,
                  ),
                  child: Text(
                    group.heading,
                    style: roleStyle(
                      context,
                      TextRole.heading,
                      color: context.accentText,
                    ),
                  ),
                ),
              for (final note in group.notes) change(note),
            ],
          ],
        ],
      );
    },
  );

  Widget heading(AppUpdate? update) {
    final installed = updates.installed;
    return Row(
      children: [
        OtakaseSeal(size: isTV ? 64 : 56),
        const SizedBox(width: KageSpace.s4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                update == null ? 'Otakase' : 'Otakase ${update.name}',
                style: roleStyle(context, TextRole.title),
              ),
              const SizedBox(height: KageSpace.s1),
              Text(
                [
                  if (installed != null) 'You have ${installed.name}',
                  if (update != null) '${_megabytes(update.size)} MB',
                  if (update?.published case final day?)
                    MaterialLocalizations.of(context).formatMediumDate(day),
                ].join(' · '),
                style: roleStyle(context, TextRole.meta),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// What is going on, and what the viewer can do about it.
  List<Widget> state(AppUpdate? update) {
    final phase = updates.phase;
    final platform = updates.platform;
    final text = switch (phase) {
      UpdatePhase.idle || UpdatePhase.checking => 'Checking for updates…',
      UpdatePhase.current => 'Your app is up to date.',
      UpdatePhase.unpublished => 'No in-app update has been published yet.',
      UpdatePhase.available => platform.footnote,
      UpdatePhase.downloading =>
        'You can go on watching. If you leave this page, the update waits '
            'for you to install it.',
      UpdatePhase.ready => platform.readyText,
      UpdatePhase.permission => permissionText,
      UpdatePhase.installing => platform.installingText,
      UpdatePhase.installer => installerText,
      UpdatePhase.manual => updates.manualReason ?? '',
      UpdatePhase.failed => updates.error ?? 'Update failed. Please retry.',
    };
    final working =
        phase == UpdatePhase.checking || phase == UpdatePhase.installing;
    return [
      if (phase == UpdatePhase.downloading && update != null) ...[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: KageSpace.s3,
          children: [
            Text(
              'Downloading · ${updateWord(updates)}',
              style: roleStyle(context, TextRole.label),
            ),
            Text(
              '${_megabytes(updates.received)} of '
              '${_megabytes(update.size)} MB',
              style: roleStyle(context, TextRole.meta),
            ),
          ],
        ),
        const SizedBox(height: KageSpace.s2),
        ClipRRect(
          borderRadius: BorderRadius.circular(KageRadius.track),
          child: LinearProgressIndicator(
            value: updates.progress,
            minHeight: 6,
            color: context.accent,
            backgroundColor: line,
            semanticsLabel: 'Update download',
          ),
        ),
        const SizedBox(height: KageSpace.s3),
      ],
      if (working) ...[
        const WorkingLine(label: 'Update'),
        const SizedBox(height: KageSpace.s3),
      ],
      Text(
        text,
        style: uiStyle(
          context,
          color: phase == UpdatePhase.failed ? context.accentText : muted,
        ),
      ),
      const SizedBox(height: KageSpace.s4),
      if (phase == UpdatePhase.manual)
        FrameOutdent(
          child: AppButton(
            key: const Key('open-update-page'),
            label: 'Open download page',
            icon: LucideIcons.externalLink,
            filled: true,
            isTV: isTV,
            autofocus: isTV,
            onPressed: () => openInBrowser(DesktopUpdatePlatform.downloadPage),
          ),
        )
      else if (phase == UpdatePhase.downloading ||
          phase == UpdatePhase.checking)
        FrameOutdent(
          child: AppButton(
            key: const Key('cancel-update'),
            label: 'Cancel',
            isTV: isTV,
            autofocus: isTV,
            onPressed: updates.cancel,
          ),
        )
      else if (!updates.busy && update != null)
        FrameOutdent(
          child: AppButton(
            key: const Key('install-update'),
            label: updates.downloaded ? platform.installLabel : 'Update now',
            icon: updates.downloaded
                ? LucideIcons.packageCheck
                : LucideIcons.download,
            filled: true,
            isTV: isTV,
            autofocus: isTV,
            onPressed: start,
          ),
        )
      else if (!updates.busy)
        FrameOutdent(
          child: AppButton(
            key: const Key('check-update'),
            label: 'Check for updates',
            icon: LucideIcons.refreshCw,
            isTV: isTV,
            autofocus: isTV,
            onPressed: updates.check,
          ),
        ),
    ];
  }

  Widget change(ReleaseNote note) {
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: KageSpace.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (note.title.isNotEmpty)
            Text(note.title, style: uiStyle(context, weight: FontWeight.w600)),
          if (note.text.isNotEmpty)
            Text(note.text, style: uiStyle(context, color: muted)),
        ],
      ),
    );
    // A remote scrolls by moving the focus, so each change takes it.
    return isTV
        ? FocusBox(
            isTV: true,
            radius: KageRadius.tile,
            button: false,
            onPressed: () {},
            child: SizedBox(width: double.infinity, child: body),
          )
        : body;
  }
}

const permissionText =
    'Allow Otakase to install updates in Android settings, then return here.';
const installerText = 'Confirm the update in the Android installer.';

/// The button for a waiting update, beside the tabs on a TV and a computer.
class UpdateSign extends StatelessWidget {
  const UpdateSign({super.key, required this.updates});
  final AppUpdates updates;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: KageSpace.s3, vertical: 6),
    decoration: BoxDecoration(
      color: context.accent,
      borderRadius: BorderRadius.circular(KageRadius.button),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          updates.downloaded ? LucideIcons.packageCheck : LucideIcons.download,
          size: 18,
          color: fgBright,
        ),
        const SizedBox(width: KageSpace.s2),
        Text(
          updateWord(updates),
          style: uiStyle(
            context,
            weight: FontWeight.w600,
            color: fgBright,
            height: 1.2,
          ),
        ),
      ],
    ),
  );
}

/// A phone's line about a new version, above the tabs until it is opened or
/// closed.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({
    super.key,
    required this.update,
    required this.onOpen,
    required this.onClose,
  });
  final AppUpdate update;
  final VoidCallback onOpen, onClose;
  @override
  Widget build(BuildContext context) => Material(
    key: const Key('update-banner'),
    color: panelRaised,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(KageRadius.panel),
      side: const BorderSide(color: line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Semantics(
      container: true,
      button: true,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(KageSpace.s2),
          child: Row(
            children: [
              const SizedBox(width: KageSpace.s1),
              const OtakaseSeal(size: 36),
              const SizedBox(width: KageSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Otakase ${update.name} is out',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: uiStyle(
                        context,
                        size: 15,
                        weight: FontWeight.w600,
                        color: fgBright,
                      ),
                    ),
                    Text(
                      "See what's new and update",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: uiStyle(
                        context,
                        size: 15,
                        color: context.accentText,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('update-banner-close'),
                tooltip: 'Not now',
                icon: const Icon(LucideIcons.x, size: 20, color: muted),
                onPressed: onClose,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
