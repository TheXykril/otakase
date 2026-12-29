import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/festival.dart' show Mask;
import '../data/profiles.dart';
import '../desktop/desktop_core.dart';
import 'components.dart';
import 'festival_art.dart' show MaskFace;
import 'gold.dart';
import 'profile_books.dart' show BoundInGold;
import 'profile_chooser.dart';
import 'profile_lock.dart';
import 'profile_look.dart';
import 'top_line.dart';
import '../words/words.dart';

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

/// What a person's book shows of them: the mask they wear from the night
/// market, else their kanji, [size] high.
class ProfileFace extends StatelessWidget {
  const ProfileFace(
    this.profile, {
    super.key,
    required this.size,
    required this.color,
  });
  final Profile profile;
  final double size;

  /// The kanji's.
  final Color color;
  @override
  Widget build(BuildContext context) => switch (Mask.named(profile.mask)) {
    final mask? => MaskFace(mask, size: size * 1.32),
    _ => ProfileKanji(profile.mark, size: size, color: color),
  };
}

/// A person's square: their AniList or MAL picture, else their mask or kanji
/// on their colour, or on the gold that a golden book has under all of it. A
/// mask hangs over the corner of a picture.
class ProfileMark extends StatelessWidget {
  const ProfileMark(this.profile, {super.key, required this.size});
  final Profile profile;
  final double size;
  @override
  Widget build(BuildContext context) {
    if (profile.avatar.isEmpty) {
      return Container(
        width: size,
        height: size,
        color: BoundInGold.of(context) ? null : Color(profile.color),
        alignment: Alignment.center,
        child: ProfileFace(profile, size: size * .62, color: bgDeep),
      );
    }
    final picture = CoverImage(profile.avatar, width: size, height: size);
    final mask = Mask.named(profile.mask);
    if (mask == null) return picture;
    return Stack(
      children: [
        picture,
        Positioned(
          right: 0,
          bottom: 0,
          child: MaskFace(mask, size: size * .56),
        ),
      ],
    );
  }
}

/// [ProfileMark] on its own, away from a book.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar(
    this.profile, {
    super.key,
    this.size = 64,
    this.gold = false,
  });
  final Profile profile;
  final double size;
  final bool gold;
  @override
  Widget build(BuildContext context) {
    final mark = ProfileMark(profile, size: size);
    return ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.tag),
      child: gold ? BoundInGold(true, child: GoldCloth(child: mark)) : mark,
    );
  }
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

  /// The book whose pages show: what can be done with that profile.
  late String? open = widget.manager.activeId;
  bool get tv => widget.manager.isTV;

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
  Future<void> edit(Profile profile) async {
    ProfileUnlock? unlock;
    if (widget.manager.asks(profile)) {
      unlock = await authorize(profile);
      if (unlock == null || !mounted) return;
    }
    if (!mounted) return;
    final value = await showDialog<_ProfileEdit>(
      context: context,
      builder: (_) => _EditProfileDialog(
        profile: profile,
        picture: widget.manager.accountPicture(profile),
        gilded: widget.manager.gilded(profile),
        isTV: widget.manager.isTV,
      ),
    );
    if (value == null) return;
    await widget.manager.edit(
      profile.id,
      name: value.name,
      color: value.color,
      mark: value.mark,
      picture: value.picture,
      plain: value.plain,
      unlock: unlock,
    );
    if (!value.masked) await widget.manager.wear(profile.id, null);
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
        title: Text(tr('Delete {name}?', {'name': p.name})),
        content: Text(
          tr(
            'This removes the profile’s accounts, history and settings from this device.',
          ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete profile')),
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
      appBar: PageBar(isTV: widget.manager.isTV),
      body: ListView(
        // A wide window keeps the list a readable width instead of
        // stretching every button edge to edge.
        padding: SubPanelScope.of(context)
            ? pagePadding(context)
            : EdgeInsets.symmetric(
                    horizontal: math.max(
                      widget.manager.isTV ? 48 : 20,
                      (MediaQuery.sizeOf(context).width - 760) / 2,
                    ),
                  ) +
                  EdgeInsets.only(top: 8, bottom: contentBottom(context)),
        children: [
          PageHeading(tr('Profiles'), '人'),
          const SizedBox(height: 12),
          if (error != null) Text(error!, style: uiStyle(context, color: warn)),
          if (widget.switcher) ...[
            FrameOutdent(
              child: AppButton(
                label: tr('Switch profile'),
                icon: LucideIcons.users,
                isTV: tv,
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
            const SizedBox(height: 20),
          ],
          for (final p in widget.manager.profiles)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _book(p),
            ),
          _addBook(),
          const SizedBox(height: 20),
          PageSwitch(
            title: tr('Ask on start'),
            subtitle: tr(
              'Show the profile picker when more than one profile exists.',
            ),
            isTV: tv,
            value: widget.manager.askOnStart,
            onChanged: widget.manager.setAskOnStart,
          ),
        ],
      ),
    ),
  );

  /// A profile as a lying book. Pressing it opens its pages below.
  Widget _book(Profile p) {
    final opened = p.id == open, golden = widget.manager.golden(p);
    final size = tv && !isDesktop ? 84.0 : 72.0;
    final caption = [
      if (p.id == widget.manager.activeId) trAs('profile', 'Current'),
      if (p.locked) tr('Locked with a code'),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FrameOutdent(
          by: 4,
          child: FocusBox(
            key: ValueKey('manage-profile-${p.id}'),
            isTV: tv,
            autofocus: !widget.switcher && p.id == widget.manager.activeId,
            radius: KageRadius.spine,
            frameGap: 2,
            semanticLabel: [p.name, if (caption.isNotEmpty) caption].join('\n'),
            semanticHint: opened ? tr('Close') : tr('Show what can be changed'),
            onPressed: () => setState(() => open = opened ? null : p.id),
            child: BookTile(
              isTV: tv,
              height: size,
              bandWidth: size,
              band: BoundInGold(golden, child: ProfileMark(p, size: size)),
              bandColor: Color(p.color),
              edge: Color(p.color),
              gold: golden,
              title: p.name,
              caption: caption,
              trailing: Icon(
                opened ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                color: golden ? bgDeep : muted,
              ),
            ),
          ),
        ),
        if (opened)
          Container(
            margin: EdgeInsets.only(left: size - 3, right: 12),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: panel,
              border: Border(
                left: BorderSide(
                  color: golden ? sealGold : Color(p.color),
                  width: 3,
                ),
              ),
              borderRadius: const BorderRadius.only(
                bottomRight: Radius.circular(KageRadius.thumb),
              ),
            ),
            child: Column(children: _pages(p)),
          ),
      ],
    );
  }

  List<Widget> _pages(Profile p) => [
    AppRow(
      key: ValueKey('edit-profile-${p.id}'),
      icon: LucideIcons.pencil,
      title: tr('Edit'),
      subtitle: tr('Name, kanji and colour'),
      isTV: tv,
      onTap: () => action(() => edit(p)),
    ),
    AppRow(
      key: ValueKey('lock-profile-${p.id}'),
      icon: LucideIcons.lock,
      title: p.locked ? tr('Change code') : tr('Set code'),
      isTV: tv,
      onTap: () => action(() => setLock(p)),
    ),
    if (p.locked) ...[
      AppRow(
        icon: LucideIcons.lockOpen,
        title: tr('Remove code'),
        isTV: tv,
        onTap: () => action(() => removeLock(p)),
      ),
      AppRow(
        key: ValueKey('ask-profile-${p.id}'),
        icon: LucideIcons.keyRound,
        title: tr('Ask for code on this {device}', {
          'device': deviceWord(context),
        }),
        subtitle: tr(
          'Only this {device} changes. Your other devices keep their own choice.',
          {'device': deviceWord(context)},
        ),
        isTV: tv,
        toggle: widget.manager.asks(p),
        onTap: () => action(() => setAsks(p, !widget.manager.asks(p))),
      ),
    ],
    if (widget.manager.profiles.length > 1)
      AppRow(
        key: ValueKey('delete-profile-${p.id}'),
        icon: LucideIcons.trash2,
        title: tr('Delete'),
        danger: true,
        isTV: tv,
        onTap: () => action(() => remove(p)),
      ),
  ];

  /// The gap on the shelf for one more book.
  Widget _addBook() {
    final count = widget.manager.profiles.length;
    final room = count < maxProfiles;
    final size = tv && !isDesktop ? 84.0 : 72.0;
    return FocusBox(
      key: const Key('add-profile'),
      isTV: tv,
      radius: KageRadius.spine,
      frameGap: 2,
      onPressed: room ? () => action(widget.manager.addForSetup) : null,
      child: BookTile(
        isTV: tv,
        height: size,
        bandWidth: size,
        band: Icon(
          LucideIcons.plus,
          size: 28,
          color: room ? context.accentText : disabled,
        ),
        title: tr('Add profile'),
        caption: tr('{count} of {most} profiles', {
          'count': count,
          'most': maxProfiles,
        }),
      ),
    );
  }
}

