import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart';
import '../data/account.dart';
import '../data/account_center.dart';
import '../data/app_log.dart';
import '../data/auth.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'account_page.dart';
import 'components.dart';
import 'profile_lock.dart';
import '../words/words.dart';

/// The first page of a new profile: signing in to an Otakase account, or
/// going on without one. A TV shows a code for a phone to scan.
class SignInStep extends StatefulWidget {
  const SignInStep({
    super.key,
    required this.services,
    required this.isTV,
    required this.adding,
    required this.first,
    required this.onNext,
  });
  final AppServices services;
  final bool isTV;

  /// Someone else already has a profile here.
  final bool adding;
  final FocusNode first;

  /// The profile goes on to its questions: in this account, or in none.
  final Future<void> Function(AccountSession? account) onNext;
  @override
  State<SignInStep> createState() => _SignInStepState();
}

class _SignInStepState extends State<SignInStep> {
  AccountCenter? get center => widget.services.profiles?.accounts;
  AccountManager? get accounts => center?.manager;
  late final bool phoneNeeded = widget.isTV && !isDesktop;

  /// The accounts of the people already here. A new profile joins theirs
  /// when they sign in once more; any other account brings its own.
  late final Set<String> known;

  /// How many sign-ins there were when this page came up.
  late int signIns;
  PairWatcher? pairing;

  /// The page open in the browser, while it is waited for.
  Uri? waiting;
  bool opening = false, copied = false;

  /// The account whose profiles are on their way.
  AccountSession? arriving;
  bool failed = false;
  String? error;

  @override
  void initState() {
    super.initState();
    known = {
      for (final p in [...?widget.services.profiles?.profiles])
        if (p.account.isNotEmpty) p.account,
    };
    final accounts = this.accounts;
    if (accounts == null) return;
    signIns = accounts.signIns;
    accounts.addListener(accountsChanged);
    // Signed in just as the app closed: nobody uses that account yet.
    final waited = accounts.accounts
        .where((a) => !known.contains(a.id))
        .firstOrNull;
    if (waited != null) {
      unawaited(settle(waited));
    } else if (phoneNeeded) {
      pairing = PairWatcher(
        start: accounts.startPair,
        poll: (pair) async => await accounts.pollPair(pair) != null,
      );
    }
  }

  @override
  void dispose() {
    accounts?.removeListener(accountsChanged);
    pairing?.dispose();
    if (waiting != null) unawaited(accounts!.cancel());
    super.dispose();
  }

  void accountsChanged() {
    final accounts = this.accounts!;
    if (accounts.signIns != signIns) {
      signIns = accounts.signIns;
      unawaited(settle(accounts.accounts.last));
    } else if (accounts.lastError != null && waiting != null && mounted) {
      setState(() {
        waiting = null;
        error = accounts.lastError;
      });
    }
  }

  Future<void> settle(AccountSession session) async {
    if (!mounted) return;
    setState(() {
      arriving = session;
      waiting = null;
      failed = false;
      error = null;
    });
    try {
      final brought = await center!.settleSetup(
        session,
        known: known.contains(session.id),
      );
      if (!brought && mounted) await widget.onNext(session);
    } catch (caught) {
      logCaught('first_start', caught);
      if (!mounted) return;
      setState(() {
        failed = true;
        error = errorMessage(caught);
      });
    }
  }

