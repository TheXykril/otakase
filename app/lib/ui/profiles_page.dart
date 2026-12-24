import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/profiles.dart';
import 'components.dart';
import 'profile_chooser.dart';
import 'profile_lock.dart';
import 'device_status.dart';

/// One kanji from the profile marks font, or 誰. Decoration: it does not grow
/// with the reader's text size and screen readers skip it.
class ProfileKanji extends StatelessWidget {
  const ProfileKanji(
    this.kanji, {
    super.key,
    required this.size,
    required this.color,
  });
  final String kanji;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      kanji,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: 'NotoSerifJPMarks',
        fontWeight: FontWeight.w900,
        fontSize: size,
        height: 1,
        color: color,
      ),
    ),
  );
}

/// A person's square: their AniList or MAL picture, else their kanji on
/// their colour.
class ProfileMark extends StatelessWidget {
  const ProfileMark(this.profile, {super.key, required this.size});
  final Profile profile;
  final double size;
  @override
  Widget build(BuildContext context) => profile.avatar.isNotEmpty
      ? CoverImage(profile.avatar, width: size, height: size)
      : Container(
          width: size,
          height: size,
          color: Color(profile.color),
          alignment: Alignment.center,
          child: ProfileKanji(profile.mark, size: size * .62, color: bgDeep),
        );
}

/// [ProfileMark] on its own, away from a book.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar(this.profile, {super.key, this.size = 64});
  final Profile profile;
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(KageRadius.tag),
    child: ProfileMark(profile, size: size),
  );
}

class ProfilesPage extends StatefulWidget {
  const ProfilesPage({super.key, required this.manager, this.switcher = true});
  final ProfileManager manager;

