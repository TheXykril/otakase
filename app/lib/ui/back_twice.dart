import 'dart:async';

import 'package:flutter/material.dart';

import 'tab_note.dart';

/// Leaves only on a second Back within two seconds, the usual Android way.
class BackTwice {
  Timer? _armed;

  /// True on that second Back. The first one shows [note].
  bool press(BuildContext context, String note) {
    final again = _armed?.isActive ?? false;
    _armed?.cancel();
    final notes = ScaffoldMessenger.maybeOf(context)?..hideCurrentSnackBar();
    if (again) return true;
    _armed = Timer(const Duration(seconds: 2), () {});
    notes?.showSnackBar(
      TabNote(
        mark: TabNote.out,
        content: Text(note),
        duration: const Duration(seconds: 2),
      ),
    );
    return false;
  }

  void dispose() => _armed?.cancel();
}
