import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Whether [context] is on screen: no full page lies over it, and its tab is
/// the chosen one. Only asks; nothing rebuilds when that changes.
bool onScreen(BuildContext context) =>
    TickerMode.getValuesNotifier(context).value.enabled;

/// A page that follows [listenable] while it can be seen. Under a full page,
/// the player for one, news waits and the page is built once when it is back.
class PageBuilder extends StatefulWidget {
  const PageBuilder({
    super.key,
    required this.listenable,
    required this.builder,
    this.waits = true,
  });

  final Listenable listenable;
  final WidgetBuilder builder;

  /// False for a page that has work to do in its build while it is covered.
  final bool waits;

  @override
  State<PageBuilder> createState() => _PageBuilderState();
}

class _PageBuilderState extends State<PageBuilder> {
  ValueListenable<TickerModeData>? _mode;
  Widget? _page;
  bool _due = true;

  bool get _seen => !widget.waits || (_mode?.value.enabled ?? true);

  void _news() {
    _due = true;
    if (_seen) setState(() {});
  }

  void _modeChanged() {
    if (_due && _seen) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_news);
  }

  @override
  void activate() {
    super.activate();
    _follow();
  }

  void _follow() {
    final mode = TickerMode.getValuesNotifier(context);
    if (mode == _mode) return;
    _mode?.removeListener(_modeChanged);
    _mode = mode..addListener(_modeChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
    _due = true;
  }

  @override
  void didUpdateWidget(PageBuilder old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_news);
      widget.listenable.addListener(_news);
    }
    _due = true;
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_news);
    _mode?.removeListener(_modeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    if (page != null && (!_due || !_seen)) return page;
    _due = false;
    return _page = widget.builder(context);
  }
}
