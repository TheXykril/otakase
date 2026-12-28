import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/app_log.dart';
import '../host.dart';

/// Keeps [MediaQueryData.accessibleNavigation] for people who have the screen
/// read out or use switches. On Android any service that looks at the screen
/// turns it on, and then nothing here would close by itself.
class ReadersOnly extends StatefulWidget {
  const ReadersOnly({super.key, required this.child});
  final Widget child;

  /// Tests stand in for Android.
  @visibleForTesting
  static Stream<bool>? debugReader;

  @override
  State<ReadersOnly> createState() => _ReadersOnlyState();
}

class _ReadersOnlyState extends State<ReadersOnly> {
  /// True until Android has answered.
  bool reader = true;
  StreamSubscription<bool>? changes;

  @override
  void initState() {
    super.initState();
    final told =
        ReadersOnly.debugReader ??
        (Host.android
            ? const EventChannel('otakase/screen_reader')
                  .receiveBroadcastStream()
                  .cast<bool>()
            : null);
    changes = told?.listen((now) {
      if (now == reader) return;
      appLog('app', 'screen reader ${now ? 'on' : 'off'}');
      setState(() => reader = now);
    }, onError: (Object caught) => logCaught('screen_reader', caught));
  }

  @override
  void dispose() {
    unawaited(changes?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        accessibleNavigation: media.accessibleNavigation && reader,
      ),
      child: widget.child,
    );
  }
}
