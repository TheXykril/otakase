import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../data/account.dart';
import '../data/account_center.dart';
import '../data/account_sync.dart';
import '../data/account_vault.dart';
import '../data/models.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'notices_page.dart' show showLinkCode;
import 'settings.dart' show settingLabel;
import 'top_line.dart';
import '../words/words.dart';

// The Otakase account card at the top of Accounts, the Devices page and the
// sign-in dialogs. Signed out, the app works exactly as before.

/// One tappable line in the account screens, laid out like Settings rows:
/// an icon, a title, a short line under it and a chevron.
class AccountRow extends StatelessWidget {
  const AccountRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.isTV = false,
    this.autofocus = false,
    this.danger = false,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool isTV, autofocus, danger;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => AppRow(
    icon: icon,
    title: title,
    subtitle: subtitle,
    onTap: onTap,
    isTV: isTV,
    autofocus: autofocus,
    danger: danger,
    enabled: onTap != null || trailing != null,
    trailing: trailing,
  );
}

/// A heading over a group of [AccountRow]s.
class AccountRowsHeading extends StatelessWidget {
  const AccountRowsHeading(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => GroupHeading(title);
}

Future<bool?> _confirm(
  BuildContext context,
  String title,
  String text,
  String action,
) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Text(text),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(context, false),
        child: Text(tr('Cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: Text(action),
      ),
    ],
  ),
);

String _ago(int ms) {
  if (ms <= 0) return tr('never');
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 2) return tr('just now');
  if (d.inHours < 1) return tr('{minutes} min ago', {'minutes': d.inMinutes});
  if (d.inDays < 1) return tr('{hours} h ago', {'hours': d.inHours});
  if (d.inDays < 30) return tr('{days} days ago', {'days': d.inDays});
  return tr('over a month ago');
}

/// The Otakase account card at the top of Accounts.
class OtakaseAccountSection extends StatefulWidget {
  const OtakaseAccountSection({
    super.key,
    required this.services,
    required this.isTV,
  });
  final AppServices services;
  final bool isTV;
  @override
  State<OtakaseAccountSection> createState() => _OtakaseAccountSectionState();
}

class _OtakaseAccountSectionState extends State<OtakaseAccountSection> {
  String? error;
  bool busy = false;

  AccountCenter? get center => widget.services.profiles?.accounts;

  @override
  void initState() {
    super.initState();
    center?.askUpload = (session) async =>
        mounted ? askUpload(context, session) : null;
  }