  /// False when the chooser itself opened this page.
  final bool switcher;
  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  String? error;
  Future<void> action(Future<void> Function() run) async {
    if (error != null) setState(() => error = null);
    try {
      await run();
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  Future<ProfileUnlock?> authorize(Profile p) async =>
      p.locked ? requestProfileUnlock(context, widget.manager, p.id) : null;
  Future<void> edit(Profile? profile) async {
    ProfileUnlock? unlock;
    if (profile != null && widget.manager.asks(profile)) {
      unlock = await authorize(profile);
      if (unlock == null || !mounted) return;
    }
    if (!mounted) return;
    final value = await showDialog<({String name, int color, String mark})>(
      context: context,
      builder: (_) => _EditProfileDialog(
        profile: profile,
        index: widget.manager.profiles.length,
        mark: profile?.mark ?? widget.manager.nextMark,
        isTV: widget.manager.isTV,
      ),
    );
    if (value == null) return;
    if (profile == null) {
      await widget.manager.add(
        value.name,
        color: value.color,
        mark: value.mark,
      );
    } else {
      await widget.manager.edit(
        profile.id,
        name: value.name,
        color: value.color,
        mark: value.mark,
        unlock: unlock,
      );
    }
  }

  Future<void> setLock(Profile p) async {
    final unlock = await authorize(p);
    if (p.locked && unlock == null || !mounted) return;
    // A forgotten code was replaced on the way.
    if (widget.manager.profile(p.id).lockHash != p.lockHash) return;
    final code = await requestNewCode(context, widget.manager, p.id);
    if (code != null) await widget.manager.setLock(p.id, code, unlock: unlock);
  }

  Future<void> removeLock(Profile p) async {
    final unlock = await authorize(p);
    if (unlock != null) await widget.manager.removeLock(p.id, unlock: unlock);
  }

  Future<void> setAsks(Profile p, bool value) async {
    final unlock = value ? null : await authorize(p);
    if (!value && unlock == null) return;
    await widget.manager.setAsks(p.id, value, unlock: unlock);
  }

  Future<void> remove(Profile p) async {
    final unlock = await authorize(p);
    if (p.locked && unlock == null || !mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${p.name}?'),
        content: const Text(
          'This removes the profile’s accounts, history and settings from this device.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete profile'),
          ),
        ],
      ),
    );
    if (confirm == true) await widget.manager.delete(p.id, unlock: unlock);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.manager,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Profiles'),
        leading: const AppBackButton(),
        actions: [
          TopBarEnd(isTV: widget.manager.isTV),
          const SizedBox(width: 24),
        ],
      ),
      body: ListView(
        // A wide window keeps the list a readable width instead of
        // stretching every button edge to edge.
        padding: EdgeInsets.symmetric(
          vertical: widget.manager.isTV ? 48 : 20,
          horizontal: math.max(
            widget.manager.isTV ? 48 : 20,
            (MediaQuery.sizeOf(context).width - 760) / 2,
          ),
        ),
        children: [
          if (error != null) Text(error!, style: uiStyle(context, color: warn)),
          if (widget.switcher)
            FrameOutdent(
              child: AppButton(
                label: 'Switch profile',
                isTV: widget.manager.isTV,
                autofocus: true,
                onPressed: () => Navigator.push(
                  context,
                  OtakaseRoute<void>(
                    builder: (_) => ProfilesChooser(
                      manager: widget.manager,
                      canGoBack: true,
                    ),
                  ),
                ),
              ),
            ),
          PageSwitch(
            title: 'Ask on start',
            subtitle:
                'Show the profile picker when more than one profile exists.',
            isTV: widget.manager.isTV,
            autofocus: !widget.switcher,
            value: widget.manager.askOnStart,
            onChanged: widget.manager.setAskOnStart,
          ),
          for (final p in widget.manager.profiles)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ProfileAvatar(p, size: 48),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${p.name}${p.id == widget.manager.activeId ? ' · Current' : ''}',
                          style: uiStyle(
                            context,
                            size: 21,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FrameOutdent(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AppButton(
                          key: ValueKey('edit-profile-${p.id}'),
                          label: 'Edit',
                          isTV: widget.manager.isTV,
                          onPressed: () => action(() => edit(p)),
                        ),
                        AppButton(
                          key: ValueKey('lock-profile-${p.id}'),
                          label: p.locked ? 'Change code' : 'Set code',
                          isTV: widget.manager.isTV,
                          onPressed: () => action(() => setLock(p)),
                        ),
                        if (p.locked)
                          AppButton(
                            label: 'Remove code',
                            isTV: widget.manager.isTV,
                            onPressed: () => action(() => removeLock(p)),
                          ),
                        if (widget.manager.profiles.length > 1)
                          AppButton(
                            key: ValueKey('delete-profile-${p.id}'),
                            label: 'Delete',
                            isTV: widget.manager.isTV,
                            onPressed: () => action(() => remove(p)),
                          ),
                      ],
                    ),
                  ),
                  if (p.locked)
                    PageSwitch(
                      key: ValueKey('ask-profile-${p.id}'),
                      title: 'Ask for code on this ${deviceWord(context)}',
                      subtitle:
                          'Only this ${deviceWord(context)} changes. Your '
                          'other devices keep their own choice.',
                      isTV: widget.manager.isTV,
                      value: widget.manager.asks(p),
                      onChanged: (value) => action(() => setAsks(p, value)),
                    ),
                  const Divider(height: 24),
                ],
              ),
            ),
          FrameOutdent(
            child: AppButton(
              label: 'Add profile',
              isTV: widget.manager.isTV,
              onPressed: widget.manager.profiles.length < maxProfiles
                  ? () => action(() => edit(null))
                  : null,
            ),
          ),
          Text(
            '${widget.manager.profiles.length} of $maxProfiles profiles',
            style: uiStyle(context, size: 15, color: muted),
          ),
        ],
      ),
    ),
  );
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({
    this.profile,
    required this.index,
    required this.mark,
    required this.isTV,
  });
  final Profile? profile;
  final int index;

  /// The kanji it opens with.
  final String mark;
  final bool isTV;
  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController name;
  late int color;
  late String mark = widget.mark;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(
      text: widget.profile?.name ?? 'Profile ${widget.index + 1}',
    );
    color =
        widget.profile?.color ??
        profileColors[widget.index % profileColors.length];
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.profile == null ? 'Add profile' : 'Edit profile'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RemoteTextInput(
            isTV: widget.isTV,
            builder: (focus) => TextField(
              focusNode: focus,
              controller: name,
              maxLength: 32,
              autofocus: !widget.isTV,
              decoration: const InputDecoration(labelText: 'Profile name'),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (var i = 0; i < profileColors.length; i++)
                FocusBox(
                  isTV: widget.isTV,
                  onPressed: () => setState(() => color = profileColors[i]),
                  radius: KageRadius.full,
                  selected: color == profileColors[i],
                  semanticLabel: 'Profile colour ${i + 1}',
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(profileColors[i]),
                      border: Border.all(
                        color: color == profileColors[i]
                            ? fgBright
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    child: color == profileColors[i]
                        ? const Icon(LucideIcons.check, color: bgDeep)
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            widget.profile?.avatar.isNotEmpty == true
                ? 'Your AniList or MAL picture shows instead of the kanji.'
                : 'Kanji: ${profileMarks[mark] ?? ''}',
            textAlign: TextAlign.center,
            style: uiStyle(context, color: muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final MapEntry(key: kanji, value: meaning)
                  in profileMarks.entries)
                FocusBox(
                  key: ValueKey('mark-$kanji'),
                  isTV: widget.isTV,
                  radius: KageRadius.tag,
                  frameGap: 1,
                  onPressed: () => setState(() => mark = kanji),
                  selected: mark == kanji,
                  semanticLabel: meaning,
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: mark == kanji ? Color(color) : panelRaised,
                      borderRadius: BorderRadius.circular(KageRadius.tag),
                    ),
                    child: ProfileKanji(
                      kanji,
                      size: 28,
                      color: mark == kanji ? bgDeep : fg,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        autofocus: widget.isTV,
        onPressed: () {
          if (name.text.trim().isNotEmpty) {
            Navigator.pop(context, (
              name: name.text.trim(),
              color: color,
              mark: mark,
            ));
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}