  Future<void> open(String provider) async {
    setState(() {
      opening = true;
      copied = false;
      error = null;
    });
    try {
      final page = await accounts!.begin(
        desktop: isDesktop,
        provider: provider,
      );
      await openWebPage(page);
      if (mounted && arriving == null) setState(() => waiting = page);
    } catch (caught) {
      if (mounted) setState(() => error = errorMessage(caught));
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> stop() async {
    setState(() => waiting = null);
    await accounts!.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final problem = error;
    final steps = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (problem != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              problem,
              style: roleStyle(context, TextRole.body, color: warn),
            ),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        if (arriving != null)
          settling(context)
        else if (waiting != null)
          browser(context)
        else if (pairing case final pairing?)
          ListenableBuilder(
            listenable: pairing,
            builder: (context, _) => code(context, pairing),
          )
        else ...[
          if (accounts != null) ...[
            for (final provider in LoginProvider.values)
              LogoButton(
                key: ValueKey('setup-${provider.name}'),
                logo: Image.asset(
                  'assets/brand/${provider.name}.png',
                  width: 22,
                  height: 22,
                  filterQuality: FilterQuality.medium,
                ),
                label: tr('Continue with {title}', {'title': provider.title}),
                fill: provider.fill,
                ink: provider.ink,
                isTV: widget.isTV,
                focusNode: provider.index == 0 ? widget.first : null,
                onPressed: opening ? null : () => open(provider.name),
              ),
          ],
          without(context),
        ],
      ],
    );
    return isDesktop
        ? ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: steps,
          )
        : steps;
  }

  Widget settling(BuildContext context) => failed
      ? FrameOutdent(
          child: Wrap(
            children: [
              AppButton(
                label: tr('Try again'),
                filled: true,
                isTV: widget.isTV,
                autofocus: true,
                onPressed: () => settle(arriving!),
              ),
              AppButton(
                label: tr('Continue without account'),
                isTV: widget.isTV,
                onPressed: () => widget.onNext(null),
              ),
            ],
          ),
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                tr('Signed in as {name}.', {'name': arriving!.name}),
                style: roleStyle(context, TextRole.body),
              ),
            ),
            const SizedBox(height: KageSpace.s4),
            WorkingLine(label: tr('Getting your profiles')),
          ],
        );

  Widget browser(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr('Finish signing in in your browser, then come back here.'),
        style: roleStyle(context, TextRole.body),
      ),
      const SizedBox(height: KageSpace.s3),
      FrameOutdent(
        child: Wrap(
          children: [
            AppButton(
              label: copied ? tr('Link copied') : tr('Copy link'),
              isTV: widget.isTV,
              autofocus: true,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: '$waiting'));
                if (mounted) setState(() => copied = true);
              },
            ),
            AppButton(label: tr('Cancel'), isTV: widget.isTV, onPressed: stop),
          ],
        ),
      ),
    ],
  );

  Widget code(BuildContext context, PairWatcher pairing) {
    final pair = pairing.pair;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 256,
              height: 256,
              color: pair == null ? panelRaised : qrPaper,
              padding: const EdgeInsets.all(12),
              child: pair == null
                  ? null
                  : QrImageView(
                      data: pair.url,
                      padding: EdgeInsets.zero,
                      backgroundColor: qrPaper,
                      semanticsLabel: tr('Sign-in code for a phone'),
                    ),
            ),
            const SizedBox(width: KageSpace.s6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.adding
                        ? tr('Scan with their phone')
                        : tr('Scan with your phone'),
                    style: roleStyle(context, TextRole.heading),
                  ),
                  const SizedBox(height: KageSpace.s1),
                  Text(
                    widget.adding
                        ? tr(
                            'They sign in with Discord or Google. Their book '
                            'lands on this shelf.',
                          )
                        : tr(
                            'Sign in there with Discord or Google. The TV goes '
                            'on by itself.',
                          ),
                    style: roleStyle(context, TextRole.body),
                  ),
                  const SizedBox(height: KageSpace.s3),
                  Text(
                    pair?.spaced ?? '',
                    style: uiStyle(
                      context,
                      size: 38,
                      weight: FontWeight.w700,
                      color: fgBright,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: KageSpace.s1),
                  if (pairing.error case final problem?) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        problem,
                        style: roleStyle(context, TextRole.meta, color: warn),
                      ),
                    ),
                    FrameOutdent(
                      child: AppButton(
                        label: tr('New code'),
                        size: ButtonSize.sm,
                        isTV: true,
                        onPressed: pairing.renew,
                      ),
                    ),
                  ] else
                    Text(
                      tr(
                        'Already have Otakase on your phone? Type this in '
                        'Accounts, Add a TV.',
                      ),
                      style: roleStyle(context, TextRole.meta),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: KageSpace.s5),
        without(context),
      ],
    );
  }

  /// Going on without a login of their own.
  Widget without(BuildContext context) {
    final device = deviceWord(context);
    if (!widget.adding) {
      return Column(
        crossAxisAlignment: phoneNeeded
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.stretch,
        children: [
          FrameOutdent(
            child: AppButton(
              key: const Key('setup-guest'),
              label: tr('Continue without account'),
              isTV: widget.isTV,
              focusNode: accounts == null || phoneNeeded ? widget.first : null,
              onPressed: () => widget.onNext(null),
            ),
          ),
          if (!phoneNeeded) ...[
            const SizedBox(height: KageSpace.s2),
            Text(
              tr(
                'No account? Everything stays on this {device}. You can sign in later.',
                {'device': device},
              ),
              style: roleStyle(context, TextRole.meta),
            ),
          ],
        ],
      );
    }
    final joinable = [
      for (final a in accounts?.accounts ?? const <AccountSession>[])
        if (known.contains(a.id)) a,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (accounts != null && !phoneNeeded)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KageSpace.s3),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  const Expanded(child: Divider(height: 1, color: line)),
                  Container(
                    constraints: BoxConstraints(maxWidth: box.maxWidth - 32),
                    padding: const EdgeInsets.symmetric(
                      horizontal: KageSpace.s3,
                    ),
                    child: Text(
                      tr('or without their own login'),
                      textAlign: TextAlign.center,
                      style: roleStyle(context, TextRole.meta),
                    ),
                  ),
                  const Expanded(child: Divider(height: 1, color: line)),
                ],
              ),
            ),
          ),
        for (final account in joinable)
          _Choice(
            key: ValueKey('setup-join-${account.id}'),
            icon: LucideIcons.users,
            title: tr('Under {name}’s account', {'name': account.name}),
            subtitle: tr('For kids or family. Syncs with your devices.'),
            isTV: widget.isTV,
            focusNode: phoneNeeded && account == joinable.first
                ? widget.first
                : null,
            onPressed: () => settle(account),
          ),
        _Choice(
          key: const Key('setup-guest'),
          icon: switch (AppLayout.screenOf(context)) {
            TypeScreen.tv => LucideIcons.tv,
            TypeScreen.desktop => LucideIcons.monitor,
            TypeScreen.phone => LucideIcons.smartphone,
          },
          title: tr('Only on this {device}', {'device': device}),
          subtitle: tr('No account. Can sign in later.'),
          isTV: widget.isTV,
          focusNode: accounts == null || phoneNeeded && joinable.isEmpty
              ? widget.first
              : null,
          onPressed: () => widget.onNext(null),
        ),
      ],
    );
  }
}

