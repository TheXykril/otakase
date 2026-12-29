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
  static bool debugAndroid = false;

  /// Shared, as the app's next page tree listens before the last one stops.
  /// With a stream each, that stop took the channel away from both.
  static final _told = const EventChannel('otakase/screen_reader')
      .receiveBroadcastStream()
      .cast<bool>();

  /// Android's last answer.
  static bool? _last;

  @override
  State<ReadersOnly> createState() => _ReadersOnlyState();
}

class _ReadersOnlyState extends State<ReadersOnly> {
  /// True until Android has answered.
  bool reader = ReadersOnly._last ?? true;
  StreamSubscription<bool>? changes;

  @override
  void initState() {
    super.initState();
    if (!Host.android && !ReadersOnly.debugAndroid) return;
    changes = ReadersOnly._told.listen((now) {
      if (now != ReadersOnly._last) {
        appLog('app', 'screen reader ${now ? 'on' : 'off'}');
      }
      ReadersOnly._last = now;
      if (now != reader) setState(() => reader = now);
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