typedef _ProfileEdit = ({
  String name,
  int color,
  String mark,
  bool picture,
  bool plain,
  bool masked,
});

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({
    required this.profile,
    required this.picture,
    required this.gilded,
    required this.isTV,
  });
  final Profile profile;

  /// Whether its book can be golden.
  final bool gilded;

  /// The Discord or Google picture of the profile's account.
  final String picture;
  final bool isTV;
  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final name = TextEditingController(text: widget.profile.name);
  late int color = widget.profile.color;
  late String mark = widget.profile.mark;
  late bool picture = widget.profile.picture;
  late bool plain = widget.profile.plain;
  late final mask = Mask.named(widget.profile.mask);
  bool masked = true;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Edit profile')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RemoteTextInput(
            isTV: widget.isTV,
            builder: (focus, resting) => TextField(
              focusNode: focus,
              readOnly: resting,
              controller: name,
              maxLength: 32,
              autofocus: !widget.isTV,
              decoration: InputDecoration(labelText: tr('Profile name')),
            ),
          ),
          const SizedBox(height: 12),
          ProfileLook(
            isTV: widget.isTV,
            alignment: WrapAlignment.center,
            color: color,
            mark: mark,
            picture: widget.picture,
            pictured: picture,
            note: widget.profile.avatar.isNotEmpty && !widget.profile.picture
                ? tr('Your AniList or MAL picture shows instead of the kanji.')
                : null,
            golden: widget.gilded && !plain,
            onGold: widget.gilded ? () => setState(() => plain = false) : null,
            onColor: (value) => setState(() {
              color = value;
              if (widget.gilded) plain = true;
            }),
            onMark: (value) => setState(() {
              mark = value;
              picture = false;
            }),
            onPicture: () => setState(() => picture = true),
          ),
          if (mask case final mask? when masked)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  MaskFace(mask, size: 48),
                  AppButton(
                    key: const Key('mask-off'),
                    label: tr('Take the mask off'),
                    isTV: widget.isTV,
                    onPressed: () => setState(() => masked = false),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      TextButton(
        autofocus: widget.isTV,
        onPressed: () {
          if (name.text.trim().isNotEmpty) {
            Navigator.pop(context, (
              name: name.text.trim(),
              color: color,
              mark: mark,
              picture: picture,
              plain: plain,
              masked: masked,
            ));
          }
        },
        child: Text(tr('Save')),
      ),
    ],
  );
}