enum LoginProvider {
  discord('Discord', discordFill, discordInk),
  google('Google', googleFill, googleInk);

  const LoginProvider(this.title, this.fill, this.ink);
  final String title;
  final Color fill, ink;
}

/// A wide button that starts with a small picture: whose login it is, or which
/// language.
class LogoButton extends StatelessWidget {
  const LogoButton({
    super.key,
    required this.logo,
    required this.label,
    required this.fill,
    required this.ink,
    required this.isTV,
    required this.onPressed,
    this.border,
    this.focusNode,
    this.onFocused,
  });
  final Widget logo;
  final String label;
  final Color fill, ink;
  final Color? border;
  final bool isTV;
  final VoidCallback? onPressed, onFocused;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => FrameOutdent(
    child: FocusBox(
      isTV: isTV,
      focusNode: focusNode,
      radius: KageRadius.button,
      onFocused: onFocused,
      onPressed: onPressed,
      child: Container(
        constraints: BoxConstraints(
          minHeight: AppButton.heightOf(ButtonSize.md, isTV),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: fill,
          border: border == null ? null : Border.all(color: border!),
          borderRadius: BorderRadius.circular(KageRadius.button),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(child: logo),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                style: uiStyle(context, weight: FontWeight.w600, color: ink),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isTV,
    required this.onPressed,
    this.focusNode,
  });
  final IconData icon;
  final String title, subtitle;
  final bool isTV;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => FrameOutdent(
    child: FocusBox(
      isTV: isTV,
      focusNode: focusNode,
      radius: KageRadius.tile,
      onPressed: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: panel,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(KageRadius.tile),
        ),
        child: Row(
          children: [
            Icon(icon, size: isTV ? 24 : 20, color: muted),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: roleStyle(context, TextRole.label)),
                  Text(subtitle, style: roleStyle(context, TextRole.meta)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const Icon(LucideIcons.chevronRight, size: 20, color: muted),
          ],
        ),
      ),
    ),
  );
}
