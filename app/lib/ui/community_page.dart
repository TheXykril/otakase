import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart';
import '../data/app_log.dart';
import '../data/discord.dart' show clipRunes;
import '../desktop/desktop_core.dart';
import '../data/lan_page.dart';
import '../data/models.dart';
import '../services.dart';
import 'account_page.dart' show signInWithDiscord;
import 'components.dart';
import 'movies_pages.dart' show openTitle;
import 'notices_page.dart' show showLinkCode;
import 'show_page.dart';
import '../words/words.dart';
import 'tab_note.dart';

void communityMessage(BuildContext context, String text) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(TabNote(content: Text(text)));
  }
}

/// Opens what an item from Discord is about: a title, or a link of ours.
Future<void> openFromDiscord(
  BuildContext context,
  AppServices services,
  Json item, {
  required bool isTV,
}) async {
  try {
    final imdb = item['imdb'] as String? ?? '';
    if (imdb.isNotEmpty) {
      // A film or series shared with /share-title.
      final title = await services.trakt.byImdb(
        imdb,
        kind: item['key'] == 'show' ? 'show' : 'movie',
      );
      if (!context.mounted) return;
      if (title == null) {
        communityMessage(context, tr('Couldn\'t find this title on Trakt.'));
        return;
      }
      await openTitle(context, services, title, isTV);
      return;
    }
    if (number(item['anilist_id']) > 0) {
      final anime = Anime(
        id: number(item['anilist_id']),
        title: item['title'] as String? ?? tr('From Discord'),
      );
      await Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) =>
              ShowPage(services: services, anime: anime, isTV: isTV),
        ),
      );
      return;
    }
    if (fromDiscordLink(item) case final url?) {
      // A TV has no browser to speak of: a phone opens the link.
      if (isTV && !isDesktop) {
        await showLinkCode(context, url);
      } else {
        await services.auth.launch(url);
      }
    }
  } catch (e) {
    if (context.mounted) communityMessage(context, errorMessage(e));
  }
}

/// The link of an item from Discord, when it leads to a place of ours.
Uri? fromDiscordLink(Json item) {
  final url = Uri.tryParse(item['url'] as String? ?? '');
  const ours = ['discord.com', 'discord.gg', 'otakase.com', 'bot.xyverion.com'];
  return url != null && url.scheme == 'https' && ours.contains(url.host)
      ? url
      : null;
}

/// Shown where a feature needs Discord: says so and signs in right there.
class DiscordFirst extends StatefulWidget {
  const DiscordFirst({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<DiscordFirst> createState() => _DiscordFirstState();
}

class _DiscordFirstState extends State<DiscordFirst>
    with WidgetsBindingObserver {
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the browser after Discord was added to the account.
    if (state == AppLifecycleState.resumed) unawaited(look());
  }

  Future<void> look() async {
    try {
      await widget.services.profiles?.accounts?.activeRun?.session.logins();
    } catch (caught) {
      logCaught('discord', caught);
    }
  }

  Future<void> signIn() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await signInWithDiscord(context, widget.services, isTV: widget.isTV);
      await look();
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr('Watch parties need your Discord sign-in.'),
        style: uiStyle(context, color: muted),
      ),
      const SizedBox(height: 12),
      FrameOutdent(
        child: AppButton(
          label: tr('Sign in with Discord'),
          filled: true,
          autofocus: true,
          isTV: widget.isTV,
          onPressed: busy ? null : signIn,
        ),
      ),
      if (error case final message?) ...[
        const SizedBox(height: 8),
        Text(message, style: uiStyle(context, size: 15, color: warn)),
      ],
    ],
  );
}

Future<String?> communityText(
  BuildContext context, {
  required String title,
  required bool isTV,
  String initial = '',
  int maxLength = 500,
}) => showDialog<String>(
  context: context,
  builder: (_) => CommunityTextDialog(
    title: title,
    isTV: isTV,
    initial: initial,
    maxLength: maxLength,
  ),
);

class CommunityTextDialog extends StatefulWidget {
  const CommunityTextDialog({
    super.key,
    required this.title,
    required this.isTV,
    this.initial = '',
    this.maxLength = 500,
  });
  final String title, initial;
  final bool isTV;
  final int maxLength;
  @override
  State<CommunityTextDialog> createState() => _CommunityTextDialogState();
}

