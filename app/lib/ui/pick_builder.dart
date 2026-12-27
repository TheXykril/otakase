import 'package:flutter/widgets.dart';

/// Builds again when what [pick] finds has changed, not each time
/// [listenable] has news. Most of that news is about something else: one
/// answer about one show reaches every card on the page.
class PickBuilder<T> extends StatefulWidget {
  const PickBuilder({
    super.key,
    required this.listenable,
    required this.pick,
    required this.builder,
  });
  final Listenable listenable;
  final T Function() pick;
  final Widget Function(BuildContext context, T picked) builder;

  @override
  State<PickBuilder<T>> createState() => _PickBuilderState<T>();
}

class _PickBuilderState<T> extends State<PickBuilder<T>> {
  late T picked;

  void heard() {
    if (widget.pick() != picked) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(heard);
  }

  @override
  void didUpdateWidget(PickBuilder<T> old) {
    super.didUpdateWidget(old);
    if (old.listenable == widget.listenable) return;
    old.listenable.removeListener(heard);
    widget.listenable.addListener(heard);
  }

  @override
  void dispose() {
    widget.listenable.removeListener(heard);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, picked = widget.pick());
}