  Future<void> run(Future<void> Function() action) async {
    setState(() {
      error = null;
      busy = true;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> signIn() =>
      run(() => _signIn(context, widget.services, isTV: widget.isTV));

  /// What this profile tells the Otakase Discord.
  List<Widget> _discord(BuildContext context) {
    final store = widget.services.store;
    return [
      PageSwitch(
        title: tr('Share what I’m watching'),
        subtitle: tr(
          'Shown in the Otakase Discord. Off by default. Watch time is sent '
          'without title details.',
        ),
        isTV: widget.isTV,
        value: store.flag('DiscordShareWatching'),
        onChanged: (v) => store.set('DiscordShareWatching', v),
      ),
      PageSwitch(
        title: tr('Ask to share finished scores'),
        isTV: widget.isTV,
        value: store.text('DiscordShareRatings') != 'never',
        onChanged: (v) => store.set('DiscordShareRatings', v ? 'ask' : 'never'),
      ),
    ];
  }

  /// Discord on this computer, which needs no link.
  Widget _status() {
    final store = widget.services.store;
    return PageSwitch(
      key: const Key('discord-status'),
      title: settingLabel('DiscordPresence'),
      subtitle: store.adultAllowed
          ? tr(
              'Your Discord status shows the show and episode playing. 18+ titles never show.',
            )
          : tr('Your Discord status shows the show and episode playing.'),
      isTV: widget.isTV,
      value: store.flag('DiscordPresence'),
      onChanged: (v) => store.set('DiscordPresence', v),
    );
  }

  /// Ends a link made with /link-app before the account took its place.
  Future<void> unlink() async {
    final sure = await _confirm(
      context,
      tr('Unlink this profile?'),
      tr('Sign in with Discord to have it back.'),
      tr('Unlink'),
    );
    if (sure != true) return;
    final online = await widget.services.discord.unlink();
    if (!mounted) return;
    communityMessage(
      context,
      online
          ? tr('Discord unlinked.')
          : tr(
              'Local link removed. The bot was unreachable. Use /unlink-app in Discord to revoke it there.',
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = center;
    if (c == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([
        c,
        c.manager,
        widget.services.discord,
        widget.services.store,
      ]),
      builder: (context, _) {
        final d = widget.services.discord;
        final p = widget.services.profiles!;
        final profile = p.profiles
            .where((x) => x.id == widget.services.profileId)
            .firstOrNull;
        final runFor = profile == null || profile.account.isEmpty
            ? null
            : c.runFor(profile.account);
        final others = c.manager.accounts
            .where((a) => a.id != runFor?.session.id)
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Otakase account'),
              style: uiStyle(context, size: 21, weight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (runFor != null)
              ..._signedIn(context, c, runFor)
            else ...[
              Text(
                tr(
                  'Sign in once and your profiles, settings and tracker logins '
                  'follow you to every phone, TV and computer. Optional: '
                  'everything works without it.',
                ),
                style: uiStyle(context, size: 15, color: muted),
              ),
              const SizedBox(height: 8),
              for (final a in others)
                AccountRow(
                  icon: LucideIcons.userPlus,
                  title: tr('Add this profile to {name}', {'name': a.name}),
                  subtitle: tr('Use the account already signed in here'),
                  isTV: widget.isTV,
                  onTap: busy
                      ? null
                      : () => run(() async {
                          await p.bind(widget.services.profileId, a.id);
                          await c.runFor(a.id)?.sync.sync();
                        }),
                ),
              AccountRow(
                key: const Key('account-sign-in'),
                icon: LucideIcons.logIn,
                title: others.isEmpty
                    ? tr('Sign in with Discord or Google')
                    : tr('Sign in to another account'),
                subtitle: busy ? tr('Waiting for the browser…') : null,
                isTV: widget.isTV,
                autofocus: widget.isTV,
                onTap: busy ? null : signIn,
              ),
              if (d.linked)
                AccountRow(
                  icon: LucideIcons.unlink,
                  title: tr('Unlink Discord'),
                  subtitle: tr('Linked · {name}', {'name': d.name}),
                  isTV: widget.isTV,
                  onTap: busy ? null : unlink,
                ),
            ],
            if (d.linked) ..._discord(context),
            if (isDesktop) _status(),
            if (error ?? c.manager.lastError case final message?) ...[
              const SizedBox(height: 8),
              Text(message, style: uiStyle(context, size: 15, color: warn)),
            ],
            const Divider(height: 40),
          ],
        );
      },
    );
  }

  List<Widget> _signedIn(BuildContext context, AccountCenter c, AccountRun r) {
    final s = r.session;
    return [
      Row(
        children: [
          if (s.avatar.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: CircleAvatar(
                radius: 18,
                backgroundImage: ResizeImage.resizeIfNeeded(
                  (36 * MediaQuery.devicePixelRatioOf(context)).round(),
                  null,
                  NetworkImage(s.avatar),
                ),
                onBackgroundImageError: (caught, _) =>
                    logCaught('account', caught),
              ),
            ),
          Expanded(child: Text(s.name, style: uiStyle(context))),
          if (s.role != 'user')
            Text(
              s.role[0].toUpperCase() + s.role.substring(1),
              style: uiStyle(context, size: 14, color: context.accentText),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        accountSyncLine(r),
        style: uiStyle(
          context,
          size: 15,
          color: r.sync.lastError != null || r.vault.lastError != null
              ? warn
              : muted,
        ),
      ),
      if (r.vault.waiting.isNotEmpty ||
          !r.vault.hasKey && r.vault.keyVersion > 0) ...[
        const SizedBox(height: 4),
        Text(
          r.vault.hasKey
              ? trn(
                  r.vault.waiting.length,
                  'A device waits for your logins. Open Devices to approve.',
                  '{n} devices wait for your logins. Open Devices to approve.',
                )
              : tr(
                  'Approve this device in Devices on one of your other devices to bring your tracker logins here.',
                ),
          style: uiStyle(context, size: 15, color: warn),
        ),
      ],
      const SizedBox(height: 8),
      AccountRow(
        icon: LucideIcons.monitorSmartphone,
        title: tr('Devices'),
        subtitle: r.vault.waiting.isNotEmpty && r.vault.hasKey
            ? tr('{waiting} waiting for approval', {
                'waiting': r.vault.waiting.length,
              })
            : tr('See, rename and remove your devices'),
        isTV: widget.isTV,
        autofocus: widget.isTV,
        onTap: () => openSubPage<void>(
          context,
          DevicesPage(center: c, run: r, isTV: widget.isTV),
          isTV: widget.isTV,
        ),
      ),
      if (!widget.isTV || isDesktop)
        AccountRow(
          icon: LucideIcons.tv,
          title: tr('Add a TV'),
          subtitle: tr('Type the code the TV shows'),
          isTV: widget.isTV,
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => _ApproveDialog(manager: c.manager, session: s),
          ),
        ),
      AccountRow(
        icon: LucideIcons.refreshCw,
        title: tr('What syncs'),
        subtitle: tr('Choose what this device shares'),
        isTV: widget.isTV,
        onTap: () => openSubPage<void>(
          context,
          SyncSettingsPage(run: r, isTV: widget.isTV),
          isTV: widget.isTV,
        ),
      ),
      AccountRow(
        key: const Key('account-sign-out'),
        icon: LucideIcons.logOut,
        title: tr('Sign out'),
        subtitle: tr('Profiles stay on this device'),
        isTV: widget.isTV,
        onTap: busy
            ? null
            : () async {
                final sure = await _confirm(
                  context,
                  tr('Sign out of {name}?', {'name': s.name}),
                  tr(
                    'Profiles stay on this device as local profiles. Your tracker logins stay too.',
                  ),
                  tr('Sign out'),
                );
                if (sure == true) await run(() => c.manager.signOut(s));
              },
      ),
    ];
  }
}

Future<void> _signIn(
  BuildContext context,
  AppServices services, {
  required bool isTV,
  String? provider,
}) async {
  final manager = services.profiles!.accounts!.manager;
  // A TV shows a QR code; a phone or computer signs in in the browser.
  if (isTV && !isDesktop) {
    await showDialog<void>(
      context: context,
      builder: (_) => PairDialog(manager: manager),
    );
    return;
  }
  final url = await manager.begin(desktop: isDesktop, provider: provider);
  await services.auth.launch(url);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _WaitDialog(manager: manager, url: url),
  );
  await manager.cancel();
}

/// Signs in with Discord, or adds Discord to the account of this profile.
Future<void> signInWithDiscord(
  BuildContext context,
  AppServices services, {
  required bool isTV,
}) async {
  final center = services.profiles?.accounts;
  if (center == null) return;
  final run = center.activeRun;
  if (run == null) {
    center.askUpload = (session) async =>
        context.mounted ? askUpload(context, session) : null;
    await _signIn(context, services, isTV: isTV, provider: 'discord');
    return;
  }
  final r = await run.session.request(
    'POST',
    '/attach',
    body: {'provider': 'discord'},
  );
  final url = Uri.parse(r['url'] as String);
  if (!isTV || isDesktop) {
    await services.auth.launch(url);
  } else if (context.mounted) {
    await showLinkCode(context, url);
  }
}

/// First sign-in on a device that has profiles of its own.
Future<bool?> askUpload(BuildContext context, AccountSession session) =>
    showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Your account already has profiles')),
        content: Text(
          tr(
            'Use the profiles of {name} on this device, or add the profiles and settings of this device to that account?',
            {'name': session.name},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Add this device's")),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Use my account's")),
          ),
        ],
      ),
    );

class _WaitDialog extends StatefulWidget {
  const _WaitDialog({required this.manager, required this.url});
  final AccountManager manager;
  final Uri url;
  @override
  State<_WaitDialog> createState() => _WaitDialogState();
}

class _WaitDialogState extends State<_WaitDialog> {
  late final int signIns;
  bool copied = false;
  bool closed = false;

  @override
  void initState() {
    super.initState();
    signIns = widget.manager.signIns;
    widget.manager.addListener(_check);
  }

  void _check() {
    if (widget.manager.signIns != signIns && mounted && !closed) {
      closed = true;
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    widget.manager.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Sign in to Otakase')),
    content: Text(
      copied
          ? tr('Link copied. Open it in any browser on this device.')
          : tr('Complete the sign-in in your browser. This closes on its own.'),
    ),
    actions: [
      TextButton(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: widget.url.toString()));
          if (mounted) setState(() => copied = true);
        },
        child: Text(tr('Copy link')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
    ],
  );
}

/// Keeps a QR code on a TV fresh and asks every few seconds whether a phone
/// has approved it.
class PairWatcher extends ChangeNotifier {
  PairWatcher({required this.start, required this.poll}) {
    unawaited(renew());
  }
  final Future<PairCode> Function() start;

  /// True once the code was approved, which ends the watch.
  final Future<bool> Function(PairCode pair) poll;
  PairCode? pair;
  String? error;
  Timer? _timer;
  bool _asking = false, _closed = false;

  Future<void> renew() async {
    _timer?.cancel();
    pair = null;
    error = null;
    notifyListeners();
    try {
      final fresh = await start();
      if (_closed) return;
      pair = fresh;
      _timer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(_ask()),
      );
    } catch (e) {
      error = errorMessage(e);
    }
    notifyListeners();
  }

  Future<void> _ask() async {
    final p = pair;
    if (p == null || _asking) return;
    _asking = true;
    try {
      if (await poll(p)) _timer?.cancel();
    } on AccountFailure catch (e) {
      if (e.status == 410 || e.status == 404) {
        await renew();
      } else {
        error = e.message;
        notifyListeners();
      }
    } catch (caught) {
      logCaught('account_page', caught);
      /* Try again on the next tick. */
    } finally {
      _asking = false;
    }
  }

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// A TV signs in with a QR code that any phone browser can approve.
class PairDialog extends StatefulWidget {
  const PairDialog({super.key, required this.manager});
  final AccountManager manager;
  @override
  State<PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<PairDialog> {
  late final pairing = PairWatcher(
    start: widget.manager.startPair,
    poll: (pair) async {
      final session = await widget.manager.pollPair(pair);
      if (session != null && mounted) Navigator.pop(context);
      return session != null;
    },
  );

  @override
  void dispose() {
    pairing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: pairing, builder: dialog);

  Widget dialog(BuildContext context, Widget? _) {
    final p = pairing.pair, error = pairing.error;
    return AlertDialog(
      title: Text(tr('Sign in to Otakase')),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (p == null && error == null)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SkeletonShimmer(
                    child: SkeletonBlock(width: 220, height: 220),
                  ),
                ),
              if (p != null) ...[
                Container(
                  color: qrPaper,
                  padding: const EdgeInsets.all(12),
                  child: QrImageView(
                    data: p.url,
                    size: 240,
                    backgroundColor: qrPaper,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  p.spaced,
                  style: uiStyle(context, size: 34, weight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Scan with your phone and sign in with Discord or Google. '
                    'Or open Accounts in Otakase on your phone or computer, '
                    'pick Add a TV and type the digits.',
                  ),
                  textAlign: TextAlign.center,
                  style: uiStyle(context, size: 15, color: muted),
                ),
              ],
              if (error != null)
                Text(error, style: uiStyle(context, color: warn)),
            ],
          ),
        ),
      ),
      actions: [
        if (error != null)
          TextButton(onPressed: pairing.renew, child: Text(tr('New code'))),
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
      ],
    );
  }
}

