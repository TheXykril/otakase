// Your window: the curtain of this profile, its code for friends, and who is
// on its street.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart' show errorMessage;
import '../data/app_links.dart';
import '../data/app_log.dart';
import '../data/lit_windows.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../host.dart';
import '../services.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'friend_code.dart';
import 'lit_windows_page.dart' show AskStrip;
import 'profile_books.dart' show BooksHeader;
import 'window_art.dart';

/// Asks whoever has [code] to be a friend, once the person here says so.
Future<void> askFriend(
  BuildContext context,
  AppServices services,
  String code,
) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Ask ${sayCode(code)} to be your friend?'),
      content: const Text(
        'Once they say yes, you see each other’s windows. Yours shows '
        'nothing while its curtain is closed.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Ask'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  try {
    final said = await sendCode(services.litWindows, code);
    if (context.mounted) communityMessage(context, said);
  } catch (e) {
    logCaught('lit_windows', e);
    if (context.mounted) communityMessage(context, errorMessage(e));
  }
}

class YourWindowPage extends StatefulWidget {
  const YourWindowPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;

  @override
  State<YourWindowPage> createState() => _YourWindowPageState();
}

class _YourWindowPageState extends State<YourWindowPage> {
  LitWindows get windows => widget.services.litWindows;
  bool get wide => widget.isTV || isDesktop;

