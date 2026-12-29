import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart';
import '../cast/cast.dart';
import '../data/tv_remote.dart';
import '../services.dart';
import 'add_tv_page.dart' show MatchNumber;
import 'components.dart';
import 'over_others_offer.dart';
import 'top_line.dart';
import '../host.dart';
import '../words/words.dart';

/// The TV's or computer's side of the phone remote: the code to pair with,
/// and which phones may control it.
class PhoneRemotePage extends StatefulWidget {
  const PhoneRemotePage({super.key, required this.services, this.firewall});
  final AppServices services;

  /// Asks and opens this computer's firewall; the core's by default.
  final RemoteFirewall? firewall;
  @override
  State<PhoneRemotePage> createState() => _PhoneRemotePageState();
}

class _PhoneRemotePageState extends State<PhoneRemotePage> {
  TVRemote get remote => widget.services.tvRemote;
  Timer? timer;
  String? error, firewallNote;
  bool busy = false, canAllow = false, allowing = false;
  late final RemoteFirewall firewall =
      widget.firewall ?? CoreFirewall(CastClient(widget.services.core));

  @override
  void initState() {
    super.initState();
    unawaited(newCode());
    if (Host.linux || Host.windows) unawaited(checkFirewall());
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> newCode() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await remote.beginPair();
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> checkFirewall() async {
    final open = await firewall.canAllow();
    if (mounted) setState(() => canAllow = open);
  }

  /// Opens the remote's port behind the system's password prompt, so a
  /// phone can reach this computer without anyone typing firewall rules.
  Future<void> allowFirewall() async {
    setState(() {
      allowing = true;
      firewallNote = null;
    });
    final opened = await firewall.allow();
    if (!mounted) return;
    setState(() {
      allowing = false;
      firewallNote = opened
          ? tr('Phones can reach this computer now. Pair again on the phone.')
          : tr('The firewall was not opened.');
    });
  }

  /// On the TV: whether phones on other networks reach it, and how.
  String awayLine() {
    final services = widget.services;
    if (!services.store.flag('RemoteAnywhere')) {
      return tr(
        'Phone remote from anywhere is off in Settings, so only phones '
        'on the same Wi-Fi control this device.',
      );
    }
    if (services.accountRoute?.call() != null) {
      return tr(
        'Phones signed in to your Otakase account control this device '
        'from any network too. Keep Otakase open here.',
      );
    }
    return tr(
      'Sign in to your Otakase account here and on the phone to '
      'control this device from another network.',
    );
  }

  @override
  void dispose() {
    timer?.cancel();
    remote.endPair();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: remote,
    builder: (context, _) {
      final code = remote.code,
          left = remote.code?.expires.difference(DateTime.now()).inSeconds ?? 0;
      return Scaffold(
        appBar: PageBar(
          isTV: true,
          leading: const AppBackButton(autofocus: true),
        ),
        body: ListView(
          padding: pagePadding(context),
          children: [
            PageHeading(tr('Phone remote'), '繋'),
            const SizedBox(height: 20),
            Text(
              tr('Keep both devices on the same local network.'),
              style: uiStyle(context, color: muted),
            ),
            const SizedBox(height: 20),
            ...[
              if (code != null && left > 0) ...[
                Center(
                  child: ColoredBox(
                    color: qrPaper,
                    child: QrImageView(data: code.qr.toString(), size: 184),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  code.code,
                  textAlign: TextAlign.center,
                  style: mono.copyWith(fontSize: 38, color: context.accentText),
                ),
                if (code.device.host.isNotEmpty)
                  Text(
                    tr('Address {address}', {
                      'address': code.device.port == tvDiscoveryPort
                          ? code.device.host
                          : '${code.device.host}:${code.device.port}',
                    }),
                    key: const Key('tv-pair-address'),
                    textAlign: TextAlign.center,
                    style: mono.copyWith(fontSize: 22, color: muted),
                  ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'On the phone open More > Your screens, press Add a TV or computer, then Allow here. Or scan the code with the phone camera, or type it there.\nCode expires in {minutes} min {seconds} s.',
                    {'minutes': left ~/ 60, 'seconds': left % 60},
                  ),
                  textAlign: TextAlign.center,
                  style: uiStyle(context),
                ),
                if ((Host.linux || Host.windows || Host.macOS) && !canAllow)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      tr(
                        'Phone cannot find this computer? Allow port {port} (TCP and UDP) in its firewall, or type the address on the phone.',
                        {'port': tvDiscoveryPort},
                      ),
                      textAlign: TextAlign.center,
                      style: uiStyle(context, color: muted),
                    ),
                  ),
                const SizedBox(height: 20),
              ],
              if (canAllow) ...[
                Text(
                  tr(
                    'Phone cannot reach this computer? Its firewall is on. Allow the phone remote through it once.',
                  ),
                  textAlign: TextAlign.center,
                  style: uiStyle(context, color: muted),
                ),
                const SizedBox(height: 12),
                AppButton(
                  key: const Key('tv-remote-allow'),
                  label: allowing
                      ? tr('Waiting for password…')
                      : tr('Allow phone remote'),
                  isTV: true,
                  onPressed: allowing ? null : allowFirewall,
                ),
                if (firewallNote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      firewallNote!,
                      textAlign: TextAlign.center,
                      style: uiStyle(context, color: muted),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  awayLine(),
                  key: const Key('tv-away-line'),
                  style: uiStyle(context, color: muted),
                ),
              ),
              if (Host.tv && widget.services.accountRoute?.call() != null)
                OverOthersOffer(
                  title: tr('Open for your phone'),
                  text: tr(
                    'Press play on your phone, and Otakase opens on this TV '
                    'even when it is closed.',
                  ),
                  isTV: true,
                  padding: const EdgeInsets.only(bottom: KageSpace.s5),
                ),
              AppButton(
                label: code != null && left > 0
                    ? tr('New pairing code')
                    : tr('Show pairing code'),
                autofocus: true,
                isTV: true,
                onPressed: busy ? null : newCode,
              ),
              const SizedBox(height: 12),
              AppButton(
                label: tr('Forget paired phones'),
                isTV: true,
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text(tr('Forget paired phones?')),
                      actions: [
                        TextButton(
                          autofocus: true,
                          onPressed: () => Navigator.pop(c, false),
                          child: Text(tr('Keep phones')),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(tr('Forget')),
                        ),
                      ],
                    ),
                  );
                  if (yes == true) await remote.forgetPhones();
                },
              ),
            ],
            if (error case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(problem, style: uiStyle(context, color: warn)),
              ),
          ],
        ),
      );
    },
  );
}