class _ApproveDialog extends StatefulWidget {
  const _ApproveDialog({required this.manager, required this.session});
  final AccountManager manager;
  final AccountSession session;
  @override
  State<_ApproveDialog> createState() => _ApproveDialogState();
}

class _ApproveDialogState extends State<_ApproveDialog> {
  final code = TextEditingController();
  String? message;
  bool busy = false, done = false;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> approve() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final name = await widget.manager.approve(widget.session, code.text);
      if (!mounted) return;
      setState(() {
        done = true;
        message = tr('{name} is signed in.', {'name': name});
      });
    } catch (e) {
      if (mounted) setState(() => message = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Add a TV')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(
            'On the TV, open Accounts and pick Otakase account. Type the 6 digits it shows.',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: code,
          autofocus: true,
          enabled: !done,
          keyboardType: TextInputType.number,
          maxLength: 7,
          // Only the digits count; a space between the halves is fine.
          buildCounter:
              (_, {required currentLength, required isFocused, maxLength}) =>
                  Text(
                    '${code.text.replaceAll(RegExp(r'\D'), '').length}/6',
                    style: uiStyle(context, size: 12, color: muted),
                  ),
          decoration: const InputDecoration(hintText: '123 456'),
          onSubmitted: (_) => approve(),
        ),
        if (message != null)
          Text(
            message!,
            style: uiStyle(context, size: 15, color: done ? ok : warn),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(done ? tr('Done') : tr('Cancel')),
      ),
      if (!done)
        FilledButton(
          onPressed: busy ? null : approve,
          child: Text(tr('Add TV')),
        ),
    ],
  );
}

