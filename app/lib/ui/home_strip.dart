import 'package:flutter/material.dart';

import '../services.dart';
import 'components.dart';

/// One line on Home that leads to a page of its own: its kanji, what it is
/// and what it is for.
class HomeStrip extends StatelessWidget {
  const HomeStrip({
    super.key,
    required this.mark,
    required this.title,
    required this.words,
    required this.onOpen,
    this._edge,
  });

  /// The kanji for its size on this screen.
  final Widget Function(bool wide) mark;
  final String title, words;
  final Color? _edge;
  Color get edge => _edge ?? line;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return FrameOutdent(
      child: FocusBox(
        isTV: wide,
        radius: KageRadius.panel,
        onPressed: onOpen,
        child: Container(
          decoration: BoxDecoration(
            color: panel,
            border: Border.all(color: edge),
            borderRadius: BorderRadius.circular(KageRadius.panel),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 22 : 16,
            vertical: wide ? 14 : 12,
          ),
          child: Row(
            children: [
              mark(wide),
              SizedBox(width: wide ? 20 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: roleStyle(
                        context,
                        TextRole.body,
                        color: fgBright,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(words, style: roleStyle(context, TextRole.meta)),
                  ],
                ),
              ),
              const SizedBox(width: KageSpace.s2),
              Icon(LucideIcons.chevronRight, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// On how many days Home offered something without it being opened, kept under
/// [key] as "3 2026-12-31", with the last of those days.
class HomeOffers {
  const HomeOffers(this.key, {this.patience = 5});
  final String key;

  /// So many days it is offered without an answer.
  final int patience;

  static String _day(DateTime now) => now.toIso8601String().substring(0, 10);

  /// Days before [since] were for something else and do not count.
  (int, String) _read(AppServices services, DateTime? since) {
    final parts = services.store.text(key).split(' ');
    if (parts.length != 2) return (0, '');
    final [count, day] = parts;
    return since != null && day.compareTo(_day(since)) < 0
        ? (0, '')
        : (int.tryParse(count) ?? 0, day);
  }

  bool open(AppServices services, DateTime now, {DateTime? since}) {
    final (count, day) = _read(services, since);
    return count < patience || day == _day(now);
  }

  /// Counts the day of [now], once.
  Future<void> count(
    AppServices services,
    DateTime now, {
    DateTime? since,
  }) async {
    final (count, day) = _read(services, since);
    if (day != _day(now)) {
      await services.store.set(key, '${count + 1} ${_day(now)}');
    }
  }

  /// It was opened, so it may be offered again. A page calls this while it is
  /// built, when Home, which listens to the store, must not rebuild.
  Future<void> clear(AppServices services) =>
      Future.microtask(() => services.store.set(key, null));
}
