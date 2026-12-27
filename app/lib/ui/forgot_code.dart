import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart';
import '../data/account.dart';
import '../data/auth.dart';
import '../data/profiles.dart';
import '../desktop/desktop_core.dart';
import 'account_page.dart';
import 'components.dart';
import 'profile_books.dart';
import '../words/words.dart';

/// Signing in to a profile's Otakase account again gives the permit to set a
/// new code. A profile in no account can only be deleted.
class ForgotCodePage extends StatefulWidget {
  const ForgotCodePage({super.key, required this.manager, required this.id});
  final ProfileManager manager;
  final String id;
  @override
  State<ForgotCodePage> createState() => _ForgotCodePageState();
}

class _ForgotCodePageState extends State<ForgotCodePage> {
  late final Profile profile = widget.manager.profile(widget.id);
  late final AccountManager? accounts = widget.manager.accounts?.manager;
  late final bool phoneNeeded = widget.manager.isTV && !isDesktop;
  PairWatcher? pairing;

  /// The page open in the browser, while it is waited for.
  Uri? waiting;
  bool copied = false, busy = false, hearing = false;
  String? error;

  bool get lost => profile.account.isEmpty || accounts == null;

  @override
  void initState() {
    super.initState();
    if (!lost && phoneNeeded) {
      pairing = PairWatcher(
        start: () => accounts!.startPair(proof: true),
        poll: (pair) async {
          final account = await accounts!.pollProof(pair);
          return account != null && proven(account);
        },
      );
    }
  }

  @override
  void dispose() {
    pairing?.dispose();
    if (waiting != null) unawaited(accounts!.cancel());
    if (hearing) AuthService.hearAccountLinks(false);
    super.dispose();
  }

  bool proven(String account) {
    if (!mounted) return true;
    final permit = widget.manager.unlockBySignIn(profile.id, account);
    if (permit != null) {
      Navigator.pop(context, permit);
      return true;
    }
    setState(() {
      waiting = null;
      error = tr(
        'That login opens another Otakase account. Use the one {name} is in.',
        {'name': profile.name},
      );
    });
    pairing?.renew();
    return false;
  }

  Future<void> signIn() async {
    setState(() {
      busy = true;
      error = null;
      copied = false;
    });
    try {
      if (!hearing && !isDesktop && widget.manager.session == null) {
        AuthService.hearAccountLinks(hearing = true);
      }
      final (page, account) = await accounts!.beginProof(desktop: isDesktop);
      account.then<void>(proven, onError: failed);
      await openWebPage(page);
      if (mounted) setState(() => waiting = page);
    } catch (e) {
      failed(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void failed(Object e) {
    if (!mounted) return;
    setState(() {
      waiting = null;
      error = errorMessage(e);
    });
  }

  Future<void> stop() async {
    setState(() => waiting = null);
    await accounts!.cancel();
  }

  Future<void> remove() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete {name}?', {'name': profile.name})),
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
    if (sure != true || !mounted) return;
    final navigator = Navigator.of(context);
    try {
      await widget.manager.deleteForgotten(profile.id);
      if (mounted) navigator.pop();
    } catch (e) {
      failed(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTV = widget.manager.isTV;
    final title = tr("Forgot {name}'s code?", {'name': profile.name});
    TextStyle style({Color color = fg}) =>
        uiStyle(context, size: isTV ? 22 : 17, color: color);
    Widget heading(double width) => Heading(
      child: Text(
        title,
        style: wholeWords(
          context,
          title,
          roleStyle(context, TextRole.display),
          width,
        ),
      ),
    );
    final problem = error == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Text(error!, style: style(color: warn)),
          );
    final Widget body;
    if (pairing case final pairing?) {
      body = ListenableBuilder(
        listenable: pairing,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) => Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 96,
            runSpacing: 32,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading(math.min(640, box.maxWidth)),
                    const SizedBox(height: 24),
                    for (final (i, step) in [
                      tr('Scan with your phone.'),
                      tr('Sign in to the Otakase account {name} is in.', {
                        'name': profile.name,
                      }),
                      tr('Set a new code here with the remote.'),
                    ].indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 36,
                              child: Text('${i + 1}.', style: style()),
                            ),
                            Expanded(child: Text(step, style: style())),
                          ],
                        ),
                      ),
                    if (problem != null || pairing.error != null) ...[
                      const SizedBox(height: 10),
                      problem ??
                          Text(pairing.error!, style: style(color: warn)),
                    ],
                    const SizedBox(height: 26),
                    if (pairing.error != null)
                      FrameOutdent(
                        child: AppButton(
                          label: tr('New code'),
                          isTV: true,
                          autofocus: true,
                          onPressed: pairing.renew,
                        ),
                      )
                    else
                      KeyHint(tr('Back'), tr('Leave')),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 324,
                    height: 324,
                    color: pairing.pair == null ? panelRaised : qrPaper,
                    padding: const EdgeInsets.all(12),
                    child: pairing.pair == null
                        ? null
                        : QrImageView(
                            data: pairing.pair!.url,
                            backgroundColor: qrPaper,
                          ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    pairing.pair?.spaced ?? '',
                    style: uiStyle(
                      context,
                      size: 34,
                      weight: FontWeight.w700,
                      color: fgBright,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    } else {
      final buttons = lost
          ? [
              AppButton(
                key: const Key('delete-forgotten'),
                label: tr('Delete profile'),
                variant: ButtonVariant.danger,
                isTV: isTV,
                autofocus: true,
                onPressed: remove,
              ),
            ]
          : waiting != null
          ? [
              AppButton(
                label: copied ? tr('Link copied') : tr('Copy link'),
                isTV: isTV,
                autofocus: true,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: '$waiting'));
                  if (mounted) setState(() => copied = true);
                },
              ),
              AppButton(label: tr('Cancel'), isTV: isTV, onPressed: stop),
            ]
          : [
              AppButton(
                key: const Key('forgot-sign-in'),
                label: tr('Sign in again'),
                filled: true,
                isTV: isTV,
                autofocus: true,
                onPressed: busy ? null : signIn,
              ),
            ];
      body = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isTV ? 760 : 560),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading(box.maxWidth),
              const SizedBox(height: 16),
              Text(
                lost
                    ? tr(
                        '{name} is in no Otakase account, so the code cannot be reset. You can delete the profile from this device and make a new one.',
                        {'name': profile.name},
                      )
                    : waiting != null
                    ? tr(
                        'Finish signing in in your browser, then come back '
                        'here.',
                      )
                    : tr(
                        'Sign in to the Otakase account {name} is in. Then set a new code.',
                        {'name': profile.name},
                      ),
                style: style(),
              ),
              if (problem != null) ...[const SizedBox(height: 16), problem],
              const SizedBox(height: 28),
              FrameOutdent(
                child: Wrap(spacing: 8, runSpacing: 8, children: buttons),
              ),
              if (!lost) ...[
                const SizedBox(height: 24),
                Text(
                  tr('After this, every device asks for the new code once.'),
                  style: style(color: muted),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: Column(
        children: [
          BooksHeader(isTV: isTV, back: !phoneNeeded),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  isTV ? 48 : 20,
                  24,
                  isTV ? 48 : 20,
                  math.max(MediaQuery.viewPaddingOf(context).bottom, 24),
                ),
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