  /// A TV cannot share: its code is scanned or said.
  bool get shares => isDesktop || !widget.isTV;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    windows.addListener(changed);
  }

  @override
  void dispose() {
    windows.removeListener(changed);
    super.dispose();
  }

  void changed() {
    if (mounted) setState(() {});
  }

  void say(String text) => communityMessage(context, text);

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      logCaught('lit_windows', e);
      if (mounted) say(errorMessage(e));
    }
    if (mounted) setState(() => busy = false);
  }

  Uri link(Street street) => friendLink(street.code);

  Future<void> share(Street street) async {
    final text =
        'Be my friend in Otakase, my code is ${sayCode(street.code)}: '
        '${link(street)}';
    if (Host.android) {
      try {
        await _device.invokeMethod<void>('shareText', {'text': text});
        return;
      } catch (caught) {
        logCaught('lit_windows', caught);
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) say('Copied. Send it to a friend.');
  }

  static const _device = MethodChannel('otakase/device');

  Future<void> newCode() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Get a new code?'),
        content: const Text(
          'Nobody can use the old one any more. Your friends stay.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('New code'),
          ),
        ],
      ),
    );
    if (yes == true) await run(windows.newCode);
  }

  Future<void> part(Neighbour who, {required bool friend}) async {
    if (!friend) return run(() => windows.part(who));
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Take ${who.name} off your street?'),
        content: const Text('You no longer see each other’s windows.'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Take off'),
          ),
        ],
      ),
    );
    if (yes == true) await run(() => windows.part(who));
  }

  Widget curtain(Street street, double width) => Center(
    child: CurtainWindow(open: street.open, width: width),
  );

  Widget choice(
    Street street, {
    required bool open,
    required String title,
    required String more,
  }) {
    final chosen = street.open == open;
    return FocusBox(
      key: Key(open ? 'curtain-open' : 'curtain-closed'),
      isTV: widget.isTV,
      autofocus: chosen && widget.isTV,
      radius: KageRadius.thumb,
      selected: chosen,
      onPressed: chosen || busy
          ? () {}
          : () => unawaited(run(() => windows.setOpen(open))),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: chosen ? StreetColors.picked : panel,
          border: Border.all(color: chosen ? StreetColors.light : line),
          borderRadius: BorderRadius.circular(KageRadius.thumb),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: roleStyle(
                      context,
                      TextRole.heading,
                      color: fgBright,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(more, style: roleStyle(context, TextRole.meta)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Icon(
              LucideIcons.check,
              size: wide ? 26 : 22,
              color: chosen ? StreetColors.light : shadeClear,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> choices(Street street) => [
    choice(
      street,
      open: false,
      title: 'Curtain closed',
      more: 'Nobody sees that you watch. This is how it starts.',
    ),
    choice(
      street,
      open: true,
      title: 'Open for friends',
      more: 'They see the title and can sit down with you.',
    ),
  ];

  Widget part_(String kanji, String title) => Heading(
    child: Row(
      children: [
        KanjiMark(kanji, size: wide ? 34 : 30),
        const SizedBox(width: 12),
        Expanded(child: Text(title, style: roleStyle(context, TextRole.title))),
      ],
    ),
  );

  Widget code(Street street) => Semantics(
    label: 'Your code is ${sayCode(street.code)}',
    child: ExcludeSemantics(
      child: Container(
        key: const Key('friend-code'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        decoration: BoxDecoration(
          color: panel,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(KageRadius.thumb),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: FriendCodeMark(street.code, size: wide ? 46 : 42),
            ),
            const SizedBox(height: 8),
            Text(
              sayCode(street.code),
              style: roleStyle(context, TextRole.meta),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> codeButtons(Street street) => [
    if (shares)
      AppButton(
        key: const Key('share-code'),
        label: isDesktop ? 'Copy my link' : 'Share my code',
        icon: isDesktop ? LucideIcons.copy : LucideIcons.share2,
        filled: true,
        isTV: widget.isTV,
        onPressed: () => unawaited(share(street)),
      ),
    AppButton(
      key: const Key('type-code'),
      label: 'Type a friend’s code',
      variant: ButtonVariant.secondary,
      isTV: widget.isTV,
      onPressed: () => unawaited(typeCode()),
    ),
    AppButton(
      key: const Key('new-code'),
      label: 'New code',
      variant: ButtonVariant.text,
      isTV: widget.isTV,
      onPressed: busy ? null : () => unawaited(newCode()),
    ),
  ];

  Future<void> typeCode() async {
    final said = await showDialog<String>(
      context: context,
      builder: (_) => FriendCodeDialog(windows: windows, isTV: widget.isTV),
    );
    if (said != null && mounted) say(said);
  }

  List<Widget> asks(Street street) => [
    for (final who in street.asks) ...[
      AskStrip(windows: windows, who: who, isTV: widget.isTV),
      const SizedBox(height: KageSpace.s4),
    ],
  ];

  List<Widget> people(Street street) => [
    if (street.friends.isNotEmpty || street.waiting.isNotEmpty) ...[
      const SizedBox(height: KageSpace.s3),
      part_('灯', 'On your street'),
      const SizedBox(height: KageSpace.s2),
      for (final (who, friend) in [
        for (final who in street.friends) (who, true),
        for (final who in street.waiting) (who, false),
      ])
        Padding(
          key: ValueKey('person-${who.id}'),
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DoorPlate(who, lit: friend, size: wide ? 28 : 24),
                    if (!friend)
                      Text(
                        'Has not answered yet',
                        style: roleStyle(context, TextRole.meta),
                      ),
                  ],
                ),
              ),
              AppButton(
                label: friend ? 'Take ${who.name} off' : 'Take back',
                icon: LucideIcons.x,
                iconOnly: true,
                variant: ButtonVariant.text,
                isTV: widget.isTV,
                onPressed: busy
                    ? null
                    : () => unawaited(part(who, friend: friend)),
              ),
            ],
          ),
        ),
    ],
  ];

  Widget words() => Text(
    'Give them your code, or scan theirs. No Discord needed.',
    style: roleStyle(context, TextRole.body, color: muted),
  );

  Widget phonePage(Street street) => LayoutBuilder(
    builder: (context, box) => ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        const PageHeading('Your window', '窓'),
        const SizedBox(height: KageSpace.s4),
        ...asks(street),
        curtain(street, math.min(308, box.maxWidth - 60)),
        const SizedBox(height: KageSpace.s5),
        FrameOutdent(
          child: Column(
            children: [
              for (final (i, choice) in choices(street).indexed) ...[
                if (i > 0) const SizedBox(height: 4),
                choice,
              ],
            ],
          ),
        ),
        const SizedBox(height: KageSpace.s5),
        part_('友', 'Add a friend'),
        const SizedBox(height: KageSpace.s3),
        words(),
        const SizedBox(height: KageSpace.s4),
        code(street),
        const SizedBox(height: KageSpace.s3),
        FrameOutdent(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: codeButtons(street),
          ),
        ),
        const SizedBox(height: KageSpace.s3),
        ...people(street),
      ],
    ),
  );

  Widget widePage(Street street) => LayoutBuilder(
    builder: (context, box) {
      const gap = 64.0;
      final half = (box.maxWidth - desktopSide * 2 - gap) / 2;
      final code = Row(
        children: [
          Expanded(child: this.code(street)),
          const SizedBox(width: KageSpace.s4),
          Semantics(
            label: 'QR code with your code, for the camera of a phone',
            image: true,
            child: ColoredBox(
              color: qrPaper,
              child: QrImageView(
                data: '${link(street)}',
                size: 132,
                padding: const EdgeInsets.all(8),
              ),
            ),
          ),
        ],
      );
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(desktopSide, 0, desktopSide, 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FocusTraversalGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const PageHeading('Your window', '窓'),
                    const SizedBox(height: KageSpace.s5),
                    curtain(street, math.min(400, half * .8)),
                    const SizedBox(height: KageSpace.s5),
                    FrameOutdent(
                      child: Column(
                        children: [
                          for (final choice in choices(street)) ...[
                            choice,
                            const SizedBox(height: 4),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: gap),
            Expanded(
              child: FocusTraversalGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: KageSpace.s4),
                    ...asks(street),
                    part_('友', 'Add a friend'),
                    const SizedBox(height: KageSpace.s3),
                    words(),
                    const SizedBox(height: KageSpace.s4),
                    code,
                    const SizedBox(height: KageSpace.s3),
                    FrameOutdent(child: Wrap(children: codeButtons(street))),
                    const SizedBox(height: KageSpace.s3),
                    ...people(street),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final street = windows.street;
    return Scaffold(
      backgroundColor: bgDeep,
      body: Column(
        children: [
          BooksHeader(isTV: wide, back: true),
          Expanded(
            child: street == null
                ? ListView(
                    padding: EdgeInsets.fromLTRB(
                      wide ? desktopSide : 20,
                      wide ? 0 : 16,
                      wide ? desktopSide : 20,
                      24,
                    ),
                    children: const [
                      PageHeading('Your window', '窓'),
                      SizedBox(height: 80),
                      Center(child: CircularProgressIndicator()),
                    ],
                  )
                : wide
                ? widePage(street)
                : phonePage(street),
          ),
        ],
      ),
    );
  }
}
