// Why pausing for a silent call takes Android's Phone permission, said before
// Android asks for it in its own, wider words.
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/store.dart';
import '../player/phone_calls.dart';
import '../words/words.dart';
import 'components.dart';
import 'top_line.dart';

/// The switch for calls that ring silently. It is on only while Android
/// allows it, and gone on a tablet that has no phone in it.
class SilentCallsRow extends StatefulWidget {
  const SilentCallsRow({super.key, required this.store});
  final AppStore store;
  @override
  State<SilentCallsRow> createState() => _SilentCallsRowState();
}

class _SilentCallsRowState extends State<SilentCallsRow> {
  static const _key = 'PauseOnSilentCall';
  CallAccess _access = CallAccess.none;

  /// It can be taken back in Android's settings.
  late final _lifecycle = AppLifecycleListener(onResume: _look);

  @override
  void initState() {
    super.initState();
    _lifecycle;
    unawaited(_look());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final access = await PhoneCalls.access();
    if (mounted) setState(() => _access = access);
  }

  Future<void> _press(bool on) async {
    if (!on && _access != CallAccess.allowed) {
      await Navigator.push(
        context,
        OtakaseRoute<void>(builder: (_) => const SilentCallsPage()),
      );
      await _look();
      if (_access != CallAccess.allowed) return;
    }
    await widget.store.set(_key, !on);
  }

  @override
  Widget build(BuildContext context) {
    if (_access == CallAccess.none) return const SizedBox.shrink();
    final on = widget.store.flag(_key) && _access == CallAccess.allowed;
    return AppRow(
      key: const Key('silent-calls'),
      title: tr('Also when the phone is silent'),
      subtitle: tr(
        'Needs a permission from Android. Without it the TV pauses once you '
        'answer.',
      ),
      toggle: on,
      onTap: () => unawaited(_press(on)),
    );
  }
}

class SilentCallsPage extends StatefulWidget {
  const SilentCallsPage({super.key});
  @override
  State<SilentCallsPage> createState() => _SilentCallsPageState();
}

class _SilentCallsPageState extends State<SilentCallsPage> {
  CallAccess? _answer;
  late final _lifecycle = AppLifecycleListener(onResume: _back);

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Back from Android's settings, where it may have been allowed.
  Future<void> _back() async {
    if (_answer == CallAccess.blocked) _heard(await PhoneCalls.access());
  }

  void _heard(CallAccess answer) {
    if (!mounted) return;
    if (answer == CallAccess.allowed) {
      if (ModalRoute.of(context)!.isCurrent) Navigator.pop(context);
    } else if (_answer != CallAccess.blocked) {
      setState(() => _answer = answer);
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = _answer == CallAccess.blocked;
    Widget part(String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: KageSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: roleStyle(context, TextRole.heading)),
          const SizedBox(height: KageSpace.s1),
          Text(text, style: roleStyle(context, TextRole.body, color: muted)),
        ],
      ),
    );
    return Scaffold(
      appBar: const PageBar(isTV: false),
      body: ListView(
        padding: pagePadding(context),
        children: [
          PageHeading(tr('Silent calls'), '鈴'),
          const SizedBox(height: KageSpace.s2),
          part(
            tr('What it is for'),
            tr(
              'Otakase only needs to know that the phone rings, so it can '
              'pause the TV.',
            ),
          ),
          part(
            tr('What it does not do'),
            tr(
              'Otakase does not look at who calls, cannot hear the call and '
              'never calls anyone.',
            ),
          ),
          part(
            tr('What Android will ask'),
            tr(
              'Android asks about making and managing phone calls. It has no '
              'smaller permission for this.',
            ),
          ),
          if (_answer != null)
            Padding(
              padding: const EdgeInsets.only(bottom: KageSpace.s4),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  blocked
                      ? tr(
                          'Not allowed. Android may not ask again, but you can '
                          'allow it in its settings, under Permissions. Calls '
                          'with a ringtone still pause the TV.',
                        )
                      : tr(
                          'Not allowed. Calls with a ringtone still pause the '
                          'TV.',
                        ),
                  style: roleStyle(context, TextRole.body),
                ),
              ),
            ),
          FrameOutdent(
            by: 7,
            child: AppButton(
              key: const Key('silent-calls-allow'),
              label: blocked ? tr('Open Android settings') : tr('Continue'),
              variant: ButtonVariant.primary,
              onPressed: () async {
                if (blocked) return PhoneCalls.openSettings();
                _heard(await PhoneCalls.ask());
              },
            ),
          ),
          const SizedBox(height: KageSpace.s2),
          AppButton(
            label: tr('Not now'),
            variant: ButtonVariant.text,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
