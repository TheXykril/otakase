import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart';
import '../data/app_log.dart';
import '../data/tv_install.dart';
import '../services.dart';
import 'android_tv_steps.dart';
import 'community_extras_page.dart';
import '../words/words.dart';
import 'components.dart';
import 'samsung_tv_steps.dart';
import 'screen_orientation.dart';
import 'taste.dart';
import 'tv_install_art.dart';
import 'tv_install_view.dart';

/// Takes somebody who has never done this through putting Otakase on their
/// TV: one thing to do on every page, with the TV drawn as it should look and
/// the button to press in gold. Samsung and Android TVs start here alike, and
/// each kind goes on with its own steps.
class TVInstallPage extends StatefulWidget {
  const TVInstallPage({
    super.key,
    required this.services,
    this.install,
    this.tv,
  });
  final AppServices services;
  final TVInstall? install;

  /// The one to put it on, for a page that found it already.
  final HomeTV? tv;
  @override
  State<TVInstallPage> createState() => _TVInstallPageState();
}

class _TVInstallPageState extends State<TVInstallPage> implements TVHands {
  @override
  late final TVInstall install =
      widget.install ??
      TVInstall(
        widget.services.core,
        devBuilds: () => widget.services.store.flag('DevBuilds'),
        awake: widget.services.awake,
      );
  int step = 0;

  /// The one of several TVs that was picked, before it starts.
  HomeTV? picked;
  List<String> covers = const [];

  @override
  void initState() {
    super.initState();
    unawaited(
      wallCovers(widget.services).then((found) {
        if (mounted) setState(() => covers = found);
      }),
    );
    // The phone lies beside the remote or stays in the hand.
    ScreenOrientation.lockUpright();
    install.addListener(changed);
    if (widget.tv case final tv?) {
      install.found = [tv];
    } else {
      unawaited(install.look());
    }
    // The app itself comes once there is a TV for it.
    unawaited(install.package.check());
  }

  @override
  void dispose() {
    ScreenOrientation.release();
    install
      ..removeListener(changed)
      ..dispose();
    super.dispose();
  }

  /// A finished step is felt too: the person looks at the TV.
  void changed() {
    final now = view().step;
    if (now > step && step > 0) unawaited(HapticFeedback.mediumImpact());
    setState(() => step = now);
  }

  @override
  void tell(String action, [String value = '']) =>
      unawaited(install.tell(action, value));