/// TV side: a phone asks to control this TV. Shown over whatever is open,
/// the player too, and closes on its own when the ask runs out.
class RemoteAskDialog extends StatefulWidget {
  const RemoteAskDialog({super.key, required this.remote, required this.ask});
  final TVRemote remote;
  final RemoteAsk ask;
  @override
  State<RemoteAskDialog> createState() => _RemoteAskDialogState();
}

class _RemoteAskDialogState extends State<RemoteAskDialog> {
  Timer? expiry;
  bool answered = false;

  @override
  void initState() {
    super.initState();
    widget.remote.addListener(changed);
    expiry = Timer(
      widget.ask.expires.difference(DateTime.now()),
      () => close(false),
    );
  }

  void changed() {
    if (widget.remote.ask?.id != widget.ask.id) close(false);
  }

  void close(bool allow) {
    if (answered || !mounted) return;
    answered = true;
    if (allow) {
      unawaited(widget.remote.allowAsk());
    } else if (widget.remote.ask?.id == widget.ask.id) {
      widget.remote.denyAsk();
    }
    Navigator.pop(context);
  }

  @override
  void dispose() {
    expiry?.cancel();
    widget.remote.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final number = MatchNumber(widget.ask.digits, size: 190);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Heading(
          child: Text(
            tr('{phone} wants to control this device', {
              'phone': widget.ask.phone,
            }),
            style: uiStyle(
              context,
              size: 28,
              weight: FontWeight.w700,
              color: fgBright,
              height: 1.2,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          tr('Allow it if it shows the same number.'),
          style: uiStyle(context, height: 1.4),
        ),
        const SizedBox(height: 26),
        FrameOutdent(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppButton(
                key: const Key('tv-ask-allow'),
                label: tr('Allow'),
                filled: true,
                autofocus: true,
                isTV: true,
                onPressed: () => close(true),
              ),
              AppButton(
                key: const Key('tv-ask-deny'),
                label: tr('No'),
                isTV: true,
                onPressed: () => close(false),
              ),
            ],
          ),
        ),
      ],
    );
    return Dialog(
      backgroundColor: panel,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: lineStrong),
        borderRadius: BorderRadius.circular(KageRadius.lg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(48),
          child: LayoutBuilder(
            builder: (context, box) => box.maxWidth < 520
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [number, const SizedBox(height: 24), words],
                  )
                : Row(
                    children: [
                      Expanded(flex: 11, child: words),
                      const SizedBox(width: 40),
                      Expanded(flex: 9, child: Center(child: number)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