class _CommunityTextDialogState extends State<CommunityTextDialog> {
  late final text = TextEditingController(text: widget.initial);
  bool voiceAvailable = false;
  String? error;
  @override
  void initState() {
    super.initState();
    unawaited(voiceStatus());
  }

  Future<void> voiceStatus() async {
    try {
      final r = await const MethodChannel('otakase/device')
          .invokeMapMethod<String, dynamic>('status');
      if (mounted) {
        setState(() => voiceAvailable = r?['voiceAvailable'] == true);
      }
    } on PlatformException {
      /* Voice is optional on this device. */
    } on MissingPluginException {
      /* Voice is optional on this device. */
    }
  }

  Future<void> typeOnPhone() async {
    final phone = LanPage();
    try {
      final url = await phone.open(
        title: widget.title,
        message: tr('Write your message, then send it to your TV.'),
        textInput: true,
        initial: text.text,
        maxLength: widget.maxLength,
      );
      if (!mounted) return;
      String? received;
      final subscription = phone.input.listen((v) {
        // One press of Send too many must not close the dialog under this.
        final first = received == null;
        received = v;
        if (first && mounted) Navigator.pop(context);
      });
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Type on phone')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ColoredBox(
                color: qrPaper,
                child: QrImageView(data: url.toString(), size: 184),
              ),
              const SizedBox(height: 16),
              Text(
                tr(
                  'Scan with your phone on the same Wi-Fi. This page closes in 10 minutes.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(c),
              child: Text(tr('Back')),
            ),
          ],
        ),
      );
      await subscription.cancel();
      if (mounted && received != null) setState(() => text.text = received!);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      await phone.close();
    }
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RemoteTextInput(
              isTV: widget.isTV,
              multiline: true,
              builder: (focus, resting) => TextField(
                focusNode: focus,
                readOnly: resting,
                key: const Key('community-text'),
                controller: text,
                minLines: 3,
                maxLines: 8,
                maxLength: widget.maxLength,
                decoration: InputDecoration(labelText: tr('Your message')),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (widget.isTV && !isDesktop)
              AppButton(
                label: tr('Type on phone'),
                isTV: true,
                onPressed: typeOnPhone,
              ),
            if (voiceAvailable)
              TextButton.icon(
                icon: const Icon(LucideIcons.mic),
                label: Text(tr('Use voice')),
                onPressed: () async {
                  try {
                    final value = await CoreClient.channel.invokeMethod<String>(
                      'voiceSearch',
                    );
                    if (value != null && mounted) {
                      setState(
                        () => text.text = clipRunes(value, widget.maxLength),
                      );
                    }
                  } catch (e) {
                    if (mounted) setState(() => error = errorMessage(e));
                  }
                },
              ),
            if (error != null)
              Text(error!, style: uiStyle(context, color: warn)),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      TextButton(
        onPressed: text.text.trim().isEmpty
            ? null
            : () => Navigator.pop(
                context,
                clipRunes(text.text.trim(), widget.maxLength),
              ),
        child: Text(tr('Save')),
      ),
    ],
  );
}

Future<void> offerRatingShare(
  BuildContext context,
  AppServices services,
  Anime anime,
  double score,
  bool isTV,
) async {
  if (!services.discord.ratingWanted(anime, score)) return;
  final score_ = tr('Share my score'), words = tr('Share with a few words');
  final never = tr('Don’t ask again'), no = tr('Not this time');
  final choice = await chooseValue(
    context,
    tr('Share your score in the Otakase Discord?'),
    [score_, words, no, never],
    selected: no,
  );
  if (choice == never) {
    await services.store.set('DiscordShareRatings', 'never');
    return;
  }
  if (choice != score_ && choice != words || !context.mounted) return;
  String text = '';
  if (choice == words) {
    final value = await communityText(
      context,
      title: tr('A few words about it'),
      isTV: isTV,
      maxLength: 300,
    );
    if (value == null) return;
    text = value;
  }
  try {
    await services.discord.shareRating(anime, score, text: text);
    if (context.mounted) {
      communityMessage(
        context,
        tr('Shared your score in the Otakase Discord.'),
      );
    }
  } catch (e) {
    if (context.mounted) {
      communityMessage(
        context,
        tr('Could not share your score: {reason}', {'reason': errorMessage(e)}),
      );
    }
  }
}
