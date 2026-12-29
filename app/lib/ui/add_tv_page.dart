import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart' show errorMessage;
import '../data/app_log.dart';
import '../data/tv_remote.dart';
import '../desktop/desktop_core.dart';
import '../host.dart';
import '../services.dart';
import 'components.dart';
import 'top_line.dart';
import 'gold.dart';
import 'screen_orientation.dart';
import 'screens_page.dart' show findTVs;
import 'tv_page.dart';
import '../words/words.dart';

/// Adds a TV and opens its page.
Future<void> addTV(
  BuildContext context,
  AppServices services, {
  RemotePairCode? pairCode,
}) async {
  final navigator = Navigator.of(context);
  final tv = await navigator.push(
    OtakaseRoute<TVDevice>(
      builder: (_) => AddTVPage(services: services, pairCode: pairCode),
    ),
  );
  if (tv == null) return;
  services.controlTV(tv);
  await navigator.push(
    OtakaseRoute<void>(builder: (_) => TVPage(services: services)),
  );
}

/// Makes this device the remote of a TV or computer with Otakase: the same
/// gold number stands on both until Allow is pressed there. Goes back with
/// the TV that was added.
class AddTVPage extends StatefulWidget {
  const AddTVPage({
    super.key,
    required this.services,
    this.tv,
    this.pairCode,
    this.findTVs = discoverTVs,
  });
  final AppServices services;

  /// The one to ask, when it was found already.
  final TVDevice? tv;

  /// What the code on the TV said, scanned with the camera.
  final RemotePairCode? pairCode;
  final Future<List<TVDevice>> Function() findTVs;
  @override
  State<AddTVPage> createState() => _AddTVPageState();
}

class _AddTVPageState extends State<AddTVPage> {
  TVRemote get remote => widget.services.tvRemote;

  /// The TVs found that are not controlled yet.
  List<TVDevice> found = const [];
  bool looking = false;

  /// The one asked, with the number on both screens.
  TVDevice? asked;
  String digits = '', error = '';

  /// [asked] is paired by the code it shows: that was scanned, or the TV is
  /// too old to be asked.
  late bool byCode = widget.pairCode != null;

  /// Counts the asks, so that an answer to an earlier one is let go.
  int ask = 0;

  /// The seconds the TV still waits for Allow.
  int left = 0;
  Timer? clock;

  static const _waits = 60;