/// Devices on the account: name, type, last seen; rename, remove, and
/// approve new ones for the token vault.
class DevicesPage extends StatefulWidget {
  const DevicesPage({
    super.key,
    required this.center,
    required this.run,
    required this.isTV,
  });
  final AccountCenter center;
  final AccountRun run;
  final bool isTV;
  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> with WidgetsBindingObserver {
  List<Json> devices = const [];

  /// Linked sign-ins by provider ('discord', 'google'), with the name or
  /// email the server keeps for each. Null until the server answered.
  Map<String, String>? logins;
  String? error;

  /// Where an export went.
  String? exported;
  bool loading = true;
  String ownCheck = '';

  AccountSession get session => widget.run.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.run.live.addListener(_reloadOnline);
    unawaited(load());
    unawaited(widget.run.vault.sync());
    unawaited(
      widget.run.vault.ownCheck().then((c) {
        if (mounted) setState(() => ownCheck = c);
      }),
    );
  }

  void _reloadOnline() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the browser after adding a sign-in: show it.
    if (state == AppLifecycleState.resumed) unawaited(load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.run.live.removeListener(_reloadOnline);
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await session.request('GET', '/devices');
      final linked = await session.logins();
      if (!mounted) return;
      setState(() {
        devices = [
          for (final d in r['devices'] as List? ?? const [])
            if (d is Map) d.cast<String, dynamic>(),
        ];
        logins = linked;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = errorMessage(e);
        });
      }
    }
  }

  /// Runs [action], then loads the page again. False when it failed, which
  /// the page says.
  Future<bool> act(Future<void> Function() action, {bool reload = true}) async {
    try {
      await action();
      if (reload) await load();
      return true;
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
      return false;
    }
  }

  Future<void> rename(Json d) async {
    final controller = TextEditingController(text: d['name'] as String? ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Rename device')),
        content: DisposeText(
          controller,
          child: FieldName(
            tr('Device name'),
            controller: controller,
            child: RemoteTextInput(
              builder: (focus, resting) => TextField(
                focusNode: focus,
                readOnly: resting,
                controller: controller,
                autofocus: true,
                maxLength: 48,
                onSubmitted: (v) => Navigator.pop(context, v),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await act(
      () => session.request(
        'PATCH',
        '/devices/${d['id']}',
        body: {'name': name.trim()},
      ),
    );
  }

  Future<void> deviceMenu(Json d) async {
    final mine = d['id'] == session.deviceId;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: panel,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AccountRow(
                icon: LucideIcons.pencil,
                title: tr('Rename'),
                isTV: widget.isTV,
                autofocus: widget.isTV,
                onTap: () => Navigator.pop(context, 'rename'),
              ),
              AccountRow(
                icon: mine ? LucideIcons.logOut : LucideIcons.x,
                title: mine
                    ? tr('Sign out of this device')
                    : tr('Remove device'),
                danger: true,
                isTV: widget.isTV,
                onTap: () => Navigator.pop(context, 'remove'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == 'rename') await rename(d);
    if (choice == 'remove') await remove(d);
  }

  Future<void> remove(Json d) async {
    final mine = d['id'] == session.deviceId;
    final sure = await confirm(
      mine
          ? tr('Sign out of this device?')
          : tr('Remove {name}?', {'name': d['name']}),
      mine
          ? tr(
              'Profiles stay on this device as local profiles. Your tracker logins stay too.',
            )
          : tr(
              'It is signed out of your account and stops getting your settings and logins.',
            ),
      mine ? tr('Sign out') : tr('Remove'),
    );
    if (sure != true) return;
    if (mine) {
      final done = await act(
        () => widget.center.manager.signOut(session),
        reload: false,
      );
      if (done && mounted) Navigator.pop(context);
      return;
    }
    await act(() async {
      await session.request('DELETE', '/devices/${d['id']}');
      // Whoever removes a device gives the others a new vault key.
      await widget.run.vault.sync();
    });
  }

  Future<bool?> confirm(String title, String text, String action) =>
      showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      );

  Future<void> approve(WaitingDevice w) async {
    final sure = await confirm(
      tr('Give {name} your logins?', {'name': w.name}),
      tr(
        'Check that {name} shows the code {check} under Devices. Only approve your own devices.',
        {'name': w.name, 'check': w.check},
      ),
      tr('Approve'),
    );
    if (sure == true) await act(() => widget.run.vault.approve(w));
  }

  Future<void> export() async {
    await act(() async {
      final r = await session.request(
        'GET',
        '/me/export',
        timeout: const Duration(seconds: 30),
      );
      r.remove('_status');
      final text = const JsonEncoder.withIndent('  ').convert(r);
      final folder = isDesktop ? await getDownloadsDirectory() : null;
      if (folder != null) {
        final file = File(
          '${folder.path}${Platform.pathSeparator}otakase-account.json',
        );
        await file.writeAsString(text);
        if (mounted) {
          setState(() => exported = tr('Saved to {path}', {'path': file.path}));
        }
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) {
          setState(
            () => exported = tr(
              'Your account data is copied. Paste it anywhere to keep it.',
            ),
          );
        }
      }
    });
  }

  /// The name kept for a linked sign-in, or null when it is not linked.
  String? _linked(String provider) {
    final known = logins;
    if (known == null) {
      // Before the server answers, only the token's Discord id is known.
      return provider == 'discord' && session.hasDiscord ? '' : null;
    }
    return known[provider];
  }

  Future<void> attach(String provider) => act(() async {
    final r = await session.request(
      'POST',
      '/attach',
      body: {'provider': provider},
    );
    await widget.center.profiles.session?.auth.launch(
      Uri.parse(r['url'] as String),
    );
  });

  Future<void> deleteAccount() async {
    final sure = await confirm(
      tr('Delete your Otakase account?'),
      tr(
        'This removes your synced profiles, settings and sealed logins from the server for every device. '
        'Profiles on this device stay as local profiles. It cannot be undone.',
      ),
      tr('Delete account'),
    );
    if (sure != true) return;
    final done = await act(
      () => widget.center.manager.deleteAccount(session),
      reload: false,
    );
    if (done && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final online = {for (final d in widget.run.live.online) d.device};
    final vault = widget.run.vault;
    return Scaffold(
      backgroundColor: panel,
      appBar: PageBar(
        isTV: widget.isTV,
        color: panel,
        title: Text(tr('Devices · {name}', {'name': session.name})),
      ),
      body: ListenableBuilder(
        listenable: vault,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(error!, style: uiStyle(context, color: warn)),
              ),
            if (vault.waiting.isNotEmpty && vault.hasKey) ...[
              AccountRowsHeading(tr('Waiting for your logins')),
              for (final w in vault.waiting)
                AccountRow(
                  icon: LucideIcons.shieldCheck,
                  title: tr('Approve {name}', {'name': w.name}),
                  subtitle: tr('It shows the code {check}', {'check': w.check}),
                  isTV: widget.isTV,
                  onTap: () => approve(w),
                ),
            ],
            if (!vault.hasKey && vault.keyVersion > 0 && ownCheck.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(
                  tr(
                    'To bring your tracker logins here, open Devices on another of your devices and approve this one. It shows the code {code}.',
                    {'code': ownCheck},
                  ),
                  style: uiStyle(context, size: 15, color: warn),
                ),
              ),
            AccountRowsHeading(tr('Your devices')),
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: SkeletonList(rows: 2),
              ),
            for (final d in devices)
              AccountRow(
                icon: d['is_tv'] == 1
                    ? LucideIcons.tv
                    : d['os'] == 'android'
                    ? LucideIcons.smartphone
                    : LucideIcons.monitor,
                title:
                    '${d['name']}${d['id'] == session.deviceId ? tr(' · this device') : ''}',
                subtitle: online.contains(d['id'])
                    ? tr('Online now')
                    : tr('Last seen {ago}', {
                        'ago': _ago(number(d['last_seen'])),
                      }),
                isTV: widget.isTV,
                onTap: () => deviceMenu(d),
              ),
            AccountRowsHeading(tr('Sign-ins')),
            for (final (provider, label, icon) in [
              ('discord', 'Discord', LucideIcons.messageCircle),
              ('google', 'Google', LucideIcons.mail),
            ])
              if (_linked(provider) case final name?)
                AccountRow(
                  icon: icon,
                  title: label,
                  subtitle: name.isEmpty
                      ? tr('Linked')
                      : tr('Linked · {name}', {'name': name}),
                  isTV: widget.isTV,
                  trailing: Icon(LucideIcons.check, color: ok),
                )
              else if (logins != null)
                AccountRow(
                  icon: icon,
                  title: tr('Add {label}', {'label': label}),
                  subtitle: tr('Sign in with {label} too', {'label': label}),
                  isTV: widget.isTV,
                  onTap: () => attach(provider),
                ),
            AccountRowsHeading(tr('Your data')),
            AccountRow(
              icon: LucideIcons.download,
              title: tr('Export my data'),
              subtitle: isDesktop
                  ? tr('Saves everything the account keeps to Downloads')
                  : tr('Copies everything the account keeps'),
              isTV: widget.isTV,
              onTap: export,
            ),
            if (exported != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(
                  exported!,
                  style: uiStyle(context, size: 15, color: ok),
                ),
              ),
            AccountRow(
              icon: LucideIcons.trash2,
              title: tr('Delete account'),
              subtitle: tr('Removes it for every device. Cannot be undone.'),
              danger: true,
              isTV: widget.isTV,
              onTap: deleteAccount,
            ),
          ],
        ),
      ),
    );
  }
}

/// The per-part sync switches for this device.
class SyncSettingsPage extends StatefulWidget {
  const SyncSettingsPage({super.key, required this.run, required this.isTV});
  final AccountRun run;
  final bool isTV;
  @override
  State<SyncSettingsPage> createState() => _SyncSettingsPageState();
}

class _SyncSettingsPageState extends State<SyncSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final switches = widget.run.sync.switches;
    return Scaffold(
      backgroundColor: panel,
      appBar: PageBar(
        isTV: widget.isTV,
        color: panel,
        title: Text(tr('What syncs')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            tr(
              'Choose what this device shares with your account. Watch '
              'progress always stays with AniList, MAL and Trakt.',
            ),
            style: uiStyle(context, size: 15, color: muted),
          ),
          for (final part in SyncPart.values)
            PageSwitch(
              autofocus: widget.isTV && part == SyncPart.values.first,
              title: part.label,
              isTV: widget.isTV,
              value: switches.on(part),
              onChanged: (value) async {
                final done = widget.run.sync.setPart(part, value);
                setState(() {});
                await done;
                if (value && part == SyncPart.logins) {
                  await widget.run.vault.sync();
                }
              },
            ),
        ],
      ),
    );
  }
}
