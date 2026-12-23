import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/community_extras.dart';
import '../data/discord.dart';
import '../data/problem_report.dart';
import '../data/models.dart';
import '../services.dart';
import 'components.dart';
import 'device_status.dart';

String _day(DateTime d) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day} ${months[d.month - 1]}';
}

String clubLabel(ServerClub c) =>
    '${c.title} · ep ${c.episode} by ${c.deadline == null ? '?' : _day(c.deadline!)}';

Scaffold _page(
  BuildContext context,
  String title,
  bool isTV,
  List<Widget> children,
) => Scaffold(
  appBar: AppBar(
    title: Text(title),
    actions: [
      TopBarEnd(isTV: isTV),
      const SizedBox(width: 16),
    ],
  ),
  body: ListView(padding: const EdgeInsets.all(24), children: children),
);

/// Report a problem: the viewer's words, with the app log sent along unless
/// they leave it out. The log itself is not shown.
class ReportPage extends StatefulWidget {
  const ReportPage({
    super.key,
    required this.services,
    required this.isTV,
    this.initialTitle = '',
    this.initialBody = '',
    this.playbackDetails = '',
    this.crash = false,
  });
  final String initialTitle, initialBody, playbackDetails;

  /// Set when the app asked for the report after it closed on an error.
  final bool crash;
  final AppServices services;
  final bool isTV;
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  final title = TextEditingController(), body = TextEditingController();
  bool sending = false, sent = false, details = true;
  String message = '';

  /// The report last tried, sent again as it is while nothing changed.
  ProblemReport? tried;

  @override
  void initState() {
    super.initState();
    title.text = String.fromCharCodes(widget.initialTitle.runes.take(100));
    body.text = widget.initialBody;
  }

  String get diagnostics =>
      reportDiagnostics(widget.services.store, extra: widget.playbackDetails);

  String get reportText => [
    title.text,
    body.text,
    if (details) diagnostics,
  ].where((part) => part.isNotEmpty).join('\n\n');

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (title.text.trim().isEmpty) {
      setState(() => message = 'Say in a few words what went wrong.');
      return;
    }
    setState(() {
      sending = true;
      message = '';
    });
    try {
      final report = tried = ProblemReport(
        id: tried?.title == title.text && tried?.text == body.text
            ? tried!.id
            : null,
        title: title.text,
        text: body.text,
        details: details ? diagnostics : '',
        log: details ? await collectLog(widget.services) : '',
        device: details ? await deviceModel() : '',
        crash: widget.crash,
      );
      final number = await sendReport(widget.services.catalog.client, report);
      if (!mounted) return;
      setState(() {
        sent = true;
        message = number > 0
            ? 'Sent as report $number. Thank you.'
            : 'Report sent. Thank you.';
      });
    } catch (e) {
      logCaught('report', e);
      if (mounted) {
        setState(
          () => message = e is ReportFailure
              ? e.message
              : 'The report was not sent. Try again later.',
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => _page(context, 'Report a problem', widget.isTV, [
    const PageHeading('Tell us what broke', '報'),
    const SizedBox(height: 12),
    RemoteTextInput(
      isTV: widget.isTV,
      builder: (focus) => TextField(
        focusNode: focus,
        controller: title,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'What went wrong',
          hintText: 'Episode 3 of Frieren won’t play',
        ),
      ),
    ),
    RemoteTextInput(
      isTV: widget.isTV,
      multiline: true,
      builder: (focus) => TextField(
        focusNode: focus,
        controller: body,
        maxLength: 4000,
        minLines: 3,
        maxLines: 8,
        decoration: const InputDecoration(labelText: 'More details (optional)'),
      ),
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Send the app log too'),
      subtitle: const Text(
        'What the app did lately, with the titles you opened and the '
        'sources it tried. Logins, names and addresses are taken out. '
        'Only the Otakase team can read it.',
      ),
      value: details,
      onChanged: sending || sent ? null : (v) => setState(() => details = v),
    ),
    const SizedBox(height: 12),
    Align(
      alignment: Alignment.centerLeft,
      child: AppButton(
        label: sending
            ? 'Sending…'
            : sent
            ? 'Sent'
            : 'Send report',
        filled: true,
        isTV: widget.isTV,
        onPressed: sending || sent ? null : send,
      ),
    ),
    if (message.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(message, style: uiStyle(context, color: accentText)),
      ),
    const SizedBox(height: 24),
    Text(
      'Want an answer? Copy the report and ask in the support forum on '
      'Discord.',
      style: uiStyle(context, color: muted),
    ),
    const SizedBox(height: 12),
    Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        AppButton(
          label: 'Copy report',
          isTV: widget.isTV,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: reportText));
            if (mounted) {
              setState(
                () => message = 'Report copied without the log. You can paste it into support.',
              );
            }
          },
        ),
        AppButton(
          label: 'Open the Discord',
          isTV: widget.isTV,
          onPressed: () =>
              widget.services.auth.launch(Uri.parse(discordInviteUrl)),
        ),
      ],
    ),
  ]);
}

/// Asks once, at the next start, about a crash the viewer saw.
Future<void> offerCrashReport(
  BuildContext context,
  AppServices services,
  bool isTV,
) async {
  final crash = await newCrash(services.core, services.store.preferences);
  if (crash == null || !context.mounted) return;
  const send = 'Report it';
  final chosen = await chooseValue(
    context,
    'Otakase closed on an error',
    const [send, 'Not now'],
    note: 'A report helps get it fixed. You can add what you were doing.',
  );
  if (chosen != send || !context.mounted) return;
  await Navigator.push(
    context,
    OtakaseRoute<void>(
      builder: (_) => ReportPage(
        services: services,
        isTV: isTV,
        initialTitle: 'The app closed: ${crash.reason}',
        crash: true,
      ),
    ),
  );
}

/// The server club row: plays the club's show.
Widget? clubTile(
  BuildContext context,
  AppServices s,
  bool isTV,
  void Function(Anime) open,
) {
  final c = s.extras.club;
  if (c == null) return null;
  return ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.groups_outlined),
    title: const Text('Server club'),
    subtitle: Text('${clubLabel(c)} · ${c.caughtUp} of ${c.joined} caught up'),
    onTap: () => open(Anime(id: c.anilistId, title: c.title)),
  );
}

/// The Community extras for the Discord page: club and report.
class CommunityExtrasSection extends StatelessWidget {
  const CommunityExtrasSection({
    super.key,
    required this.services,
    required this.isTV,
    required this.open,
  });
  final AppServices services;
  final bool isTV;
  final void Function(Anime) open;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.extras,
    builder: (context, _) {
      final club = clubTile(context, services, isTV, open);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?club,
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              AppButton(
                label: 'Report a problem',
                isTV: isTV,
                onPressed: () => Navigator.push(
                  context,
                  OtakaseRoute<void>(
                    builder: (_) => ReportPage(services: services, isTV: isTV),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}