  @override
  void initState() {
    super.initState();
    ScreenOrientation.lockUpright();
    if (widget.pairCode case final code?) {
      asked = code.device;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(typeFor(code.device, code.code)),
      );
    } else if (widget.tv case final tv?) {
      unawaited(request(tv));
      unawaited(look(others: true));
    } else {
      unawaited(look());
    }
  }

  @override
  void dispose() {
    ask++;
    clock?.cancel();
    ScreenOrientation.release();
    super.dispose();
  }

  /// Looks for TVs, and asks the only one there is.
  Future<void> look({bool others = false}) async {
    setState(() {
      looking = true;
      if (!others) error = '';
    });
    await remote.initialize();
    final tvs = await findTVs(widget.services, widget.findTVs);
    if (!mounted) return;
    setState(() {
      looking = false;
      found = tvs;
    });
    if (asked == null && tvs.length == 1) await request(tvs.first);
  }

  void done(TVDevice tv) {
    if (mounted) Navigator.pop(context, tv);
  }

  /// Asks [tv] and waits for Allow there. Those too old to be asked show a
  /// code to type.
  Future<void> request(TVDevice tv) async {
    final mine = ++ask;
    clock?.cancel();
    setState(() {
      asked = tv;
      byCode = tv.version < 2;
      digits = error = '';
    });
    if (byCode) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await typeFor(tv);
      return;
    }
    bool gone() => !mounted || mine != ask;
    try {
      await remote.initialize();
      await remote.requestControl(
        tv,
        phoneName: remote.name,
        digits: (shown) {
          if (gone()) return;
          setState(() {
            digits = shown;
            left = _waits;
          });
          clock = Timer.periodic(const Duration(seconds: 1), (_) {
            if (left > 0) setState(() => left--);
          });
        },
        cancelled: gone,
      );
      if (!gone()) done(tv);
    } catch (caught) {
      if (gone()) return;
      clock?.cancel();
      setState(() {
        digits = '';
        error = errorMessage(caught);
      });
    }
  }

  /// Pairs with [tv] by the code it shows.
  Future<void> typeFor(TVDevice tv, [String initial = '']) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _PairDialog(name: tv.name, initial: initial),
    );
    if (code == null || !mounted) return;
    await pair(() async {
      await remote.pair(tv, code, phoneName: remote.name);
      return tv;
    });
  }

  Future<void> type() async {
    final entry = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _CodeDialog(),
    );
    if (entry == null || !mounted) return;
    ask++;
    clock?.cancel();
    setState(() {
      asked = null;
      digits = '';
    });
    await pair(
      () => remote.pairByCode(
        entry.$1,
        address: entry.$2,
        phoneName: remote.name,
        findTVs: widget.findTVs,
      ),
    );
  }

  Future<void> pair(Future<TVDevice> Function() how) async {
    setState(() {
      looking = true;
      error = '';
    });
    try {
      done(await how());
    } catch (caught) {
      if (mounted) setState(() => error = errorMessage(caught));
    } finally {
      if (mounted) setState(() => looking = false);
    }
  }

  /// Opens the camera of the phone, which reads the code and leads back here.
  Future<void> scan() async {
    var opened = false;
    try {
      opened =
          await const MethodChannel('otakase/device')
              .invokeMethod<bool>('openCamera') ??
          false;
    } catch (caught) {
      logCaught('add_tv_page', caught);
    }
    if (!opened && mounted) {
      setState(
        () => error = tr(
          'Open the camera of this phone and point it at the code on the TV.',
        ),
      );
    }
  }

  Widget row(Key key, IconData icon, String title, VoidCallback onPressed) =>
      FrameOutdent(
        by: 3,
        child: FocusBox(
          key: key,
          isTV: isDesktop,
          radius: KageRadius.spine,
          frameGap: 1,
          onPressed: onPressed,
          child: BookTile(
            height: 60,
            bandWidth: 60,
            band: Icon(icon, size: 22, color: fg),
            title: title,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: PageBar(
      isTV: isDesktop,
      leading: AppBackButton(autofocus: isDesktop),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: pagePadding(context),
          children: [
            PageHeading(tr('Add a TV'), '繋'),
            const SizedBox(height: 16),
            card(context),
            const SizedBox(height: 18),
            GoldBar(left / _waits, track: digits.isEmpty ? line : trackRest),
            const SizedBox(height: 34),
            Heading(
              child: Text(
                asked == null ? tr('Other ways') : tr('Not the right TV?'),
                style: uiStyle(context, color: muted),
              ),
            ),
            const SizedBox(height: 10),
            for (final tv in found)
              if (tv.id != asked?.id)
                row(
                  Key('add-tv-${tv.id}'),
                  LucideIcons.tv,
                  tv.name,
                  () => unawaited(request(tv)),
                ),
            if (Host.android)
              row(
                const Key('add-tv-scan'),
                LucideIcons.qrCode,
                tr('Scan the code on the TV'),
                () => unawaited(scan()),
              ),
            row(
              const Key('tv-enter-code'),
              LucideIcons.keyboard,
              tr('Type the code'),
              () => unawaited(type()),
            ),
          ],
        ),
      ),
    ),
  );

  /// What the TV has to do with it right now.
  Widget card(BuildContext context) {
    final tv = asked;
    final working = looking || tv != null && !byCode;
    final words = error.isNotEmpty
        ? error
        : digits.isNotEmpty
        ? isDesktop
              ? tr('It shows the same number. Press Allow there.')
              : tr('The TV shows the same number. Press Allow there.')
        : byCode && !looking
        ? tr('It shows a code. Type it here to pair with it.')
        : tv != null
        ? tr('Asking it…')
        : looking
        ? tr('Looking for TVs…')
        : found.isEmpty
        ? isDesktop
              ? tr(
                  'No TV found. Open Otakase on it, on the same Wi-Fi as this '
                  'computer.',
                )
              : tr(
                  'No TV found. Open Otakase on it, on the same Wi-Fi as this '
                  'phone.',
                )
        : tr('Which one?');
    return Container(
      constraints: const BoxConstraints(minHeight: 260),
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      decoration: BoxDecoration(
        color: panel,
        border: Border.all(color: lineStrong),
        borderRadius: BorderRadius.circular(KageRadius.lg),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (tv != null)
            Text(
              tv.name,
              textAlign: TextAlign.center,
              style: uiStyle(
                context,
                size: 18,
                weight: FontWeight.w600,
                color: fgBright,
              ),
            ),
          if (digits.isNotEmpty) ...[
            const SizedBox(height: 16),
            MatchNumber(digits, size: 118),
          ],
          SizedBox(height: tv == null ? 0 : 20),
          if (digits.isEmpty && error.isEmpty && working) ...[
            WorkingLine(label: words),
            const SizedBox(height: 16),
          ],
          Semantics(
            liveRegion: true,
            child: Text(
              words,
              key: const Key('add-tv-state'),
              textAlign: TextAlign.center,
              style: uiStyle(context, color: error.isEmpty ? fg : warn),
            ),
          ),
          if (digits.isEmpty && !looking && (error.isNotEmpty || !working))
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: AppButton(
                key: const Key('add-tv-again'),
                label: tv == null
                    ? tr('Look again')
                    : byCode
                    ? tr('Type its code')
                    : tr('Ask again'),
                icon: byCode ? LucideIcons.keyboard : LucideIcons.rotateCw,
                size: ButtonSize.sm,
                isTV: isDesktop,
                onPressed: () => unawaited(
                  tv == null
                      ? look()
                      : byCode
                      ? typeFor(tv)
                      : request(tv),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The number that stands on the TV and on the phone that asks it.
class MatchNumber extends StatelessWidget {
  const MatchNumber(this.digits, {super.key, required this.size});
  final String digits;
  final double size;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: MoltenMark(
      digits,
      key: const Key('tv-ask-digits'),
      style: display.copyWith(fontSize: size, height: 1),
    ),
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
      builder: (focus, resting) => TextField(
        focusNode: focus,
        readOnly: resting,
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
        RemoteTextInput(
          builder: (focus, resting) => TextField(
            focusNode: focus,
            readOnly: resting,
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
        ),
        RemoteTextInput(
          builder: (focus, resting) => TextField(
            focusNode: focus,
            readOnly: resting,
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
