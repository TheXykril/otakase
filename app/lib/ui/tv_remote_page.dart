import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../cast/cast.dart';
import '../data/tv_remote.dart';
import '../services.dart';
import 'components.dart';
import 'device_status.dart';
import 'remote_now_playing.dart';
import 'screen_orientation.dart';
import '../host.dart';
import '../words/words.dart';

class TVRemotePage extends StatefulWidget {
  const TVRemotePage({
    super.key,
    required this.services,
    required this.isTV,
    this.pairCode,
    this.findTVs = discoverTVs,
    this.firewall,
    this.pick = false,
  });
  final AppServices services;
  final bool isTV;
  final RemotePairCode? pairCode;
  final Future<List<TVDevice>> Function() findTVs;

  /// Asks and opens this computer's firewall; the core's by default.
  final RemoteFirewall? firewall;

  /// Goes back with the TV that was chosen in place of opening its remote.
  final bool pick;
  @override
  State<TVRemotePage> createState() => _TVRemotePageState();
}

class _TVRemotePageState extends State<TVRemotePage> {
  TVRemote get remote => widget.services.tvRemote;
  List<TVDevice> devices = [];
  RemoteLink? get link => widget.services.remoteLink.value;
  Set<String> mine = {};
  Timer? timer;
  String? error, firewallNote;
  bool busy = false, canAllow = false, allowing = false;
  late final RemoteFirewall firewall =
      widget.firewall ?? CoreFirewall(CastClient(widget.services.core));
  @override
  void initState() {
    super.initState();
    if (widget.isTV) {
      unawaited(newCode());
      if (Host.linux || Host.windows) unawaited(checkFirewall());
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      // The remote is held like a phone, never turned sideways.
      ScreenOrientation.lockUpright();
      unawaited(scan());
      if (widget.pairCode case final code?) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => pair(code.device, initial: code.code),
        );
      }
    }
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

  Future<void> scan() async {
    await remote.initialize();
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
      devices = remote.paired;
    });
    try {
      try {
        await const MethodChannel('otakase/device')
            .invokeMethod<void>('localDiscovery', true);
      } catch (caught) {
        logCaught('tv_remote_page', caught);
        /* Ethernet needs no Wi-Fi lock. */
      }
      final lookups = await Future.wait([widget.findTVs(), accountTVs()]);
      final found = lookups[0], account = lookups[1];
      if (!mounted) return;
      for (final tv in found) {
        remote.found(tv);
      }
      setState(() {
        mine = {for (final tv in account) tv.id};
        devices = {
          for (final tv in [...account, ...remote.paired, ...found]) tv.id: tv,
        }.values.toList();
      });
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      try {
        await const MethodChannel('otakase/device')
            .invokeMethod<void>('localDiscovery', false);
      } catch (caught) {
        logCaught('tv_remote_page', caught);
        /* The lock is optional. */
      }
      if (mounted) setState(() => busy = false);
    }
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

  /// TVs and computers online on this profile's Otakase account.
  Future<List<TVDevice>> accountTVs() async {
    if (!widget.services.store.flag('RemoteAnywhere')) return const [];
    try {
      return await widget.services.relay.tvs();
    } catch (caught) {
      logCaught('tv_remote_page', caught);
      return const [];
    }
  }

  /// Controls a paired [tv] and opens its remote.
  void connect(TVDevice tv) {
    if (widget.pick) return Navigator.pop(context, tv);
    widget.services.controlTV(tv, findTVs: widget.findTVs);
    setState(() => error = null);
    unawaited(openRemote());
  }

  Future<void> openRemote() => Navigator.push(
    context,
    OtakaseRoute<void>(
      builder: (_) => RemoteNowPlaying(services: widget.services),
    ),
  );

  /// Taps on a TV that is not paired yet: newer TVs ask on screen, older
  /// ones show a code to type.
  Future<void> pair(TVDevice tv, {String initial = ''}) async {
    if (initial.isEmpty && tv.version >= 2) {
      final allowed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _AskDialog(
          tv: tv,
          remote: remote,
          phoneName: widget.services.tvRemote.name,
        ),
      );
      if (allowed == true && mounted) connect(tv);
      return;
    }
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _PairDialog(name: tv.name, initial: initial),
    );
    if (code == null || !mounted) return;
    try {
      await remote.pair(tv, code, phoneName: widget.services.tvRemote.name);
      if (mounted) connect(tv);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  Future<void> enterCode() async {
    final entry = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _CodeDialog(),
    );
    if (entry == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final tv = await remote.pairByCode(
        entry.$1,
        address: entry.$2,
        phoneName: widget.services.tvRemote.name,
        findTVs: widget.findTVs,
      );
      if (mounted) {
        setState(() {
          devices = {
            for (final d in [...remote.paired, ...devices]) d.id: d,
          }.values.toList();
        });
        connect(tv);
      }
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// The TV this phone controls now.
  Widget connected(RemoteLink current) {
    final colour = current.live ? ok : warn;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: BookTile(
        band: Icon(LucideIcons.tv, size: 26, color: colour),
        edge: colour,
        title: current.tv.name,
        children: [
          Text(
            remoteStateText(current),
            key: const Key('tv-link-state'),
            style: uiStyle(context, size: 15, color: colour),
          ),
          if (current.state == LinkState.lost && current.error != null)
            Text(
              current.error!,
              key: const Key('tv-link-problem'),
              style: uiStyle(context, size: 15, color: muted),
            ),
          if (current.status['has_player'] == true)
            Text(
              remoteVisible(widget.services, current.status)
                  ? '${current.status['title'] ?? ''}'
                  : tr('Playing on TV'),
              style: uiStyle(context, size: 15, color: muted),
            ),
          const SizedBox(height: KageSpace.s2),
          FrameOutdent(
            child: AppButton(
              key: const Key('tv-open-remote'),
              label: widget.pick ? tr('Use this one') : tr('Open remote'),
              filled: true,
              isTV: false,
              onPressed: () =>
                  widget.pick ? connect(current.tv) : unawaited(openRemote()),
            ),
          ),
        ],
      ),
    );
  }

  /// Another TV or computer that was found or paired before.
  Widget device(TVDevice tv) {
    final paired = remote.isPaired(tv.id), own = mine.contains(tv.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: FrameOutdent(
        child: FocusBox(
          radius: KageRadius.spine,
          // Paired, or on the same Otakase account: no Allow.
          onPressed: () => paired || own ? connect(tv) : unawaited(pair(tv)),
          child: BookTile(
            band: Icon(
              LucideIcons.tv,
              size: 26,
              color: paired || own ? fgBright : muted,
            ),
            title: tv.name,
            caption: paired
                ? tr('Paired')
                : own
                ? tr('Your account')
                : tr('Tap to pair'),
            trailing: const Icon(
              LucideIcons.chevronRight,
              size: 20,
              color: muted,
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    timer?.cancel();
    if (widget.isTV) remote.endPair();
    if (!widget.isTV) ScreenOrientation.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([remote, widget.services.remoteLink]),
    builder: (context, _) {
      final code = remote.code,
          left = remote.code?.expires.difference(DateTime.now()).inSeconds ?? 0;
      return Scaffold(
        appBar: pageBar(
          isTV: widget.isTV,
          leading: AppBackButton(autofocus: widget.isTV),
        ),
        body: ListView(
          padding: pagePadding(context),
          children: [
            PageHeading(
              widget.isTV ? tr('Phone remote') : tr('Control TV'),
              '繋',
            ),
            const SizedBox(height: 20),
            Text(
              tr('Keep both devices on the same local network.'),
              style: uiStyle(context, color: muted),
            ),
            const SizedBox(height: 20),
            if (widget.isTV) ...[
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
                    'On the phone open More > Control TV and tap this TV, then pick Allow here. Or scan with the phone camera, or tap Enter code.\nCode expires in {minutes} min {seconds} s.',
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
            ] else ...[
              if (link case final current?)
                ListenableBuilder(
                  listenable: current,
                  builder: (context, _) => connected(current),
                ),
              for (final tv in devices)
                if (tv.id != link?.tv.id) device(tv),
              if (!busy && devices.isEmpty && link == null)
                Text(
                  tr(
                    'Open More > Phone remote on the TV or computer. Scan its QR code with the phone camera, tap Enter code, or find TVs again.',
                  ),
                  style: uiStyle(context),
                ),
              const SizedBox(height: 12),
              // One primary action, the other beside it.
              FrameOutdent(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AppButton(
                      label: busy ? tr('Looking for TVs…') : tr('Find TVs'),
                      filled: devices.isEmpty && link == null,
                      autofocus: true,
                      isTV: false,
                      onPressed: busy ? null : scan,
                    ),
                    AppButton(
                      key: const Key('tv-enter-code'),
                      label: tr('Enter code'),
                      isTV: false,
                      onPressed: busy ? null : enterCode,
                    ),
                  ],
                ),
              ),
              if (widget.services.relay.setupHint case final hint?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    hint,
                    key: const Key('tv-away-hint'),
                    style: uiStyle(context, color: muted),
                  ),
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

class _PairDialog extends StatefulWidget {
  const _PairDialog({required this.name, required this.initial});
  final String name, initial;
  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  late final text = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Pair with {name}', {'name': widget.name})),
    content: RemoteTextInput(
      isTV: AppLayout.tvOf(context),
      builder: (focus) => TextField(
        focusNode: focus,
        key: const Key('tv-pair-code'),
        controller: text,
        autofocus: true,
        maxLength: 6,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: tr('Code shown on TV')),
        onChanged: (_) => setState(() {}),
        onSubmitted: (v) {
          if (v.length == 6) Navigator.pop(context, v);
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      TextButton(
        onPressed: text.text.length == 6
            ? () => Navigator.pop(context, text.text)
            : null,
        child: Text(tr('Pair')),
      ),
    ],
  );
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog();
  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final code = TextEditingController(), address = TextEditingController();
  @override
  void dispose() {
    code.dispose();
    address.dispose();
    super.dispose();
  }

  bool get ready =>
      code.text.length == 6 &&
      (address.text.trim().isEmpty || parseTVAddress(address.text) != null);

  void submit() {
    if (ready) Navigator.pop(context, (code.text, address.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Enter the TV code')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('tv-code'),
          controller: code,
          autofocus: true,
          maxLength: 6,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: tr('Code shown on TV')),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => submit(),
        ),
        TextField(
          key: const Key('tv-address'),
          controller: address,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.:]')),
          ],
          decoration: InputDecoration(
            labelText: tr('Address shown on TV (optional)'),
            hintText: '192.168.1.20',
            errorText:
                address.text.trim().isEmpty ||
                    parseTVAddress(address.text) != null
                ? null
                : tr('Use the numbers shown under the code'),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => submit(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      TextButton(onPressed: ready ? submit : null, child: Text(tr('Pair'))),
    ],
  );
}

/// Phone side of asking a TV: shows the digits the TV shows next to its
/// Allow button and closes with true once the TV allowed this phone.
class _AskDialog extends StatefulWidget {
  const _AskDialog({
    required this.tv,
    required this.remote,
    required this.phoneName,
  });
  final TVDevice tv;
  final TVRemote remote;
  final String phoneName;
  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  String digits = '';
  String? error;
  bool cancelled = false;

  @override
  void initState() {
    super.initState();
    unawaited(run());
  }

  Future<void> run() async {
    try {
      await widget.remote.requestControl(
        widget.tv,
        phoneName: widget.phoneName,
        digits: (d) {
          if (mounted) setState(() => digits = d);
        },
        cancelled: () => cancelled || !mounted,
      );
      if (mounted && !cancelled) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  @override
  void dispose() {
    cancelled = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.tv.name),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          error ??
              (digits.isEmpty
                  ? tr('Asking the TV…')
                  : tr(
                      'Pick Allow on the TV. It shows these numbers too, so you know it is this phone.',
                    )),
          style: uiStyle(context, color: error == null ? fg : warn),
        ),
        if (error == null && digits.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Center(
              child: Text(
                digits,
                key: const Key('tv-ask-digits'),
                style: mono.copyWith(fontSize: 40, color: context.accentText),
              ),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () {
          cancelled = true;
          Navigator.pop(context, false);
        },
        child: Text(error == null ? tr('Cancel') : tr('Close')),
      ),
    ],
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
  Widget build(BuildContext context) => AlertDialog(
    icon: Icon(LucideIcons.smartphone, color: context.accent),
    title: Text(
      tr('{phone} wants to control this device', {'phone': widget.ask.phone}),
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('Check that the phone shows these numbers:'),
          textAlign: TextAlign.center,
          style: uiStyle(context, color: muted),
        ),
        const SizedBox(height: 12),
        Text(
          widget.ask.digits,
          key: const Key('tv-ask-digits'),
          style: mono.copyWith(fontSize: 40, color: context.accentText),
        ),
      ],
    ),
    actions: [
      TextButton(
        key: const Key('tv-ask-deny'),
        onPressed: () => close(false),
        child: Text(tr('Not now')),
      ),
      TextButton(
        key: const Key('tv-ask-allow'),
        autofocus: true,
        onPressed: () => close(true),
        child: Text(tr('Allow')),
      ),
    ],
  );
}