  Future<void> attempt(Future<void> Function() what) async {
    try {
      await what();
    } catch (caught) {
      logCaught('tv_install_page', caught);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorMessage(caught))));
    }
  }

  @override
  void signIn(String note) => unawaited(attempt(() => install.signIn(note)));

  Future<void> typeAddress() async {
    final address = await showDialog<String>(
      context: context,
      builder: (_) => const _AddressDialog(),
    );
    if (address != null && mounted) await install.choose(address);
  }

  Future<void> leave() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Stop here?')),
        content: Text(
          tr('What you did on the TV stays done. You can go on another time.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Go on')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Stop')),
          ),
        ],
      ),
    );
    if (sure == true && mounted) Navigator.pop(context);
  }

  @override
  void close() => Navigator.pop(context);

  void openHelp(TVView at) => unawaited(
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: panel,
      builder: (context) => TVHelp(
        at.help,
        button: at.helpButton,
        onReport: () => unawaited(
          openSubPage<void>(
            this.context,
            ReportPage(
              services: widget.services,
              isTV: false,
              initialTitle: tr('Put on a TV: {title}', {'title': at.title}),
            ),
            isTV: false,
          ),
        ),
      ),
    ),
  );

  TVView view() {
    if (install.unpublished) {
      return TVView(
        0,
        const TVDark(),
        tr('Not out yet'),
        tr(
          'The newest Otakase comes without an app for Samsung TVs. If somebody gave you the app file, you can use that.',
        ),
        buttons: [
          (tr('Choose the file'), () => unawaited(attempt(install.chooseFile))),
          (tr('Back'), close),
        ],
        help: '${tr('The file ends with .tpk.')} $sameWiFi',
      );
    }
    final status = install.status;
    if (status == null) return finding();
    return status.tv.samsung
        ? SamsungTVSteps(this, covers).view(status)
        : AndroidTVSteps(this, covers).view(status);
  }

  /// Before a TV is chosen.
  TVView finding() {
    final found = install.found;
    void again() {
      picked = null;
      unawaited(install.look());
    }

    void type() => unawaited(typeAddress());
    if (found == null) {
      return TVView(
        1,
        TVKanji('探'),
        tr('Looking for your TV'),
        tr('Is it on? It has to use the same Wi‑Fi as this phone.'),
        waits: tr('Looking'),
        help: sameWiFi,
      );
    }
    if (install.problem == 'lost') {
      return TVView(
        1,
        const TVDark(),
        tr('That TV does not answer'),
        tr('Turn the TV on. It has to use the same Wi‑Fi as this phone.'),
        buttons: [(tr('Look again'), again), (tr('Type its address'), type)],
        help: sameWiFi,
      );
    }
    if (install.problem == 'no_network') {
      return TVView(
        1,
        const TVDark(),
        tr('Turn on Wi‑Fi'),
        tr('This phone and the TV have to use the same Wi‑Fi.'),
        buttons: [(tr('Look again'), again)],
        help: sameWiFi,
      );
    }
    switch (found) {
      case []:
        return TVView(
          1,
          const TVDark(),
          tr('No TV found'),
          tr('Turn the TV on. It has to use the same Wi‑Fi as this phone.'),
          buttons: [(tr('Look again'), again), (tr('Type its address'), type)],
          help:
              '$sameWiFi ${tr('TVs of other kinds take no app like Otakase. Cast to those: play something on the phone, then press the cast button.')}',
        );
      case [final tv] when tv.tooOld:
        return SamsungTVSteps.tooOld(tv, install.look);
      case [final tv]:
        return ready(tv, (tr('Not this TV'), again));
      case _ when picked != null:
        return ready(picked!, (
          tr('Another TV'),
          () => setState(() => picked = null),
        ));
      default:
        return TVView(
          1,
          const TVKanji('選'),
          tr('Which one is your TV?'),
          '',
          choices: [
            for (final tv in found)
              (
                tv.tooOld
                    ? tr('{label} (too old)', {'label': tv.label})
                    : tv.label,
                tv.tooOld
                    ? () => unawaited(install.choose(tv.address))
                    : () => setState(() => picked = tv),
              ),
          ],
          buttons: [(tr('None, look again'), again)],
          help:
              '$sameWiFi ${tr('The names are the ones the TVs give themselves, in their settings.')}',
          helpButton: (tr('Type its address'), type),
        );
    }
  }

  /// What to have at hand, before anything happens on [tv].
  TVView ready(HomeTV tv, (String, VoidCallback) other) => TVView(
    1,
    TVNamed(tv.label, tv.kind),
    tr('Put Otakase on this TV?'),
    '',
    needs: [
      (
        Icon(LucideIcons.clock, size: 30, color: sealGold),
        tv.samsung
            ? tr('It takes about 10 minutes.')
            : tr('It takes a few minutes.'),
      ),
      (
        const SmallRemote(),
        tr('Take the remote of the TV. This phone shows what to press.'),
      ),
      if (tv.samsung)
        (
          Icon(LucideIcons.userRound, size: 30, color: sealGold),
          tr('You need a Samsung account. You can make one on the way.'),
        ),
    ],
    buttons: [
      (trAs('do', 'Start'), () => unawaited(install.choose(tv.address))),
      other,
    ],
    help:
        '$sameWiFi ${tr('A TV that is off does not show up here. If yours never does, you can type its address.')}',
    helpButton: (tr('Type its address'), () => unawaited(typeAddress())),
    of: tv.samsung ? SamsungTVSteps.of : AndroidTVSteps.of,
  );

  @override
  Widget build(BuildContext context) {
    final at = view();
    final step = install.status?.step;
    final free =
        step == null ||
        step == TVStep.done ||
        step == TVStep.failed ||
        step == TVStep.replace;
    return PopScope(
      canPop: free,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(leave());
      },
      child: Scaffold(
        backgroundColor: bgDeep,
        body: SafeArea(
          top: false,
          child: TVInstallView(at, onHelp: () => openHelp(at)),
        ),
      ),
    );
  }
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog();
  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final text = TextEditingController();
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  bool get ready =>
      InternetAddress.tryParse(text.text.trim())?.type ==
      InternetAddressType.IPv4;

  void submit() {
    if (ready) Navigator.pop(context, text.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Address of the TV')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(
            'It is in the settings of the TV, under Network, as IP address. On a Samsung TV: Settings, All Settings, Connection, Network, Network Status, IP Settings. On an Android TV: Settings, Network & Internet, then the name of your Wi-Fi.',
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: text,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9.]')),
          ],
          decoration: const InputDecoration(hintText: '192.168.1.20'),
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
      TextButton(onPressed: ready ? submit : null, child: Text(tr('Use it'))),
    ],
  );
}
