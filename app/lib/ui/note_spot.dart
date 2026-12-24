import 'package:flutter/widgets.dart';

/// Marks a part of a page that a note can point at.
class NoteSpot extends StatelessWidget {
  const NoteSpot(this.id, {super.key, required this.child});
  final String id;
  final Widget child;
  @override
  Widget build(BuildContext context) => child;

  /// The first part marked [id] under [page] that takes up any room.
  static BuildContext? find(BuildContext page, String id) {
    BuildContext? found;
    void look(Element e) {
      if (found != null) return;
      if (e.widget case NoteSpot(id: final here) when here == id) {
        if (e.findRenderObject() case final RenderBox box
            when box.hasSize && !box.size.isEmpty) {
          found = e;
          return;
        }
      }
      e.visitChildElements(look);
    }

    page.visitChildElements(look);
    return found;
  }
}
