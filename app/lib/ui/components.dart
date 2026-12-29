import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show
        BoxParentData,
        RenderAbstractViewport,
        RenderShiftedBox,
        SliverMultiBoxAdaptorParentData;

import '../data/sounds.dart';
import '../desktop/desktop_core.dart';
import '../host.dart';
import '../desktop/top_bar.dart' show DesktopTopBar;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/availability.dart';
import '../data/connection.dart';
import '../data/models.dart';
import '../data/picture_cache.dart';
import 'back_swipe.dart';
import 'seal.dart';
import 'focus_glide.dart';
import 'glide.dart';
import 'gold.dart';
import 'note_spot.dart';
import 'looks.dart';
import 'pick_builder.dart';
import 'seal_controls.dart';
import 'slow_ticker.dart';
import 'tokens.dart';
import '../words/dates.dart';
import '../words/words.dart';

export 'package:lucide_icons_flutter/lucide_icons.dart';

export 'look_stage.dart' show LookBolt, LookStage, LookStruck;
export 'looks.dart';
export 'note_spot.dart';
export 'tokens.dart';

TextStyle get mono => TextStyle(
  fontFamily: 'JetBrainsMono',
  fontFamilyFallback: ['NotoSansJP'],
  fontSize: 15,
  letterSpacing: .2,
  color: muted,
  height: 1.5,
);
TextStyle get display => TextStyle(
  fontFamily: 'ArchivoBlack',
  fontFamilyFallback: ['NotoSansJP'],
  fontSize: 30,
  height: 1.12,
  letterSpacing: -.6,
  color: fgBright,
);

// Share the device typography with routes, sheets and dialogs.
class AppLayout extends InheritedWidget {
  const AppLayout({
    super.key,
    required this.isTV,
    this.minText,
    required super.child,
  });
  final bool isTV;

  /// Overrides the screen's smallest text, for a window outside the scaled
  /// canvas such as the desktop launcher.
  final double? minText;
  static bool tvOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLayout>()?.isTV ?? false;

  /// Which column of [KageType] this context reads from. Desktop has its
  /// own: it is wide like a TV but read from arm's length.
  static TypeScreen screenOf(BuildContext context) => !tvOf(context)
      ? TypeScreen.phone
      : isDesktop
      ? TypeScreen.desktop
      : TypeScreen.tv;

  static double minTextOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLayout>()?.minText ??
      KageType.floor[screenOf(context)]!;
  @override
  bool updateShouldNotify(AppLayout old) =>
      old.isTV != isTV || old.minText != minText;
}

/// A named text size for this screen; see [KageType].
TextStyle roleStyle(
  BuildContext context,
  TextRole role, {
  Color? color,
  FontWeight? weight,
}) {
  final size = KageType.size(role, AppLayout.screenOf(context));
  return switch (role) {
    TextRole.display || TextRole.title => display.copyWith(
      fontSize: size,
      color: context.ink(color ?? fgBright),
    ),
    TextRole.kicker => mono.copyWith(
      fontSize: size,
      color: context.ink(color ?? muted),
      letterSpacing: size * .08,
      fontWeight: weight ?? FontWeight.w500,
    ),
    _ => uiStyle(
      context,
      size: size,
      color: color ?? (role == TextRole.meta ? muted : fg),
      weight:
          weight ??
          (role == TextRole.heading || role == TextRole.label
              ? FontWeight.w600
              : FontWeight.w400),
    ),
  };
}

/// Whether focus rings show: a remote or keyboard is driving rather than
/// touch or the mouse. One listener for the whole app; a widget that draws
/// a ring listens only while it holds focus.
class FocusRings extends ChangeNotifier {
  FocusRings._() {
    DesktopInput.keyboardMode.addListener(_update);
  }
  static final instance = FocusRings._();
  static bool get show => _compute();

  // The focus manager can be replaced (tests do it), so follow the
  // current one.
  FocusManager? _manager;
  bool _last = false;

  // A TV is always driven by its remote. Its highlight mode can still read
  // touch until the first key arrives, which left the first screens with
  // no visible focus.
  static bool _compute() => isDesktop
      ? DesktopInput.keyboard
      : Host.tv ||
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional;

  void _follow() {
    if (identical(_manager, FocusManager.instance)) return;
    _manager?.removeHighlightModeListener(_mode);
    _manager = FocusManager.instance..addHighlightModeListener(_mode);
    _last = _compute();
  }

  void _mode(FocusHighlightMode _) => _update();

  @override
  void addListener(VoidCallback listener) {
    _follow();
    super.addListener(listener);
  }

  void _update() {
    final now = _compute();
    if (now == _last) return;
    _last = now;
    notifyListeners();
  }
}

/// Whether the desktop viewer is moving around with the keyboard (arrow keys
/// or Tab) rather than the mouse.
abstract final class DesktopInput {
  static final keyboardMode = ValueNotifier(false);
  static bool get keyboard => keyboardMode.value;
  static bool _pointerListening = false;
  static void key(KeyEvent event) {
    if (event is KeyDownEvent &&
        {
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
          LogicalKeyboardKey.tab,
        }.contains(event.logicalKey)) {
      keyboardMode.value = true;
    }
  }

  static bool _key(KeyEvent event) {
    key(event);
    return false;
  }

  /// Where the mouse last went down, in window coordinates. A desktop
  /// picker opens its menu here.
  static Offset? lastPointerDown;

  static void pointer(PointerEvent event) {
    if (event is PointerDownEvent) lastPointerDown = event.position;
    if (event is PointerDownEvent ||
        event is PointerScrollEvent ||
        event is PointerHoverEvent ||
        event is PointerMoveEvent) {
      keyboardMode.value = false;
    }
  }

  static void listen() {
    // Reattach safely after an engine/test input reset; never register twice.
    HardwareKeyboard.instance.removeHandler(_key);
    HardwareKeyboard.instance.addHandler(_key);
    if (!_pointerListening) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(pointer);
      _pointerListening = true;
    }
  }
}

/// Android TVs report different densities for the same output resolution. A
/// 1600 x 900 canvas gives every 16:9 TV the same compact composition. It
/// scales the whole Navigator so routes, focus frames and hit testing agree.
class TVViewport extends StatefulWidget {
  const TVViewport({super.key, required this.child});
  final Widget child;
  static final traversal = RemoteTraversalPolicy();
  @override
  State<TVViewport> createState() => _TVViewportState();
}

class _TVViewportState extends State<TVViewport> {
  bool checking = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(focusChanged);
    _HeldArrow.listen();
    if (isDesktop) DesktopInput.listen();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(focusChanged);
    super.dispose();
  }

  // A remote has no pointer to pick a control with. When focus ends up
  // parked on a scope, or behind the page on top (a page that opens with
  // nothing autofocused, or a focused button that disappears), move it to a
  // control on the top page once autofocus and the page's own requests have
  // had their turn.
  void focusChanged() {
    if (checking || strandedIn() == null) return;
    checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        checking = false;
        if (!mounted) return;
        final scope = strandedIn();
        if (scope != null) landFocus(scope);
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The scope focus should move into, or null when focus is on a control of
  /// the top page.
  static FocusScopeNode? strandedIn() {
    final primary = FocusManager.instance.primaryFocus;
    final context = primary?.context;
    if (primary == null || context == null || !context.mounted) return null;
    final navigator = Navigator.maybeOf(context, rootNavigator: true);
    if (navigator == null) return null;
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    final page = top is ModalRoute ? (top as ModalRoute).subtreeContext : null;
    if (page == null || !page.mounted) return null;
    final scope = FocusScope.of(page);
    final inside = primary == scope || primary.ancestors.contains(scope);
    if (inside && primary is! FocusScopeNode) return null;
    if (inside && primary is FocusScopeNode && hasControl(primary)) {
      return primary;
    }
    return hasControl(scope) ? scope : null;
  }

  static Iterable<FocusNode> controls(FocusScopeNode scope) =>
      scope.traversalDescendants.where(
        (node) =>
            node is! FocusScopeNode &&
            node.context != null &&
            node.canRequestFocus &&
            !node.skipTraversal &&
            !node.rect.isEmpty,
      );

  static bool hasControl(FocusScopeNode scope) => controls(scope).isNotEmpty;

  /// Focuses the page's tabs, or else its control nearest the top left.
  static void landFocus(FocusScopeNode scope) {
    final remembered = scope.focusedChild;
    if (remembered != null &&
        remembered is! FocusScopeNode &&
        remembered.canRequestFocus &&
        remembered.context != null) {
      remembered.requestFocus();
      return;
    }
    final all = controls(scope).toList();
    final visible = all.where((node) => node.rect.bottom > 0).toList();
    final pool = visible.isEmpty ? all : visible;
    // A page with tabs starts on them, not on the logo above.
    for (final node in pool) {
      final tabs = node.context!.findAncestorStateOfType<PageTabsState>();
      if (tabs == null || node != tabs._focus[tabs.chosen]) continue;
      node.requestFocus();
      return;
    }
    final top = pool.reduce((a, b) => b.rect.top < a.rect.top ? b : a);
    // The controls of one row can start a little higher or lower.
    pool
        .where((node) => node.rect.top < top.rect.center.dy)
        .reduce((a, b) => b.rect.left < a.rect.left ? b : a)
        .requestFocus();
  }

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    policy: TVViewport.traversal,
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Desktop windows are closer to the screen than a TV and can be any
        // size, so they use a larger canvas and never shrink text below
        // a readable size.
        // The floor of .8 keeps desktop text (17 on the canvas) at least
        // about 14 px on screen in a small window.
        final scale = isDesktop
            ? math.max(
                .8,
                math.min(
                  constraints.maxWidth / 1920,
                  constraints.maxHeight / 1080,
                ),
              )
            : math.min(
                constraints.maxWidth / 1600,
                constraints.maxHeight / 900,
              );
        if (!scale.isFinite || scale <= 0) return widget.child;
        final size = Size(
          constraints.maxWidth / scale,
          constraints.maxHeight / scale,
        );
        final media = MediaQuery.of(context);
        return FittedBox(
          alignment: Alignment.topLeft,
          fit: BoxFit.contain,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: MediaQuery(
              data: media.copyWith(
                size: size,
                devicePixelRatio: media.devicePixelRatio * scale,
                padding: media.padding / scale,
                viewPadding: media.viewPadding / scale,
                viewInsets: media.viewInsets / scale,
                systemGestureInsets: media.systemGestureInsets / scale,
              ),
              child: FocusGlide(child: widget.child),
            ),
          ),
        );
      },
    ),
  );
}

TextStyle uiStyle(
  BuildContext context, {
  double size = 16,
  Color? color,
  FontWeight weight = FontWeight.w400,
  double height = 1.4,
}) => TextStyle(
  fontFamily: 'Inter',
  fontFamilyFallback: const ['NotoSansJP'],
  fontSize: math.max(size, AppLayout.minTextOf(context)),
  fontWeight: weight,
  height: height,
  color: context.ink(color ?? fg),
);

class PageInsets extends InheritedWidget {
  const PageInsets({super.key, required this.bottom, required super.child});
  final double bottom;
  static double bottomOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageInsets>()?.bottom ??
      MediaQuery.paddingOf(context).bottom;
  @override
  bool updateShouldNotify(PageInsets old) => old.bottom != bottom;
}

double contentBottom(BuildContext context) => PageInsets.bottomOf(context) + 24;

/// Whether a phone's row of buttons under Play has no room for words on all
/// of them: a narrow screen, or large text on a wider one.
bool tightActions(BuildContext context) =>
    MediaQuery.sizeOf(context).width <
    MediaQuery.textScalerOf(context).scale(400);

/// How much taller a banner of fixed height gets for large text: [step] for
/// each whole size over the normal one.
double roomForText(BuildContext context, double step) =>
    math.max(0, MediaQuery.textScalerOf(context).scale(1) - 1) * step;

/// Lets the room a control keeps for its focus ring hang outside its place, so
/// the control's own edge lines up with the text above it.
class FrameOutdent extends SingleChildRenderObjectWidget {
  const FrameOutdent({super.key, this.by = 7, required Widget super.child});

  /// The ring's width and gap: 2 and 5 on a button.
  final double by;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFrameOutdent(by);
  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFrameOutdent).by = by;
}

class _RenderFrameOutdent extends RenderShiftedBox {
  _RenderFrameOutdent(this._by) : super(null);
  double _by;
  set by(double value) {
    if (value == _by) return;
    _by = value;
    markNeedsLayout();
  }

  BoxConstraints wider(BoxConstraints box) => box.copyWith(
    minWidth: box.minWidth > 0 ? box.minWidth + _by * 2 : 0,
    maxWidth: box.maxWidth + _by * 2,
  );

  Size narrower(BoxConstraints box, Size child) =>
      box.constrain(Size(math.max(0, child.width - _by * 2), child.height));

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(0, super.computeMinIntrinsicWidth(height) - _by * 2);
  @override
  double computeMaxIntrinsicWidth(double height) =>
      math.max(0, super.computeMaxIntrinsicWidth(height) - _by * 2);
  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(width + _by * 2);
  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(width + _by * 2);
  @override
  Size computeDryLayout(BoxConstraints constraints) => narrower(
    constraints,
    child?.getDryLayout(wider(constraints)) ?? Size.zero,
  );

  @override
  void performLayout() {
    child!.layout(wider(constraints), parentUsesSize: true);
    size = narrower(constraints, child!.size);
    (child!.parentData! as BoxParentData).offset = Offset(-_by, 0);
  }
}

class FocusBox extends StatefulWidget {
  const FocusBox({
    super.key,
    required this.child,
    required this.onPressed,
    this.isTV = false,
    this.autofocus = false,
    this.focusNode,
    this.padding = EdgeInsets.zero,
    this.radius = KageRadius.md,
    this.frameGap = 5,
    this.onFocused,
    this.outsideFrame = false,
    this.showFocusBorder = true,
    this.focusFill = Colors.transparent,
    this.hoverColor,
    this.onHover,
    this.onFocusChanged,
    this.onLongPress,
    this.lift = false,
    this.touchRoom = EdgeInsets.zero,
    this.button = true,
    this.semanticLabel,
    this.semanticHint,
    this.selected,
    this.toggled,
  });
  final Widget child;
  final bool outsideFrame, showFocusBorder;

  /// Transparent space around the control that takes a finger too, on phones.
  /// The frame's own gap always does.
  final EdgeInsets touchRoom;

  /// For screen readers: false for a row that only shows something, what it
  /// is called instead of the words inside it, what pressing it does, and
  /// whether it is the chosen one of several or a switch that is on.
  final bool button;
  final String? semanticLabel, semanticHint;
  final bool? selected, toggled;

  /// Cover art: on a computer it rises a little, with a deeper shadow and a
  /// touch of light, while the mouse is over it.
  final bool lift;
  final Color focusFill;
  final Color? hoverColor;
  final ValueChanged<bool>? onHover;
  final ValueChanged<bool>? onFocusChanged;
  final VoidCallback? onPressed, onFocused, onLongPress;
  final bool isTV, autofocus;
  final FocusNode? focusNode;
  final EdgeInsets padding;
  final double radius, frameGap;
  @override
  State<FocusBox> createState() => _FocusBoxState();
}

class _FocusBoxState extends State<FocusBox>
    with AutomaticKeepAliveClientMixin
    implements FocusStop {
  bool focused = false;

  /// The frame is still on its way here.
  bool awaited = false;
  FocusGlideState? glide;

  // A long list drops what scrolls far off screen. The focused control
  // stays, so a remote can scroll past text to the next control without
  // losing its place.
  @override
  bool get wantKeepAlive => focused;
  bool hovered = false;
  bool revealScheduled = false;

  // Only the focused box redraws when rings turn on or off.
  void ringsChanged() {
    if (mounted) setState(takeFrame);
  }

  @override
  void initState() {
    super.initState();
    if (isDesktop) DesktopInput.listen();
  }

  // A control on its way out of the page has no place any more.
  @override
  void deactivate() {
    glide?.forget(this);
    awaited = false;
    super.deactivate();
  }

  @override
  void dispose() {
    if (focused) FocusRings.instance.removeListener(ringsChanged);
    super.dispose();
  }

  @override
  RenderBox? get frameBox =>
      mounted ? context.findRenderObject() as RenderBox? : null;

  @override
  FocusFrame get frame => widget.outsideFrame
      ? FocusFrame.art(widget.radius, context.accent, shadow: widget.isTV)
      : FocusFrame.control(widget.radius + widget.frameGap);

  @override
  void frameLanded() {
    if (mounted) setState(() => awaited = false);
  }

  /// Lets the frame come over from the control the remote was on before.
  void takeFrame() {
    if (focused && widget.isTV && widget.showFocusBorder && FocusRings.show) {
      glide = context.findAncestorStateOfType<FocusGlideState>();
      awaited =
          glide?.fly(this, FocusManager.instance.primaryFocus?.nearestScope) ??
          false;
    } else {
      glide?.leave(this);
      awaited = false;
    }
  }

  @override
  void didUpdateWidget(FocusBox old) {
    super.didUpdateWidget(old);
    if (focused && !isDesktop) scheduleReveal();
  }

  void scheduleReveal() {
    if (revealScheduled) return;
    revealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      revealScheduled = false;
      reveal();
    });
  }

  void reveal() {
    if (!mounted || !focused || !_canReveal(context)) return;
    // With a mouse or a finger the page stays where the viewer scrolled it;
    // only a remote, arrow keys and Tab scroll the focused control into view.
    if ((isDesktop || !widget.isTV) && !FocusRings.show) return;
    final row = context.findAncestorStateOfType<RemoteFocusRowState>();
    final item = context.getInheritedWidgetOfExactType<RemoteFocusItem>();
    if (row != null && item != null && !row.reveal(item.index)) return;
    revealFocus(context);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // One node for screen readers, so its words never run together with
    // the text around it.
    return Semantics(
      container: true,
      button: widget.button && widget.toggled == null ? true : null,
      enabled: widget.button ? widget.onPressed != null : null,
      label: widget.semanticLabel,
      hint: widget.semanticHint,
      selected: widget.selected,
      toggled: widget.toggled,
      child: widget.isTV
          ? box(context)
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: press,
              excludeFromSemantics: true,
              child: Padding(padding: widget.touchRoom, child: box(context)),
            ),
    );
  }

  VoidCallback? get press => switch (widget.onPressed) {
    final action? => () {
      // Android's own click, for those who have it on, never beside the app's.
      if (!Sounds.instance.on) unawaited(Feedback.forTap(context));
      Sounds.instance.press(action, switch (widget.toggled) {
        true => Sound.off,
        false => Sound.on,
        null => Sound.tap,
      });
    },
    null => null,
  };

  VoidCallback? get longPress => switch (widget.onLongPress) {
    final action? => () {
      unawaited(Feedback.forLongPress(context));
      action();
    },
    null => null,
  };

  Widget box(BuildContext context) {
    final visible = focused && FocusRings.show;
    final painter = visible && widget.showFocusBorder && !awaited
        ? FocusFramePainter(frame)
        : null;
    final interaction = Material(
      color: Colors.transparent,
      child: InkWell(
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        onTap: press,
        onLongPress: longPress,
        enableFeedback: false,
        focusColor: Colors.transparent,
        hoverColor: widget.hoverColor ?? panelRaised,
        onHover: (value) {
          if (widget.lift && isDesktop && hovered != value) {
            setState(() => hovered = value);
          }
          widget.onHover?.call(value);
        },
        splashColor: context.accentDeep.withValues(alpha: .2),
        borderRadius: BorderRadius.circular(widget.radius),
        onFocusChange: (value) {
          if (value != focused) {
            if (value) {
              FocusRings.instance.addListener(ringsChanged);
            } else {
              FocusRings.instance.removeListener(ringsChanged);
            }
          }
          setState(() {
            focused = value;
            takeFrame();
          });
          updateKeepAlive();
          widget.onFocusChanged?.call(value);
          if (value) {
            widget.onFocused?.call();
            scheduleReveal();
          }
        },
        child: Padding(
          padding: widget.padding,
          child: widget.semanticLabel == null
              ? widget.child
              : ExcludeSemantics(child: widget.child),
        ),
      ),
    );
    if (widget.outsideFrame) {
      final framed = CustomPaint(
        foregroundPainter: painter,
        child: interaction,
      );
      if (!widget.lift || !isDesktop) return framed;
      final motion = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : KageMotion.base;
      return AnimatedScale(
        duration: motion,
        curve: KageMotion.enter,
        scale: hovered ? 1.04 : 1,
        child: AnimatedContainer(
          duration: motion,
          curve: KageMotion.enter,
          foregroundDecoration: BoxDecoration(
            color: fgBright.withValues(alpha: hovered ? .06 : 0),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: hovered ? .55 : 0),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: framed,
        ),
      );
    }
    // Room for the frame, which runs just outside the control.
    final room = EdgeInsets.all(widget.frameGap + 2);
    return CustomPaint(
      foregroundPainter: painter,
      child: widget.focusFill == Colors.transparent
          ? Padding(padding: room, child: interaction)
          : AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : KageMotion.base,
              curve: KageMotion.enter,
              padding: room,
              decoration: BoxDecoration(
                color: visible ? widget.focusFill : Colors.transparent,
                borderRadius: BorderRadius.circular(
                  widget.radius + widget.frameGap,
                ),
              ),
              child: interaction,
            ),
    );
  }
}

/// Height of anything painted over the top of the page's scroll view, such as
/// the TV header that floats above Home.
class ScrollClearance extends InheritedWidget {
  const ScrollClearance({super.key, required this.top, required super.child});
  final double top;
  static double topOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScrollClearance>()?.top ?? 0;
  @override
  bool updateShouldNotify(ScrollClearance old) => old.top != top;
}

/// Marks the whole of a card, label included, as what a focused control
/// inside it scrolls into view.
class RevealArea extends StatelessWidget {
  const RevealArea({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

BuildContext _revealArea(BuildContext context) {
  BuildContext? area;
  context.visitAncestorElements((element) {
    if (element.widget is Scrollable) return false;
    if (element.widget is RevealArea) {
      area = element;
      return false;
    }
    return true;
  });
  return area ?? context;
}

// Looked up without subscribing: these run from focus moves and reveals,
// outside build.
ScrollableState? _verticalScrollable(BuildContext context) {
  var scrollable = context.findAncestorStateOfType<ScrollableState>();
  while (scrollable != null && scrollable.axisDirection != AxisDirection.down) {
    scrollable = scrollable.context.findAncestorStateOfType<ScrollableState>();
  }
  return scrollable;
}

/// Whether [context] can still be scrolled into view. A reveal runs a frame
/// or an animation after focus moved; by then a profile switch or a closed
/// page may have taken the control or its list out of the tree.
bool _canReveal(BuildContext context) {
  if (!context.mounted) return false;
  final box = context.findRenderObject();
  if (box == null || !box.attached) return false;
  final scrollable = context.findAncestorStateOfType<ScrollableState>();
  if (scrollable == null || !scrollable.mounted) return false;
  final position = scrollable.position;
  return position.hasContentDimensions && position.hasPixels;
}

/// Scrolls a focused control into view, in every scroll view around it at
/// once. A control that fits on the page's first screen brings the page back
/// to its top, so headings above it show again. Anywhere else a little of
/// what comes next stays in sight, and nothing ends up under
/// [ScrollClearance].
void revealFocus(BuildContext focused) {
  if (!_canReveal(focused)) return;
  final area = _revealArea(focused);
  var box = area.findRenderObject();
  if (box == null || !box.attached) return;
  // This runs outside build, after focus moved: read the inherited values
  // without subscribing, so no stale dependency is left on a page that a
  // profile switch is tearing down.
  final still =
      area
          .getInheritedWidgetOfExactType<MediaQuery>()
          ?.data
          .disableAnimations ??
      false;
  final clearance =
      area.getInheritedWidgetOfExactType<ScrollClearance>()?.top ?? 0;
  // A shelf places its own cards, also those that are not built yet.
  final shelf = focused
      .findAncestorStateOfType<RemoteFocusRowState>()
      ?.widget
      .controller;
  // How much further the scroll views inside still carry the control.
  final ahead = {Axis.horizontal: 0.0, Axis.vertical: 0.0};
  var viewport = RenderAbstractViewport.maybeOf(box);
  var view = area.findAncestorStateOfType<ScrollableState>();
  while (view != null && view.mounted && viewport != null) {
    final position = view.position;
    if (!position.hasContentDimensions || !position.hasPixels) return;
    if (!_placed(box!, viewport)) {
      box = viewport;
    } else if (shelf == null || !shelf.positions.contains(position)) {
      final moved = ahead[position.axis]!;
      Glide.to(
        position,
        _placeInView(
          position,
          start: viewport.getOffsetToReveal(box, 0).offset - moved,
          end: viewport.getOffsetToReveal(box, 1).offset - moved,
          clearance: position.axis == Axis.vertical ? clearance : 0,
        ),
        still: still,
      );
    }
    ahead[position.axis] =
        ahead[position.axis]! + Glide.restOf(position) - position.pixels;
    viewport = RenderAbstractViewport.maybeOf(viewport.parent);
    view = view.context.findAncestorStateOfType<ScrollableState>();
  }
}

/// Whether [box] has a place in [viewport]. A list keeps the focused control
/// when it is scrolled far away, but no longer places it.
bool _placed(RenderObject box, RenderObject viewport) {
  RenderObject? at = box;
  while (at != null && at != viewport) {
    final data = at.parentData;
    if (data is SliverMultiBoxAdaptorParentData && data.layoutOffset == null) {
      return false;
    }
    at = at.parent;
  }
  return true;
}

/// Where [position] has to stand for a part of its page to be in view, when
/// that part touches the near edge at [start] and the far edge at [end].
double _placeInView(
  ScrollPosition position, {
  required double start,
  required double end,
  double clearance = 0,
}) {
  final room = position.viewportDimension;
  final free = start - end - clearance;
  final peek = math.max(0.0, math.min(room * KageSpace.peek, free / 2));
  if (end + peek <= position.minScrollExtent) return position.minScrollExtent;
  final near = start - clearance - peek;
  return Glide.restOf(position).clamp(math.min(end + peek, near), near);
}

/// The arrow the viewer is holding down. A remote can repeat it faster than
/// anyone can follow, or than a slow TV draws, so moves in between are left
/// out.
abstract final class _HeldArrow {
  static KeyEvent? _event;
  static Duration _moved = Duration.zero;

  static bool _key(KeyEvent event) {
    if (event is! KeyUpEvent) _event = event;
    return false;
  }

  static void listen() {
    HardwareKeyboard.instance.removeHandler(_key);
    HardwareKeyboard.instance.addHandler(_key);
  }

  static bool tooSoon(TraversalDirection direction) {
    final event = _event;
    if (event == null || event.timeStamp == Duration.zero) return false;
    final pace = switch (direction) {
      TraversalDirection.up || TraversalDirection.down => KageMotion.heldDown,
      _ => KageMotion.heldAcross,
    };
    if (event is KeyRepeatEvent && event.timeStamp - _moved < pace) return true;
    _moved = event.timeStamp;
    return false;
  }
}

typedef _Move = ({
  WeakReference<FocusNode> from,
  WeakReference<FocusNode> to,
  TraversalDirection direction,
});

/// How the remote came to where it is.
class _Trail {
  /// The moves that led here, the last one at the end.
  final moves = <_Move>[];

  /// The control left behind while the page scrolls on, to read what stands
  /// after it.
  WeakReference<FocusNode>? reading;

  /// Counts the presses, so a search in a long page ends with the next one.
  int presses = 0;
}

/// Where an arrow goes, on a remote and on a keyboard.
///
/// The opposite arrow always goes back the way focus came. Left and Right
/// stay in their row and stop at its ends. Up and Down take the control in
/// line with the current one, unless one a little to the side is clearly
/// nearer, so a narrow button right above is never skipped for a wider one
/// further up.
class RemoteTraversalPolicy extends ReadingOrderTraversalPolicy {
  RemoteTraversalPolicy()
    : super(
        requestFocusCallback:
            (node, {alignment, alignmentPolicy, curve, duration}) {
              node.requestFocus();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final context = node.context;
                // A FocusBox reveals itself when it gains focus.
                if (context != null &&
                    node.hasPrimaryFocus &&
                    context.findAncestorStateOfType<_FocusBoxState>() == null) {
                  revealFocus(context);
                }
              });
            },
      );

  final _trail = _Trail();
  List<_Move> get _moves => _trail.moves;

  @override
  void invalidateScopeData(FocusScopeNode node) {
    super.invalidateScopeData(node);
    _moves.clear();
  }

  /// Remembers a move that a page made itself, so the opposite arrow goes
  /// back.
  void moved(FocusNode from, FocusNode to, TraversalDirection direction) {
    if (_moves.lastOrNull?.to.target != from) _moves.clear();
    if (_moves.length == 32) _moves.removeAt(0);
    _moves.add((
      from: WeakReference(from),
      to: WeakReference(to),
      direction: direction,
    ));
  }

  /// Goes back if [direction] is the way focus came to [current].
  bool goBack(FocusNode current, TraversalDirection direction) {
    final last = _moves.lastOrNull;
    final from = last?.from.target;
    if (last == null ||
        last.to.target != current ||
        last.direction != _opposite(direction)) {
      return false;
    }
    _moves.removeLast();
    if (from == null || !_ahead(current, direction).contains(from)) {
      _moves.clear();
      return false;
    }
    requestFocusCallback(from);
    return true;
  }

  static TraversalDirection _opposite(TraversalDirection direction) =>
      switch (direction) {
        TraversalDirection.up => TraversalDirection.down,
        TraversalDirection.down => TraversalDirection.up,
        TraversalDirection.left => TraversalDirection.right,
        TraversalDirection.right => TraversalDirection.left,
      };

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    if (currentNode.nearestScope == null || currentNode.context == null) {
      return super.inDirection(currentNode, direction);
    }
    if (_HeldArrow.tooSoon(direction)) return true;
    _trail.presses++;
    if (_returnToReader(currentNode, direction) ||
        goBack(currentNode, direction)) {
      return true;
    }
    return switch (direction) {
      TraversalDirection.up ||
      TraversalDirection.down => _upOrDown(currentNode, direction),
      _ => _sideways(currentNode, direction),
    };
  }

  bool _go(FocusNode from, FocusNode to, TraversalDirection direction) {
    moved(from, to, direction);
    requestFocusCallback(to);
    return true;
  }

  /// The controls past the edge of [current] that faces [direction].
  List<FocusNode> _ahead(FocusNode current, TraversalDirection direction) {
    final from = _placeOf(current, direction);
    if (from == null) return [];
    final around = _viewsAround(current.context!).toSet();
    return [
      for (final node in current.nearestScope!.traversalDescendants)
        if (node != current &&
            !node.rect.isEmpty &&
            node.rect.isFinite &&
            _gap(from, _atRest(node), direction) > -1 &&
            !current.ancestors.contains(node) &&
            !node.ancestors.contains(current) &&
            _showsIn(node, around))
          node,
    ];
  }

  static Iterable<ScrollableState> _viewsAround(BuildContext context) sync* {
    var view = context.findAncestorStateOfType<ScrollableState>();
    while (view != null) {
      yield view;
      view = view.context.findAncestorStateOfType<ScrollableState>();
    }
  }

  /// Whether [node] is in sight of whoever stands in the scroll views
  /// [around]. What another one has scrolled away is not next to anything.
  static bool _showsIn(FocusNode node, Set<ScrollableState> around) {
    final context = node.context;
    if (context == null) return false;
    for (final view in _viewsAround(context)) {
      if (around.contains(view)) return true;
      if (_areaOf(view)?.overlaps(_atRest(node)) == false) return false;
    }
    return true;
  }

  static double _gap(Rect from, Rect to, TraversalDirection direction) =>
      switch (direction) {
        TraversalDirection.up => from.top - to.bottom,
        TraversalDirection.down => to.top - from.bottom,
        TraversalDirection.left => from.left - to.right,
        TraversalDirection.right => to.left - from.right,
      };

  /// Where [node] stands once the scroll views around it have stopped.
  static Rect _atRest(FocusNode node) {
    final rect = node.rect;
    final context = node.context;
    if (!Glide.any || context == null || !rect.isFinite || rect.isEmpty) {
      return rect;
    }
    final scale = rect.width / node.size.width;
    var ahead = Offset.zero;
    for (final view in _viewsAround(context)) {
      final position = view.position;
      if (!Glide.moves(position)) continue;
      final left = position.pixels - Glide.restOf(position);
      ahead += position.axis == Axis.vertical
          ? Offset(0, left)
          : Offset(left, 0);
    }
    return rect.shift(ahead * scale);
  }

  static Rect? _areaOf(ScrollableState? page) {
    final view = page?.context.findRenderObject();
    if (view is! RenderBox || !view.attached || !view.hasSize) return null;
    return MatrixUtils.transformRect(
      view.getTransformTo(null),
      Offset.zero & view.size,
    );
  }

  /// Where a move from [node] starts. A focused control that was scrolled
  /// past, with the wheel or because a list keeps it without a place, starts
  /// from the edge of its page instead.
  static Rect? _placeOf(FocusNode node, TraversalDirection direction) {
    final rect = _atRest(node);
    final view = _areaOf(_verticalScrollable(node.context!));
    if (view == null) return rect.isFinite ? rect : null;
    return switch (direction) {
      TraversalDirection.up when !rect.isFinite || rect.top >= view.bottom =>
        Rect.fromLTRB(view.left, view.bottom, view.right, view.bottom),
      TraversalDirection.down when !rect.isFinite || rect.bottom <= view.top =>
        Rect.fromLTRB(view.left, view.top, view.right, view.top),
      _ => rect.isFinite ? rect : null,
    };
  }

  /// After reading on past the last control, the way back first returns to
  /// that control.
  bool _returnToReader(FocusNode node, TraversalDirection direction) {
    if (_trail.reading?.target != node) {
      _trail.reading = null;
      return false;
    }
    if (direction != TraversalDirection.up &&
        direction != TraversalDirection.down) {
      return false;
    }
    final view = _areaOf(_verticalScrollable(node.context!));
    final rect = _atRest(node);
    if (view == null || !rect.isFinite) return false;
    final behind = direction == TraversalDirection.up
        ? rect.top < view.top
        : rect.bottom > view.bottom;
    if (!behind) return false;
    revealFocus(node.context!);
    return true;
  }

  bool _sideways(FocusNode current, TraversalDirection direction) {
    final from = _placeOf(current, direction);
    if (from == null) return false;
    final ahead = _ahead(current, direction);
    double apart(Rect to) =>
        math.max(0, math.max(to.top - from.bottom, from.top - to.bottom));
    double score(Rect to) {
      final major = math.max(0.0, _gap(from, to, direction));
      // From a tall control the first of the rows beside it is meant.
      final minor = from.height > to.height * 1.5
          ? to.top - from.top
          : to.center.dy - from.center.dy;
      return 13 * major * major + minor * minor;
    }

    FocusNode best(Iterable<FocusNode> nodes, double Function(Rect) by) =>
        nodes.reduce((a, b) => by(_atRest(b)) < by(_atRest(a)) ? b : a);

    final row = ahead.where((node) {
      final to = _atRest(node);
      final shared =
          math.min(from.bottom, to.bottom) - math.max(from.top, to.top);
      return shared >= math.min(from.height, to.height) * .3;
    });
    final column = RemoteColumn._of(current.context);
    if (row.isNotEmpty) {
      final target = best(row, score);
      final other = RemoteColumn._of(target.context);
      if (column == null || other == null || other == column) {
        return _go(current, target, direction);
      }
    }
    if (column == null) return false;
    // The other column can have nothing at this height.
    final beside = ahead.where((node) {
      final other = RemoteColumn._of(node.context);
      return other != null && other != column;
    });
    if (beside.isEmpty) return false;
    final nearest = best(beside, (to) => 1e6 * apart(to) + score(to));
    final landing = (RemoteColumn._of(nearest.context)!.widget as RemoteColumn)
        .landing
        ?.call();
    return _go(
      current,
      landing != null && beside.contains(landing) ? landing : nearest,
      direction,
    );
  }

  bool _upOrDown(
    FocusNode current,
    TraversalDirection direction, {
    bool searching = false,
  }) {
    final up = direction == TraversalDirection.up;
    final from = _placeOf(current, direction);
    if (from == null) return false;
    final candidates = _ahead(current, direction);
    if (RemoteColumn._of(current.context) case final column?) {
      candidates.removeWhere((n) {
        final other = RemoteColumn._of(n.context);
        return other != null && other != column;
      });
    }
    // A list builds only what is near the screen, so the next control of a
    // long page may not exist yet. Scroll towards it instead of leaving the
    // page for a bar or a pinned button.
    final page = _verticalScrollable(current.context!);
    if (page != null && page.position.hasContentDimensions) {
      final position = page.position;
      final rest = Glide.restOf(position);
      final more = up
          ? rest > position.minScrollExtent + .5
          : rest < position.maxScrollExtent - .5;
      if (searching || more) {
        candidates.removeWhere(
          (n) => n.context == null || !_within(n.context!, page),
        );
      }
      // Past the last control the page still scrolls, so text below it can
      // be read; focus stays where it is.
      if (candidates.isEmpty && more && !searching) {
        return _scrollTowards(current, direction, page);
      }
    }
    if (candidates.isEmpty) return false;
    double far(Rect to) => up ? from.top - to.top : to.bottom - from.bottom;
    double aside(Rect to) =>
        math.max(0, math.max(to.left - from.right, from.left - to.right));
    double score(Rect to) {
      final major = math.max(0.0, _gap(from, to, direction));
      // Centres line up a grid. From a much wider control, such as a text
      // field, the first of the narrower ones below it lines up by its left.
      final minor = from.width > to.width * 1.5
          ? to.left - from.left
          : to.center.dx - from.center.dx;
      return 13 * major * major + minor * minor;
    }

    // Whether [a], in line, is meant rather than [b] to the side.
    bool nearer(Rect a, Rect b) => _gap(from, a, direction) < far(b) + aside(b);

    bool beats(Rect a, Rect b) {
      final straight = aside(a) == 0;
      if (straight != (aside(b) == 0)) {
        if (straight ? nearer(a, b) : nearer(b, a)) return straight;
      }
      return score(a) < score(b);
    }

    return _go(
      current,
      candidates.reduce((a, b) => beats(_atRest(b), _atRest(a)) ? b : a),
      direction,
    );
  }

  static bool _within(BuildContext context, ScrollableState page) {
    var inside = false;
    context.visitAncestorElements((element) {
      if (element == page.context) inside = true;
      return !inside;
    });
    return inside;
  }

  /// Scrolls [page] part of a screen towards [direction], and moves focus
  /// there as soon as a control comes in. A control that a list could drop
  /// is never scrolled out of the part the list keeps, so focus is not lost.
  bool _scrollTowards(
    FocusNode node,
    TraversalDirection direction,
    ScrollableState page,
  ) {
    final view = page.context.findRenderObject();
    final box = node.context?.findRenderObject();
    if (view is! RenderBox || box is! RenderBox || !view.attached) {
      return false;
    }
    final up = direction == TraversalDirection.up;
    final position = page.position;
    final rest = Glide.restOf(position);
    final top = box.hasSize
        ? box.localToGlobal(Offset.zero, ancestor: view).dy +
              position.pixels -
              rest
        : double.nan;
    final bottom = top + (box.hasSize ? box.size.height : 0);
    // A FocusBox keeps itself while focused. Other controls stay only while
    // near the screen: lists keep 250 px beyond each edge.
    const kept = 200.0;
    final keeps =
        node.context?.findAncestorStateOfType<_FocusBoxState>() != null;
    final room = keeps
        ? double.infinity
        : up
        ? position.viewportDimension + kept - top
        : bottom + kept;
    final step = math.min(position.viewportDimension * .6, room);
    if (!step.isFinite || step < 24) return false;
    Glide.to(
      position,
      rest + (up ? -step : step),
      still:
          node.context!
              .getInheritedWidgetOfExactType<MediaQuery>()
              ?.data
              .disableAnimations ??
          false,
    );
    if (Glide.restOf(position) == rest) return false;
    _trail.reading = WeakReference(node);
    _look(node, direction, position, _trail.presses);
    return true;
  }

  void _look(
    FocusNode node,
    TraversalDirection direction,
    ScrollPosition position,
    int press,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (press != _trail.presses ||
          !node.hasPrimaryFocus ||
          node.context == null) {
        return;
      }
      if (_upOrDown(node, direction, searching: true)) return;
      if (Glide.moves(position)) _look(node, direction, position, press);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}

// Horizontal shelves clamp at their ends instead of reaching another shelf.
// Vertical movement still follows the surrounding page's traversal policy.
class RemoteFocusRow extends StatefulWidget {
  const RemoteFocusRow({
    super.key,
    required this.isTV,
    required this.child,
    required this.controller,
    required this.itemCount,
    this.itemWidth = 0,
    this.spacing = 0,
    this.padding = 0,
    this.place,
    this.openEnd = false,
  });
  final bool isTV;
  final Widget child;
  final ScrollController controller;
  final int itemCount;
  final double itemWidth, spacing, padding;

  /// The part of the row that has to be on screen for an item, where items
  /// are not all [itemWidth] wide. Null for one that is always there.
  final (double, double)? Function(int index)? place;

  /// Something stands right of the row: Right on the last card goes there.
  final bool openEnd;
  @override
  State<RemoteFocusRow> createState() => RemoteFocusRowState();
}

class RemoteFocusRowState extends State<RemoteFocusRow> {
  final region = FocusNode(canRequestFocus: false, debugLabel: 'Shelf');
  int? pendingIndex;
  int movement = 0;
  @override
  void dispose() {
    region.dispose();
    super.dispose();
  }

  void scrollTo(int index) {
    if (!widget.controller.hasClients) return;
    final position = widget.controller.position;
    if (!position.hasContentDimensions) return;
    final first = widget.padding + index * (widget.itemWidth + widget.spacing);
    final place = widget.place;
    final part = place == null
        ? (first - 7, first + widget.itemWidth + 7)
        : place(index);
    if (part == null) return;
    Glide.to(
      position,
      _placeInView(
        position,
        start: part.$1,
        end: part.$2 - position.viewportDimension,
      ),
      still: MediaQuery.disableAnimationsOf(context),
    );
  }

  /// Brings [index] onto the screen. False while the remote is already on
  /// its way to another one.
  bool reveal(int index) {
    if (pendingIndex != null && pendingIndex != index) return false;
    scrollTo(index);
    return true;
  }

  FocusNode? itemFocus(int index) => region.traversalDescendants
      .where(
        (focus) =>
            focus.context
                ?.getInheritedWidgetOfExactType<RemoteFocusItem>()
                ?.index ==
            index,
      )
      .firstOrNull;

  /// Moves the remote to an item that is on screen.
  void focusItem(int index) => itemFocus(index)?.requestFocus();

  KeyEventResult key(FocusNode node, KeyEvent event) {
    if (!widget.isTV || (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    final current = FocusManager.instance.primaryFocus;
    if (current == null) return KeyEventResult.ignored;
    final item = current.context
        ?.getInheritedWidgetOfExactType<RemoteFocusItem>();
    if (item == null || widget.itemCount == 0) return KeyEventResult.ignored;
    if (widget.openEnd &&
        step > 0 &&
        (pendingIndex ?? item.index) == widget.itemCount - 1) {
      return KeyEventResult.ignored;
    }
    if (_HeldArrow.tooSoon(
      step < 0 ? TraversalDirection.left : TraversalDirection.right,
    )) {
      return KeyEventResult.handled;
    }
    final index = ((pendingIndex ?? item.index) + step).clamp(
      0,
      widget.itemCount - 1,
    );
    pendingIndex = index;
    scrollTo(index);
    itemFocus(index)?.requestFocus();
    land(index, ++movement);
    return KeyEventResult.handled;
  }

  /// A held arrow can reach a title beyond the list's current lazy children;
  /// focus lands on it once the shelf has come near enough to build it.
  void land(int index, int request) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != movement) return;
      if (region.hasFocus) {
        final target = itemFocus(index);
        if (target == null &&
            widget.controller.hasClients &&
            Glide.moves(widget.controller.position)) {
          land(index, request);
          return;
        }
        target?.requestFocus();
      }
      pendingIndex = null;
    });
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: region,
    canRequestFocus: false,
    onKeyEvent: key,
    child: widget.child,
  );
}

/// The buttons above something with a place of its own to start at, such as
/// a shelf of episodes that opens at the one to watch next.
class RemoteButtonRow extends StatefulWidget {
  const RemoteButtonRow({
    super.key,
    required this.isTV,
    required this.child,
    required this.onDown,
  });
  final bool isTV;

  /// Makes the control that Down goes to from the last line of buttons, and
  /// brings it onto the screen. Null when the nearest one below is right.
  final Future<FocusNode?> Function()? onDown;
  final Widget child;
  @override
  State<RemoteButtonRow> createState() => _RemoteButtonRowState();
}

class _RemoteButtonRowState extends State<RemoteButtonRow> {
  final region = FocusNode(canRequestFocus: false, debugLabel: 'Button row');

  @override
  void dispose() {
    region.dispose();
    super.dispose();
  }

  KeyEventResult key(FocusNode _, KeyEvent event) {
    final onDown = widget.onDown;
    if (!widget.isTV ||
        onDown == null ||
        event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    final current = FocusManager.instance.primaryFocus;
    if (current == null ||
        !current.rect.isFinite ||
        region.traversalDescendants.any(
          (n) => n.rect.top >= current.rect.bottom,
        )) {
      return KeyEventResult.ignored;
    }
    if (!TVViewport.traversal.goBack(current, TraversalDirection.down)) {
      unawaited(down(current, onDown));
    }
    return KeyEventResult.handled;
  }

  Future<void> down(
    FocusNode from,
    Future<FocusNode?> Function() onDown,
  ) async {
    final to = await onDown();
    if (to == null || !mounted || !from.hasPrimaryFocus) return;
    TVViewport.traversal.moved(from, to, TraversalDirection.down);
    to.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: region,
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: key,
    child: widget.child,
  );
}

/// One of two columns side by side. Up and Down on a remote pass the other
/// column by, however close its rows are. Tab finishes one before the next.
class RemoteColumn extends StatelessWidget {
  const RemoteColumn({super.key, required this.child, this.landing});
  final Widget child;

  /// The control that Left or Right from the other column goes to, when that
  /// is not the one at the same height.
  final FocusNode? Function()? landing;
  static Element? _of(BuildContext? context) {
    Element? column;
    context?.visitAncestorElements((element) {
      if (element.widget is RemoteColumn) column = element;
      return column == null;
    });
    return column;
  }

  @override
  Widget build(BuildContext context) =>
      FocusTraversalGroup(policy: TVViewport.traversal, child: child);
}

class RemoteFocusItem extends InheritedWidget {
  const RemoteFocusItem({super.key, required this.index, required super.child});
  final int index;
  @override
  bool updateShouldNotify(RemoteFocusItem old) => old.index != index;
}

// Single-line text editing consumes vertical arrows before normal traversal.
class RemoteTextInput extends StatefulWidget {
  const RemoteTextInput({
    super.key,
    this.isTV,
    required this.builder,
    this.onUp,
    this.onActivate,
    this.onFocusChanged,
    this.multiline = false,
    this.focusNode,
  });

  /// A TV with a remote when left out.
  final bool? isTV;
  final bool multiline;

  /// The field is read-only while [resting]: on a TV the remote only passes
  /// over it, and OK opens the keyboard.
  final Widget Function(FocusNode focus, bool resting) builder;

  /// Lets the owner move focus into the field. Its key handler is replaced.
  final FocusNode? focusNode;
  final VoidCallback? onUp;

  /// For an owner that needs to know when typing starts.
  final ValueChanged<FocusNode>? onActivate;
  final ValueChanged<bool>? onFocusChanged;
  @override
  State<RemoteTextInput> createState() => _RemoteTextInputState();
}

class _RemoteTextInputState extends State<RemoteTextInput> {
  late final focus = (widget.focusNode ?? FocusNode(debugLabel: 'Text input'))
    ..onKeyEvent = key;
  @override
  void initState() {
    super.initState();
    focus.addListener(focusChanged);
  }

  bool typing = false;

  bool get isTV => widget.isTV ?? AppLayout.tvOf(context) && !isDesktop;

  void focusChanged() {
    if (typing && !focus.hasFocus) setState(() => typing = false);
    widget.onFocusChanged?.call(focus.hasFocus);
  }

  void type() {
    if (widget.onActivate case final activate?) return activate(focus);
    setState(() => typing = true);
    focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !typing || !focus.hasFocus) return;
      focus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.requestKeyboard();
    });
  }

  KeyEventResult key(FocusNode node, KeyEvent event) {
    if (!isTV ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        widget.multiline && View.of(context).viewInsets.bottom > 0) {
      return KeyEventResult.ignored;
    }
    // Enter of a real keyboard still ends the typing it is part of.
    final enter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (widget.onActivate != null || !isDesktop) {
      if (event.logicalKey == LogicalKeyboardKey.select ||
          enter && (widget.onActivate != null || !typing)) {
        if (event is KeyDownEvent) type();
        return KeyEventResult.handled;
      }
    }
    // Move by position, so a button beside the field is not taken for the
    // control below or above it.
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (!node.focusInDirection(TraversalDirection.down)) node.nextFocus();
      return KeyEventResult.handled;
    }
    // Past the end of the text, Right reaches a button beside the field.
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      final value = node.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.textEditingValue;
      if (value != null &&
          value.selection.isCollapsed &&
          value.selection.baseOffset >= value.text.length &&
          node.focusInDirection(TraversalDirection.right)) {
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (widget.onUp case final up?) {
        up();
      } else if (!node.focusInDirection(TraversalDirection.up)) {
        node.previousFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    focus.removeListener(focusChanged);
    if (widget.focusNode == null) focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rests = isTV && !isDesktop && widget.onActivate == null;
    final field = widget.builder(
      focus,
      // A screen reader presses the field itself, not a key.
      rests && !typing && !MediaQuery.accessibleNavigationOf(context),
    );
    if (!rests) return field;
    return Listener(onPointerUp: (_) => type(), child: field);
  }
}

/// How much a button asks for attention. One [primary] per screen.
enum ButtonVariant {
  /// Shu fill: Resume, Play, Sign in, Apply.
  primary,

  /// Raised panel with a hairline: Add to list, Download, Play on.
  secondary,

  /// Red text only: dialog actions, More, Reset.
  text,

  /// Like [secondary], in the danger colour: Sign out, Delete.
  danger,
}

enum ButtonSize { md, sm }

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.filled = false,
    this.variant,
    this.size = ButtonSize.md,
    this.isTV = false,
    this.autofocus = false,
    this.focusNode,
    this.disabledReason,
    this.iconOnly = false,
    this.trailingIcon,
    this.gold = false,
    this.frameGap = 5,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// A gold edge and icon: what it stands for is on.
  final bool gold;

  /// A square button that shows only [icon]; [label] becomes its tooltip and
  /// spoken name.
  final bool iconOnly;

  /// A small icon after the label, such as a chevron on a button that opens
  /// a picker.
  final IconData? trailingIcon;

  /// Shorthand for [ButtonVariant.primary] when [variant] is not given.
  final bool filled;
  final ButtonVariant? variant;
  final ButtonSize size;
  final bool isTV, autofocus;
  final FocusNode? focusNode;
  final String? disabledReason;

  /// Between the button and its focus ring. Buttons in a narrow row stand
  /// closer together with less.
  final double frameGap;

  ButtonVariant get kind =>
      variant ?? (filled ? ButtonVariant.primary : ButtonVariant.secondary);

  /// Button height for [size] on this device.
  static double heightOf(ButtonSize size, bool isTV) => switch (size) {
    // Never under 48 on a phone, the smallest comfortable touch target;
    // a small button there is only narrower and one line.
    ButtonSize.md => isTV ? 56 : 48,
    ButtonSize.sm => 48,
  };

  @override
  Widget build(BuildContext context) {
    final off = onPressed == null;
    final (fill, border, ink) = off
        ? (line, Colors.transparent, muted)
        : switch (kind) {
            ButtonVariant.primary => (
              context.accent,
              Colors.transparent,
              bgDeep,
            ),
            ButtonVariant.secondary => (
              panelRaised,
              gold ? sealGold : context.accent.withValues(alpha: .55),
              fg,
            ),
            ButtonVariant.text => (
              Colors.transparent,
              Colors.transparent,
              context.accentText,
            ),
            ButtonVariant.danger => (panelRaised, line, danger),
          };
    final pad = kind == ButtonVariant.text
        ? (isTV ? 12.0 : 8.0)
        : size == ButtonSize.sm
        ? (isTV ? 16.0 : 12.0)
        : (isTV ? 20.0 : 16.0);
    final button = FocusBox(
      isTV: isTV,
      autofocus: autofocus,
      focusNode: focusNode,
      radius: KageRadius.button,
      frameGap: frameGap,
      onPressed: onPressed,
      semanticLabel: iconOnly ? label : null,
      semanticHint: off ? disabledReason : null,
      child: AnimatedContainer(
        duration: KageMotion.base,
        curve: KageMotion.enter,
        constraints: BoxConstraints(
          minHeight: heightOf(size, isTV),
          minWidth: iconOnly ? heightOf(size, isTV) : 0,
        ),
        padding: iconOnly
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(horizontal: pad, vertical: 6),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(KageRadius.button),
          border: Border.all(color: border),
        ),
        child: iconOnly && icon != null
            ? Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: isTV ? 24 : 20,
                    color: gold && !off ? sealGold : ink,
                  ),
                  if (trailingIcon != null) ...[
                    const SizedBox(width: 6),
                    Icon(trailingIcon, size: isTV ? 20 : 16, color: muted),
                  ],
                ],
              )
            // A stretched button keeps its label in the middle; a loose
            // one stays as wide as its label.
            : Align(
                widthFactor: 1,
                heightFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        size: isTV ? 24 : 20,
                        color: gold && !off ? sealGold : ink,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: size == ButtonSize.sm ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: uiStyle(
                          context,
                          weight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                    if (trailingIcon != null) ...[
                      const SizedBox(width: 6),
                      Icon(trailingIcon, size: isTV ? 20 : 16, color: muted),
                    ],
                  ],
                ),
              ),
      ),
    );
    if (iconOnly) {
      return Tooltip(
        message: disabledReason ?? label,
        excludeFromSemantics: true,
        child: button,
      );
    }
    if (onPressed != null || disabledReason == null) return button;
    return Tooltip(
      message: disabledReason!,
      excludeFromSemantics: true,
      child: button,
    );
  }
}

/// A button of the remote and what it does here.
class KeyHint extends StatelessWidget {
  const KeyHint(this.name, this.does, {super.key, this.onTap});
  final String name, does;

  /// What a screen reader does with it; the remote has the key itself.
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: onTap != null,
      onTap: onTap,
      child: _keyAndWords(context),
    ),
  );

  Widget _keyAndWords(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(KageRadius.tag),
          border: Border.all(width: 2, color: lineStrong),
        ),
        child: Text(
          name,
          style: uiStyle(
            context,
            size: 20,
            weight: FontWeight.w700,
            color: fgBright,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Flexible(child: Text(does, style: uiStyle(context, size: 20))),
    ],
  );
}

/// Lets go of a dialog's text once its field is gone, which is after the
/// dialog has answered and faded out.
class DisposeText extends StatefulWidget {
  const DisposeText(this.controller, {super.key, required this.child});
  final TextEditingController controller;
  final Widget child;
  @override
  State<DisposeText> createState() => _DisposeTextState();
}

class _DisposeTextState extends State<DisposeText> {
  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A number with − and + on either side. Holding a button repeats it,
/// faster the longer it is held; tapping the number types a value.
class AppStepper extends StatefulWidget {
  const AppStepper({
    super.key,
    required this.label,
    required this.value,
    required this.text,
    required this.onChanged,
    this.min = 0,
    this.max,
    this.isTV = false,
    this.enabled = true,
  });

  /// What the number counts, for tooltips and the type-in dialog.
  final String label;
  final int value, min;
  final int? max;

  /// How the value reads, like "3 / 12" or "Unscored".
  final String text;
  final ValueChanged<int> onChanged;
  final bool isTV, enabled;

  @override
  State<AppStepper> createState() => _AppStepperState();
}

class _AppStepperState extends State<AppStepper> {
  Timer? repeat;
  int held = 0;

  int clamp(int v) {
    final top = widget.max;
    return math.max(widget.min, top == null ? v : math.min(top, v));
  }

  bool can(int delta) =>
      widget.enabled && clamp(widget.value + delta) != widget.value;

  void step(int delta) {
    if (can(delta)) widget.onChanged(clamp(widget.value + delta));
  }

  /// Starts repeating after a short hold. Raw pointer events, so the
  /// button's own tap and tooltip gestures still work.
  void hold(int delta) {
    held = 0;
    repeat?.cancel();
    repeat = Timer(const Duration(milliseconds: 450), () {
      repeat = Timer.periodic(const Duration(milliseconds: 90), (_) {
        held++;
        // One at a time for a second, then five, then ten.
        step(
          delta *
              (held > 30
                  ? 10
                  : held > 11
                  ? 5
                  : 1),
        );
        if (!can(delta)) stop();
      });
    });
  }

  void stop() {
    repeat?.cancel();
    repeat = null;
  }

  @override
  void didUpdateWidget(AppStepper old) {
    super.didUpdateWidget(old);
    if (!widget.enabled) stop();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  Future<void> type() async {
    final controller = TextEditingController(text: '${widget.value}');
    final top = widget.max;
    final result = await showDialog<int>(
      context: context,
      builder: (context) {
        void done() =>
            Navigator.pop(context, int.tryParse(controller.text.trim()));
        return AlertDialog(
          title: Text(widget.label),
          content: DisposeText(
            controller,
            child: RemoteTextInput(
              isTV: widget.isTV,
              builder: (focus, resting) => FieldName(
                widget.label,
                controller: controller,
                child: TextField(
                  key: const Key('stepper-input'),
                  focusNode: focus,
                  readOnly: resting,
                  autofocus: true,
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    hintText: top == null
                        ? tr('From {from}', {'from': widget.min})
                        : tr('From {from} to {to}', {
                            'from': widget.min,
                            'to': top,
                          }),
                  ),
                  onSubmitted: (_) => done(),
                ),
              ),
            ),
          ),
          actions: [
            AppButton(
              label: tr('Cancel'),
              variant: ButtonVariant.text,
              isTV: widget.isTV,
              onPressed: () => Navigator.pop(context),
            ),
            AppButton(
              label: tr('Set'),
              variant: ButtonVariant.primary,
              isTV: widget.isTV,
              onPressed: done,
            ),
          ],
        );
      },
    );
    if (result != null && mounted) widget.onChanged(clamp(result));
  }

  Widget button(int delta) {
    final name =
        '${delta < 0 ? tr('Decrease') : tr('Increase')} '
        '${widget.label.toLowerCase()}';
    final live = can(delta);
    return Listener(
      onPointerDown: live ? (_) => hold(delta) : null,
      onPointerUp: (_) {
        stop();
        // Letting go of a held button is a tap too, but not one more step.
        scheduleMicrotask(() => held = 0);
      },
      onPointerCancel: (_) => stop(),
      child: AppButton(
        label: name,
        icon: delta < 0 ? LucideIcons.minus : LucideIcons.plus,
        iconOnly: true,
        isTV: widget.isTV,
        onPressed: live
            ? () {
                if (held == 0) step(delta);
              }
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      button(-1),
      const SizedBox(width: KageSpace.s2),
      Expanded(
        child: FocusBox(
          key: ValueKey('stepper-${widget.label}'),
          isTV: widget.isTV,
          radius: KageRadius.input,
          onPressed: widget.enabled ? type : null,
          semanticLabel: '${widget.label}, ${widget.text}',
          semanticHint: tr('Type a number'),
          child: Tooltip(
            message: tr('Type a number'),
            child: Container(
              height: AppButton.heightOf(ButtonSize.md, widget.isTV),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fgBright.withValues(alpha: .04),
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(KageRadius.input),
              ),
              child: Text(
                widget.text,
                style: uiStyle(context, weight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: KageSpace.s2),
      button(1),
    ],
  );
}

/// Pick one of a few (2 to about 7): one plate, the chosen segment on a
/// darker tile.
class AppSegmented<T> extends StatelessWidget {
  const AppSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.isTV = false,
    this.keyOf,
    this.expand = false,
    this.byLength = false,
    this.columns,
  });
  final List<(T, String)> options;

  /// Lays the segments out in rows of this many, each row full width, for
  /// choices too many for one line.
  final int? columns;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool isTV;

  /// Key for each segment, for tests and focus.
  final Key Function(T value)? keyOf;

  /// Segments share the full width instead of hugging their labels: equally,
  /// or [byLength] with more of it for a longer label.
  final bool expand, byLength;

  @override
  Widget build(BuildContext context) {
    Widget segment(T value, String label) {
      final child = AppSegment(
        key: keyOf?.call(value),
        label: label,
        selected: value == selected,
        isTV: isTV,
        fills: expand,
        onPressed: () => onChanged(value),
      );
      return expand
          ? Expanded(flex: byLength ? label.length + 4 : 1, child: child)
          : child;
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: panel,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.input),
      ),
      child: switch (columns) {
        final n? => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < options.length; i += n)
              Row(
                children: [
                  for (var j = i; j < i + n; j++)
                    if (j < options.length)
                      Expanded(
                        child: AppSegment(
                          key: keyOf?.call(options[j].$1),
                          label: options[j].$2,
                          selected: options[j].$1 == selected,
                          isTV: isTV,
                          onPressed: () => onChanged(options[j].$1),
                        ),
                      )
                    else
                      const Spacer(),
                ],
              ),
          ],
        ),
        null when expand => Row(
          children: [for (final (v, l) in options) segment(v, l)],
        ),
        // Longer words than there is room for get smaller.
        null => FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [for (final (v, l) in options) segment(v, l)],
          ),
        ),
      },
    );
  }
}

/// One segment of [AppSegmented].
class AppSegment extends StatelessWidget {
  const AppSegment({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.isTV = false,
    this.fills = false,
  });
  final String label;
  final bool selected, isTV;
  final VoidCallback onPressed;

  /// Whether the segment is given its width, so the label can use nearly all
  /// of it before it shrinks.
  final bool fills;
  @override
  Widget build(BuildContext context) => FocusBox(
    isTV: isTV,
    radius: KageRadius.segment,
    onPressed: onPressed,
    selected: selected,
    child: AnimatedContainer(
      duration: KageMotion.fast,
      constraints: BoxConstraints(minHeight: (isTV ? 52 : 40) - 6),
      padding: EdgeInsets.symmetric(
        horizontal: fills
            ? 4
            : isTV
            ? 20
            : 14,
      ),
      decoration: BoxDecoration(
        color: selected ? selectedPanel : Colors.transparent,
        borderRadius: BorderRadius.circular(KageRadius.segment),
      ),
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: uiStyle(
              context,
              color: selected ? fgBright : muted,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Pick many: a removable or toggled token, such as a genre. Chosen chips
/// get a darker tile, a Shu outline and a check.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.isTV = false,
    this.autofocus = false,
    this.icon = LucideIcons.check,
  });
  final String label;
  final bool selected, isTV, autofocus;

  /// Before the label of a chosen chip.
  final IconData icon;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => FocusBox(
    isTV: isTV,
    autofocus: autofocus,
    onPressed: onPressed,
    selected: selected,
    radius: KageRadius.chip,
    outsideFrame: true,
    touchRoom: const EdgeInsets.symmetric(vertical: 4),
    child: AnimatedContainer(
      duration: KageMotion.fast,
      constraints: BoxConstraints(minHeight: isTV ? 48 : 40),
      padding: EdgeInsets.symmetric(horizontal: isTV ? 16 : 12),
      decoration: BoxDecoration(
        color: selected ? selectedPanel : panelRaised,
        borderRadius: BorderRadius.circular(KageRadius.chip),
        border: Border.all(color: selected ? context.accent : line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) ...[
            Icon(icon, size: isTV ? 18 : 14, color: fgBright),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: uiStyle(
              context,
              size: isTV ? 17 : 14,
              color: selected ? fgBright : fg,
              weight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Facts about a title as one line of text ("★ 7.6 · TV · 12 ep · 2026"),
/// not a row of chips.
class MetaText extends StatelessWidget {
  const MetaText(
    this.parts, {
    super.key,
    this.size = 16,
    this._color,
    this.maxLines = 2,
  });
  final List<String> parts;
  final double size;
  final Color? _color;
  Color get color => _color ?? muted;
  final int maxLines;
  @override
  Widget build(BuildContext context) {
    final text = parts.where((p) => p.trim().isNotEmpty).join(' · ');
    if (text.isEmpty) return const SizedBox.shrink();
    return Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: uiStyle(context, size: size, color: color),
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      OtakaseSeal(size: AppLayout.tvOf(context) ? 34 : 29),
      const SizedBox(width: 7),
      Text(
        'OTAKASE',
        style: display.copyWith(
          fontSize: AppLayout.tvOf(context) ? 22 : 19,
          letterSpacing: -.57,
        ),
      ),
    ],
  );
}

/// The one back button: the logo, with the platform's tooltip. Only its seal
/// where the name has no room, or stands on the page already.
class AppBackButton extends StatelessWidget {
  const AppBackButton({
    super.key,
    this.focusNode,
    this.autofocus = false,
    this.short = false,
    this.onPressed,
  });
  final FocusNode? focusNode;
  final bool autofocus, short;
  final VoidCallback? onPressed;

  /// From the button's edge to the logo.
  static const edge = 8.0;

  @override
  Widget build(BuildContext context) => IconButton(
    focusNode: focusNode,
    autofocus: autofocus,
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    padding: const EdgeInsets.all(edge),
    icon: short || SubPanelScope.of(context)
        ? OtakaseSeal(size: AppLayout.tvOf(context) ? 34 : 29)
        : MediaQuery.withNoTextScaling(child: const Brand()),
    onPressed: onPressed ?? () => Navigator.maybePop(context),
  );
}

/// The title of a page or a part of one: screen readers jump from one to the
/// next.
class Heading extends StatelessWidget {
  const Heading({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      Semantics(container: true, header: true, child: child);
}

/// Keeps a text field's name for screen readers: its hint, which was the
/// name, is gone once something is typed.
class FieldName extends StatelessWidget {
  const FieldName(
    this.name, {
    super.key,
    required this.controller,
    required this.child,
  });
  final String name;
  final TextEditingController controller;
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    child: child,
    builder: (context, child) =>
        Semantics(label: controller.text.isEmpty ? null : name, child: child),
  );
}

/// Around a page that starts with its [PageHeading], so that every one of
/// them starts at the same place.
EdgeInsets pagePadding(BuildContext context) {
  final side = AppLayout.tvOf(context) ? 24.0 : 20.0;
  return EdgeInsets.fromLTRB(side, 8, side, contentBottom(context));
}

/// The title at the top of a page, behind the same big red kanji as the
/// rows of Home.
class PageHeading extends StatelessWidget {
  const PageHeading(
    this.title,
    this.kanji, {
    super.key,
    this.note,
    this.action,
    this.tabs = true,
  });
  final String title, kanji;

  /// A smaller line under the title.
  final String? note;

  /// A button at the far end.
  final Widget? action;

  /// False while leaving the page for its neighbour would end something.
  final bool tabs;
  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    if (PageTabs.of(context) case final all? when tabs) {
      final said = all.tabs[all.chosen].titled && title.isNotEmpty;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PageTabRow(),
            if (said || note != null || action != null) ...[
              const SizedBox(height: KageSpace.s3),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (said) SectionLabel(title),
                        if (note case final note?)
                          Text(note, style: roleStyle(context, TextRole.meta)),
                      ],
                    ),
                  ),
                  ?action,
                ],
              ),
            ],
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          KanjiMark(kanji, size: wide ? 48 : 38),
          SizedBox(width: wide ? 16 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Screen readers say it when the page opens, as they do with
                // the title of a bar.
                Semantics(
                  container: true,
                  header: true,
                  namesRoute: true,
                  child: Text(
                    title,
                    style: uiStyle(
                      context,
                      size: wide ? 32 : 29,
                      weight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ),
                if (note case final note?)
                  Text(note, style: roleStyle(context, TextRole.meta)),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// One of the pages that share a place under More.
class PageTab {
  const PageTab(
    this.name,
    this.kanji,
    this.page, {
    this.titled = false,
    this.waiting = false,
  });

  /// In the viewer's language.
  final String name;
  final String kanji;
  final WidgetBuilder page;

  /// Whether the page's own title says more than [name], such as which week.
  final bool titled;

  /// Whether something there waits to be seen.
  final bool waiting;
}

/// Pages that belong together, one at a time. Their [PageHeading] shows the
/// way to the others in place of the title.
class PageTabs extends StatefulWidget {
  const PageTabs(this.tabs, {super.key, this.first = 0});
  final List<PageTab> tabs;
  final int first;

  static PageTabsState? of(BuildContext context) {
    final state = context
        .dependOnInheritedWidgetOfExactType<_PageTabsScope>()
        ?.state;
    return state == null || state.tabs.length < 2 ? null : state;
  }

  @override
  State<PageTabs> createState() => PageTabsState();
}

class PageTabsState extends State<PageTabs> {
  late int chosen = widget.first;
  late final _focus = [
    for (final tab in tabs) FocusNode(debugLabel: 'Tab ${tab.kanji}'),
  ];
  List<PageTab> get tabs => widget.tabs;

  void choose(int i) {
    if (i == chosen) return;
    Sounds.instance.play(Sound.tab, i);
    setState(() => chosen = i);
    // The new page may ask for the focus itself. It stays on the tabs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus[i].requestFocus();
    });
  }

  @override
  void dispose() {
    for (final node in _focus) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PageTabsScope(
    state: this,
    chosen: chosen,
    tabs: tabs,
    child: KeyedSubtree(
      key: ValueKey(chosen),
      child: Builder(builder: tabs[chosen].page),
    ),
  );
}

class _PageTabsScope extends InheritedWidget {
  const _PageTabsScope({
    required this.state,
    required this.chosen,
    required this.tabs,
    required super.child,
  });
  final PageTabsState state;
  final int chosen;
  final List<PageTab> tabs;
  @override
  bool updateShouldNotify(_PageTabsScope old) =>
      old.chosen != chosen || old.tabs != tabs;
}

/// The names of the pages in [PageTabs], as books standing side by side.
class PageTabRow extends StatelessWidget {
  const PageTabRow({super.key});

  /// Whether every word of [names] fits its share of a phone or a panel.
  static bool _fits(BuildContext context, List<String> names) {
    final room =
        (SubPanelScope.of(context)
                ? SubPanelScope.width(context) - 48
                : MediaQuery.sizeOf(context).width - 40) /
            names.length -
        KageSpace.s1 -
        2 * KageSpace.s2 -
        5;
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    );
    final style = uiStyle(context, size: 15, weight: FontWeight.w700);
    final fits = names.expand((name) => name.split(' ')).every((word) {
      painter
        ..text = TextSpan(text: word, style: style)
        ..layout();
      return painter.width <= room;
    });
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final all = PageTabs.of(context);
    if (all == null) return const SizedBox.shrink();
    final wide = AppLayout.tvOf(context);
    // A panel beside the page is as narrow as a phone.
    final roomy = wide && !SubPanelScope.of(context);
    final stacked =
        !roomy && !_fits(context, [for (final tab in all.tabs) tab.name]);
    final beside = roomy || stacked;
    Widget book(int i) {
      final tab = all.tabs[i], chosen = i == all.chosen;
      final name = Text(
        tab.name,
        textAlign: beside ? TextAlign.start : TextAlign.center,
        style: uiStyle(
          context,
          size: roomy ? 22 : 15,
          weight: chosen ? FontWeight.w700 : FontWeight.w500,
          color: chosen ? fgBright : muted,
          height: 1.2,
        ),
      );
      final mark = WaitingDot(
        shown: tab.waiting && !chosen,
        child: KanjiMark(
          tab.kanji,
          size: roomy ? 30 : 24,
          color: chosen ? null : muted,
        ),
      );
      return FocusBox(
        key: ValueKey('tab-${tab.kanji}'),
        isTV: wide,
        focusNode: all._focus[i],
        radius: KageRadius.spine,
        frameGap: 2,
        selected: chosen,
        onPressed: () => all.choose(i),
        // Screen readers say the chosen one when the page opens.
        child: Semantics(
          header: chosen,
          namesRoute: chosen,
          child: ClipRRect(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(KageRadius.spine),
              right: Radius.circular(KageRadius.thumb),
            ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: EdgeInsets.symmetric(
                horizontal: beside ? KageSpace.s4 : KageSpace.s2,
                vertical: KageSpace.s2,
              ),
              decoration: BoxDecoration(
                color: chosen ? panelRaised : panel,
                border: Border(
                  left: BorderSide(
                    color: chosen ? context.accent : lineStrong,
                    width: 3,
                  ),
                ),
              ),
              child: beside
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        mark,
                        const SizedBox(width: KageSpace.s3),
                        Flexible(child: name),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [mark, const SizedBox(height: 4), name],
                    ),
            ),
          ),
        ),
      );
    }

    if (stacked) {
      return FrameOutdent(
        by: 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (var i = 0; i < all.tabs.length; i++) book(i)],
        ),
      );
    }
    if (roomy) {
      return FrameOutdent(
        by: 2,
        child: Wrap(
          spacing: KageSpace.s2,
          runSpacing: KageSpace.s2,
          children: [for (var i = 0; i < all.tabs.length; i++) book(i)],
        ),
      );
    }
    return FrameOutdent(
      by: 2,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < all.tabs.length; i++) ...[
              if (i > 0) const SizedBox(width: KageSpace.s1),
              Expanded(child: book(i)),
            ],
          ],
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.title, {super.key, this.kanji});
  final String title;

  /// A big red kanji before the title.
  final String? kanji;
  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final words = Heading(
      child: Text(
        title,
        style: uiStyle(
          context,
          size: wide ? (kanji == null ? 26 : 28) : 21,
          weight: kanji == null ? FontWeight.w600 : FontWeight.w700,
        ),
      ),
    );
    if (kanji == null) return words;
    return Row(
      children: [
        KanjiMark(kanji!, size: wide ? 44 : 32),
        SizedBox(width: wide ? 16 : 12),
        Expanded(child: words),
      ],
    );
  }
}

/// A brush-heavy kanji used as a picture: silent for screen readers, and it
/// leaves large text to the words beside it. Only the characters in
/// NotoSerifJP.ttf are drawn this way.
class KanjiMark extends StatelessWidget {
  const KanjiMark(this.kanji, {super.key, required this.size, this.color});
  final String kanji;
  final double size;

  /// The app's accent without one.
  final Color? color;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      kanji,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: TextStyle(
        fontFamily: 'NotoSerifJP',
        fontFamilyFallback: const ['NotoSansJP'],
        fontWeight: FontWeight.w900,
        fontSize: size,
        height: 1.1,
        color: color ?? context.accent,
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.action,
    this.error = false,
  });
  final String message;
  final Widget? action;
  final bool error;
  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Text(
                error ? '迷' : '空',
                style: TextStyle(
                  fontFamily: 'NotoSansJP',
                  fontSize: AppLayout.tvOf(context) ? 25 : 24,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: context.accentText,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: uiStyle(context, color: muted),
            ),
            const SizedBox(height: 16),
            if (action != null)
              action!
            else
              Text(
                tr('Leave it to us.'),
                style: uiStyle(context, color: muted),
              ),
          ],
        ),
      ),
    ),
  );
}

class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({super.key, this.width, this.height = 16});
  final double? width;
  final double height;
  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Loading'),
    child: Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: line.withValues(alpha: .65),
        borderRadius: BorderRadius.circular(KageRadius.md),
      ),
    ),
  );
}

class SkeletonShimmer extends StatefulWidget {
  const SkeletonShimmer({super.key, required this.child});
  final Widget child;
  @override
  State<SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<SkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late final ticker = SlowTicker(this, (elapsed) {
    final once = KageMotion.shimmer.inMicroseconds;
    along.value = elapsed.inMicroseconds % once / once;
  });

  /// How far the light has come over the blocks, from 0 to 1.
  final along = ValueNotifier(0.0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      ticker.stop();
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    along.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    // Said once, however many blocks stand in for the content.
    label: tr('Loading'),
    excludeSemantics: true,
    child: RepaintBoundary(
      child: ValueListenableBuilder(
        valueListenable: along,
        child: RepaintBoundary(child: widget.child),
        builder: (context, along, child) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment(-2 + along * 4, -.3),
            end: Alignment(-1 + along * 4, .3),
            colors: [line, line.withValues(alpha: .3), line],
          ).createShader(rect),
          child: child,
        ),
      ),
    ),
  );
}

/// Stand-in rows while a list loads: shimmering blocks the height of a
/// row, so the page does not jump when the rows arrive.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 3, this.height = 56});
  final int rows;
  final double height;
  @override
  Widget build(BuildContext context) => SkeletonShimmer(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KageSpace.s1),
            child: SkeletonBlock(height: height - KageSpace.s2),
          ),
      ],
    ),
  );
}

/// The animated thread: a thin Shu line that runs while an action works.
/// Content that is loading shows a skeleton instead.
class WorkingLine extends StatelessWidget {
  const WorkingLine({super.key, this.label});
  final String? label;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label ?? trAs('busy', 'Working'),
    child: ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(KageRadius.mark)),
      child: LinearProgressIndicator(
        minHeight: 2,
        color: context.accent,
        backgroundColor: line,
      ),
    ),
  );
}

class PageSkeleton extends StatelessWidget {
  const PageSkeleton({super.key, this.hero = false});
  final bool hero;
  @override
  Widget build(BuildContext context) => SkeletonShimmer(
    child: ListView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, contentBottom(context)),
      children: [
        Row(
          children: [
            Image.asset('assets/mark.png', width: 32, height: 32),
            const SizedBox(width: 16),
            const SkeletonBlock(width: 160),
          ],
        ),
        const SizedBox(height: 24),
        if (hero) const SkeletonBlock(height: 320),
        const SizedBox(height: 24),
        const SkeletonBlock(width: 160, height: 12),
        const SizedBox(height: 20),
        Row(
          children: List.generate(
            3,
            (i) => const Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: 12),
                child: SkeletonBlock(height: 180),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        const SkeletonBlock(width: 220, height: 12),
        const SizedBox(height: 12),
        const SkeletonBlock(height: 12),
      ],
    ),
  );
}

class ImageSources extends InheritedWidget {
  const ImageSources({super.key, required this.provider, required super.child});
  final ImageProvider Function(String) provider;
  static ImageProvider? of(BuildContext context, String url) =>
      context.dependOnInheritedWidgetOfExactType<ImageSources>()?.provider(url);
  @override
  bool updateShouldNotify(ImageSources old) => old.provider != provider;
}

class CoverImage extends StatelessWidget {
  const CoverImage(
    this.url, {
    super.key,
    required this.width,
    required this.height,
    this.banner = false,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.wash = false,
  });
  final String url;
  final double width, height;
  final bool banner;
  final BoxFit fit;
  final Alignment alignment;

  /// A soft colour wash of the art: decoded a few pixels wide and smoothed
  /// on the way up, which looks like a blur without a blur pass per frame.
  final bool wash;
  @override
  Widget build(BuildContext context) {
    final pixels = wash
        ? 24
        : ((banner ? math.max(width, height * 4) : width) *
                  MediaQuery.devicePixelRatioOf(context))
              .round()
              .clamp(160, banner ? 2560 : 480);
    if (url.isEmpty) {
      return SizedBox(
        width: width,
        height: height,
        child: ColoredBox(color: panel),
      );
    }
    final source = ImageSources.of(context, url);
    if (source != null) {
      return RepaintBoundary(
        child: Image(
          image: ResizeImage.resizeIfNeeded(pixels, null, source),
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
        ),
      );
    }
    return RepaintBoundary(
      child: CachedNetworkImage(
        imageUrl: url,
        cacheManager: pictures,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        // Made smaller as it is decoded, not in the cache on disk: that
        // decodes each picture twice, packs it again as a PNG and keeps
        // both files.
        memCacheWidth: pixels,
        // Smooth the tiny wash on its way up; sharp art keeps the default.
        filterQuality: wash ? FilterQuality.medium : FilterQuality.low,
        fadeInDuration: KageMotion.base,
        placeholder: (_, url) => SkeletonBlock(width: width, height: height),
        errorWidget: (_, url, error) => SizedBox(
          width: width,
          height: height,
          child: ColoredBox(color: panel),
        ),
      ),
    );
  }
}

// Keep the overlay clearance equal to the TV header's measured type and frame.
double tvHeaderExtent(BuildContext context) =>
    math.max(27, MediaQuery.paddingOf(context).top) +
    math.max(48, MediaQuery.textScalerOf(context).scale(20) * 1.4 + 10) +
    14 +
    12;

/// Art for an episode with no still of its own and a show with no banner:
/// the cover as a soft colour wash with the episode number on it, so a row
/// of episodes doesn't repeat one cropped poster.
class EpisodeArtFallback extends StatelessWidget {
  const EpisodeArtFallback(
    this.cover,
    this.episode, {
    super.key,
    required this.width,
    required this.height,
  });
  final String cover;
  final int episode;
  final double width, height;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: panelRaised),
        Opacity(
          opacity: .55,
          child: Transform.scale(
            scale: 1.3,
            child: CoverImage(cover, width: width, height: height, wash: true),
          ),
        ),
        Center(
          child: Text(
            episode.toString().padLeft(2, '0'),
            style: display.copyWith(
              fontSize: height * .42,
              height: 1,
              color: fgBright.withValues(alpha: .92),
              shadows: const [Shadow(color: scrim, blurRadius: 12)],
            ),
          ),
        ),
      ],
    ),
  );
}

/// A show without a banner in a wide slot: the cover as a colour wash with
/// the sharp cover set into it, instead of a cropped, enlarged poster.
class WideCoverArt extends StatelessWidget {
  const WideCoverArt(
    this.cover, {
    super.key,
    required this.width,
    required this.height,
  });
  final String cover;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    final inset = height * .1;
    final posterHeight = height - inset * 2;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: panelRaised),
          Opacity(
            opacity: .55,
            child: Transform.scale(
              scale: 1.3,
              child: CoverImage(
                cover,
                width: width,
                height: height,
                wash: true,
              ),
            ),
          ),
          Positioned(
            left: inset * 1.4,
            top: inset,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(KageRadius.sm),
              child: CoverImage(
                cover,
                width: posterHeight * 2 / 3,
                height: posterHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class HeroArt extends StatelessWidget {
  const HeroArt(
    this.anime, {
    super.key,
    required this.height,
    this.posterPadding = EdgeInsets.zero,
    this.poster = true,
    this.melts = false,
  });
  final Anime anime;
  final double height;

  /// Lies on the page itself, so it fades into the sky behind that.
  final bool melts;

  /// Space kept around the poster shown when there is no banner, so it stays
  /// clear of anything drawn over the art.
  final EdgeInsets posterPadding;

  /// Whether a wide screen without a banner shows the cover as a poster.
  /// Off where the page draws its own poster.
  final bool poster;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final cover = anime.coverLarge.isNotEmpty ? anime.coverLarge : anime.cover;
    // A phone is about as wide as the cover: it fills the header, cropped
    // to the upper part where faces usually are. Wider screens would blow
    // the cover up past its resolution, so it becomes a soft colour wash
    // with the cover itself shown as a framed poster.
    final narrow = width < 700;
    final framed = poster && !narrow;
    final posterHeight = posterPadding == EdgeInsets.zero
        ? height * .74
        : height - posterPadding.vertical;
    final melt = melts && Scenery.of(context).back != null;
    final art = ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: bgDeep),
          if (anime.banner.isNotEmpty)
            CoverImage(anime.banner, width: width, height: height, banner: true)
          else if (narrow)
            CoverImage(
              key: const Key('hero-fallback-cover'),
              cover,
              width: width,
              height: height,
              banner: true,
              alignment: const Alignment(0, -.45),
            )
          else ...[
            Opacity(
              key: const Key('hero-fallback-backdrop'),
              opacity: .5,
              child: Transform.scale(
                scale: 1.2,
                child: CoverImage(
                  cover,
                  width: width,
                  height: height,
                  alignment: const Alignment(0, -.3),
                  wash: true,
                ),
              ),
            ),
            if (framed)
              Padding(
                padding: posterPadding == EdgeInsets.zero
                    ? EdgeInsets.fromLTRB(0, height * .13, width * .08, 0)
                    : posterPadding,
                child: Align(
                  alignment: posterPadding == EdgeInsets.zero
                      ? Alignment.topRight
                      : Alignment.centerRight,
                  child: Container(
                    width: posterHeight * 2 / 3,
                    height: posterHeight,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(KageRadius.poster),
                      boxShadow: const [
                        BoxShadow(
                          color: scrim,
                          blurRadius: 30,
                          offset: Offset(0, 14),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(KageRadius.poster),
                      child: CoverImage(
                        key: const Key('hero-fallback-poster'),
                        cover,
                        width: posterHeight * 2 / 3,
                        height: posterHeight,
                      ),
                    ),
                  ),
                ),
              ),
          ],
          if (!melt) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [bg, bg85, bgClear],
                  stops: [0, .38, 1],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [bgClear, bg30, bg],
                  stops: [0, .6, 1],
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return melt ? LookMelt(child: art) : art;
  }
}

/// Opens a sub-page (settings, accounts, details) the one way each screen
/// expects: a full page on a phone and a panel from the right edge on a TV
/// or computer, with the page still in view beside it.
Future<T?> openSubPage<T>(
  BuildContext context,
  Widget page, {
  required bool isTV,
  String? label,
}) {
  if (!isTV) {
    return Navigator.push<T>(context, OtakaseRoute<T>(builder: (_) => page));
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: label ?? tr('Close'),
    barrierColor: bgDeep.withValues(alpha: .6),
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KageMotion.slow,
    // On a computer the panel starts under the top bar, so the window
    // buttons stay where they always are.
    pageBuilder: (context, _, _) => Padding(
      padding: EdgeInsets.only(
        top: isDesktop ? DesktopTopBar.extent(context) : 0,
      ),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: SubPanelScope.width(context),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.horizontal(
              left: Radius.circular(KageRadius.sheet),
            ),
            border: Border.fromBorderSide(BorderSide(color: line)),
          ),
          // One surface from the top bar down, whatever the page sets.
          child: Theme(
            data: Theme.of(context).copyWith(
              scaffoldBackgroundColor: panel,
              canvasColor: panel,
              appBarTheme: Theme.of(context).appBarTheme
                  .copyWith(backgroundColor: panel),
            ),
            child: SubPanelScope(child: page),
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: KageMotion.enter,
        reverseCurve: KageMotion.exit,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(.12, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Marks a page shown in a sub-page panel, where the top bar end stays empty
/// on a computer: the window buttons belong to the window, not the panel.
class SubPanelScope extends InheritedWidget {
  const SubPanelScope({super.key, required super.child});
  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SubPanelScope>() != null;

  /// How wide a panel is in this window.
  static double width(BuildContext context) =>
      (MediaQuery.sizeOf(context).width * .35).clamp(432, 560);
  @override
  bool updateShouldNotify(SubPanelScope old) => false;
}

/// A show's synopsis: a few lines, with More to read the rest.
class Synopsis extends StatefulWidget {
  const Synopsis(this.text, {super.key, this.lines = 3, this.isTV = false});
  final String text;
  final int lines;
  final bool isTV;
  @override
  State<Synopsis> createState() => _SynopsisState();
}

class _SynopsisState extends State<Synopsis> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    if (widget.text.isEmpty) return const SizedBox.shrink();
    final style = uiStyle(context, size: 15, height: 1.5);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: widget.lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final long = painter.didExceedMaxLines;
        painter.dispose();
        final words = Text(
          widget.text,
          key: const Key('synopsis'),
          maxLines: open ? null : widget.lines,
          overflow: open ? null : TextOverflow.ellipsis,
          style: style,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // An AnimatedSize that takes no time fails as it folds.
            if (MediaQuery.disableAnimationsOf(context))
              words
            else
              AnimatedSize(
                duration: KageMotion.base,
                curve: KageMotion.enter,
                alignment: Alignment.topLeft,
                child: words,
              ),
            if (long)
              FrameOutdent(
                by: 4,
                child: FocusBox(
                  key: const Key('synopsis-more'),
                  isTV: widget.isTV,
                  radius: KageRadius.xs,
                  frameGap: 2,
                  onPressed: () => setState(() => open = !open),
                  // A 48 px touch target around the short word.
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 48,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: 1,
                      child: Text(
                        open ? tr('Less') : tr('More'),
                        style: uiStyle(
                          context,
                          size: 15,
                          weight: FontWeight.w600,
                          color: context.accentText,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The watched mark on episode art: a 済 stamp in gold, the same on every
/// screen.
class WatchedStamp extends StatelessWidget {
  const WatchedStamp({super.key, this.size = 26, this.label});
  final double size;

  /// What it says to a screen reader, where it marks something else as done.
  final String? label;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label ?? tr('Watched'),
    excludeSemantics: true,
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bgDeep.withValues(alpha: .85),
        borderRadius: const BorderRadius.all(Radius.circular(KageRadius.xs)),
        border: Border.all(color: sealGold, width: size * .05),
      ),
      child: Text(
        '済',
        style: TextStyle(
          fontFamily: 'NotoSerifJP',
          fontSize: size * .62,
          height: 1,
          color: sealGold,
          fontWeight: FontWeight.w900,
        ),
      ),
    ),
  );
}

/// A page over the one before. On a phone it comes in from the right and
/// leaves that way; on a wide screen, where a whole TV would have to move,
/// it only fades.
class OtakaseRoute<T> extends PageRouteBuilder<T> {
  OtakaseRoute({required WidgetBuilder builder})
    : super(
        pageBuilder: (context, a, b) => builder(context),
        transitionDuration: KageMotion.page,
        reverseTransitionDuration: KageMotion.pageBack,
      );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AppLayout.tvOf(context)
      ? _slide(context, animation, child)
      : BackSwipe(
          route: this,
          animation: animation,
          page: (child) => _slide(context, animation, child),
          child: child,
        );

  static Widget _slide(
    BuildContext context,
    Animation<double> a,
    Widget child,
  ) {
    final eased = a.drive(CurveTween(curve: KageMotion.enter));
    final still =
        AppLayout.tvOf(context) || MediaQuery.disableAnimationsOf(context);
    if (still) return FadeTransition(opacity: eased, child: child);
    // Solid halfway in, so two pages of text never mix for long.
    return FadeTransition(
      opacity: a.drive(
        CurveTween(curve: const Interval(0, .5, curve: KageMotion.enter)),
      ),
      child: SlideTransition(
        position: eased.drive(
          Tween(begin: KageMotion.pageSide, end: Offset.zero),
        ),
        child: child,
      ),
    );
  }
}

class PosterNavigation extends InheritedWidget {
  const PosterNavigation({
    super.key,
    required this.onOpen,
    required super.child,
  });
  final void Function(Anime, Object) onOpen;
  static void open(
    BuildContext context,
    Anime anime,
    Object tag,
    VoidCallback fallback,
  ) {
    final scope = context.getInheritedWidgetOfExactType<PosterNavigation>();
    if (scope == null) {
      fallback();
    } else {
      scope.onOpen(anime, tag);
    }
  }

  @override
  bool updateShouldNotify(PosterNavigation old) => old.onOpen != onOpen;
}

/// The width of a poster card and the grid that lays them out across [width].
(double, SliverGridDelegate) posterGrid(
  BuildContext context,
  double width, {
  required bool isTV,
}) {
  final gap = isDesktop ? 26.0 : 12.0;
  final columns =
      (width /
              (isDesktop
                  ? 226
                  : isTV
                  ? 180
                  : (MediaQuery.textScalerOf(context).scale(1) > 1.2
                        ? 150
                        : 116)))
          .floor()
          .clamp(2, 9);
  final card = (width - (columns - 1) * gap) / columns;
  return (
    card,
    SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      crossAxisSpacing: gap,
      mainAxisSpacing: isDesktop ? 26 : 14,
      mainAxisExtent:
          card * 1.5 + 108 * MediaQuery.textScalerOf(context).scale(1),
    ),
  );
}

class PosterCard extends StatefulWidget {
  const PosterCard({
    super.key,
    required this.anime,
    required this.onOpen,
    required this.isTV,
    this.width = 140,
    this.progress,
    this.name,
    this.caption,
    this.autofocus = false,
    this.onFocused,
    this.landscape = false,
    this.cropped = false,
    this.onMenu,
    this.rank,
    this.named = true,
    this.lined = true,
    this.scored = false,
  });
  final Anime anime;
  final VoidCallback onOpen;

  /// Whether its name stands under it, a second line under that, and its
  /// score on it.
  final bool named, lined, scored;

  /// Its place in a ranked row, drawn on the cover as a kanji numeral.
  final int? rank;

  /// More for this card: a long press, a right click, or the remote's
  /// Info or Menu key. Null when the card has nothing more.
  final VoidCallback? onMenu;
  final bool isTV, autofocus, landscape, cropped;
  final double width;
  final double? progress;

  /// Said in place of the title, where a shorter name is enough.
  final String? name;
  final String? caption;
  final VoidCallback? onFocused;
  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool focused = false;
  Timer? resting;
  void open() => PosterNavigation.open(
    context,
    widget.anime,
    'poster-${widget.key ?? widget.anime.key}',
    widget.onOpen,
  );

  /// A card the remote rests on is asked about, as one opened would be.
  void focusChanged(bool value) {
    setState(() => focused = value);
    resting?.cancel();
    if (value && widget.isTV) {
      resting = Timer(const Duration(milliseconds: 700), () {
        if (mounted && focused) {
          unawaited(Availability.active?.check(widget.anime));
        }
      });
    }
  }

  @override
  void dispose() {
    resting?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final known = Availability.active;
    if (known == null) return card(context, unplayable: false);
    return PickBuilder(
      listenable: known,
      pick: () => known.of(widget.anime) == Playable.no,
      builder: (context, no) => card(context, unplayable: no),
    );
  }

  Widget card(BuildContext context, {required bool unplayable}) {
    final a = widget.anime;
    final name = widget.name ?? a.title;
    final caption = unplayable
        ? (a.status == 'NOT_YET_RELEASED'
              ? tr('Not out yet')
              : tr('No source has this'))
        : widget.caption ??
              '${a.formatLabel}${a.year > 0 ? ' · ${a.year}' : ''}';
    return RevealArea(
      child: SizedBox(
        width: widget.width,
        // One node for screen readers: the art, title and caption are one
        // button, not three.
        child: Semantics(
          container: true,
          label: caption.isEmpty ? name : '$name\n$caption',
          button: true,
          // The card's own focus node sits under excludeSemantics, so say
          // here that the remote rests on it.
          focusable: true,
          focused: focused,
          onTap: open,
          onLongPress: widget.onMenu,
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              CardMenu(
                onMenu: widget.onMenu,
                child: FocusBox(
                  isTV: widget.isTV,
                  autofocus: widget.autofocus,
                  outsideFrame: true,
                  lift: true,
                  radius: KageRadius.poster,
                  onPressed: open,
                  onLongPress: widget.onMenu,
                  onFocused: widget.onFocused,
                  onFocusChanged: focusChanged,
                  child: LookLies(
                    deep: widget.landscape ? 11 : 9,
                    seed: a.id + a.title.length,
                    child: Hero(
                      tag: 'poster-${widget.key ?? a.key}',
                      child: AnimatedOpacity(
                        opacity: unplayable ? .38 : 1,
                        duration: KageMotion.base,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            KageRadius.poster,
                          ),
                          child: AspectRatio(
                            aspectRatio: widget.landscape
                                ? 16 / 9
                                : widget.cropped
                                ? (widget.isTV ? 143 / 194 : 132 / 184)
                                : 2 / 3,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (widget.landscape && a.banner.isEmpty)
                                  WideCoverArt(
                                    a.cover,
                                    width: widget.width,
                                    height: widget.width * 9 / 16,
                                  )
                                else
                                  CoverImage(
                                    widget.landscape ? a.banner : a.cover,
                                    width: widget.width,
                                    height: widget.width * 1.5,
                                  ),
                                if (widget.rank case final rank?
                                    when rank <= kanjiNumerals.length)
                                  _RankMark(rank, size: widget.width * .3),
                                if (widget.scored && a.score > 0)
                                  Positioned(
                                    top: 6,
                                    right: 6,
                                    child: ScoreTag(a.score),
                                  ),
                                if (widget.progress != null &&
                                    widget.progress! > 0)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: GoldBar(widget.progress!),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.named) const SizedBox(height: 7),
              if (widget.named)
                GestureDetector(
                  onTap: open,
                  child: Text(
                    name,
                    maxLines: widget.isTV || widget.landscape ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      size: 16,
                      weight: FontWeight.w500,
                      color: focused ? fgBright : fg,
                      height: 1.3,
                    ),
                  ),
                ),
              if (widget.named && widget.lined) const SizedBox(height: 5),
              if (widget.named && widget.lined)
                Text(
                  widget.landscape ? caption.toUpperCase() : caption,
                  maxLines:
                      widget.isTV ||
                          widget.landscape &&
                              MediaQuery.textScalerOf(context).scale(1) <= 1
                      ? 1
                      : 2,
                  overflow: TextOverflow.ellipsis,
                  style: widget.landscape
                      ? mono.copyWith(fontSize: 15, color: context.ink(muted))
                      : uiStyle(context, size: 15, color: muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What people gave a title, in the corner of its cover.
class ScoreTag extends StatelessWidget {
  const ScoreTag(this.score, {super.key});
  final double score;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: bgDeep.withValues(alpha: .85),
      borderRadius: BorderRadius.circular(KageRadius.tag),
    ),
    child: Text(
      score.toStringAsFixed(1),
      style: mono.copyWith(fontSize: 15, color: context.ink(sealGold)),
    ),
  );
}

const kanjiNumerals = '一二三四五六七八九十';

/// [n] in kanji, as 二十四, or nothing from a hundred on.
String kanjiNumber(int n) {
  if (n < 1 || n > 99) return '';
  final tens = n ~/ 10, ones = n % 10;
  return [
    if (tens > 1) kanjiNumerals[tens - 1],
    if (tens > 0) '十',
    if (ones > 0) kanjiNumerals[ones - 1],
  ].join();
}

class _RankMark extends StatelessWidget {
  const _RankMark(this.rank, {required this.size});
  final int rank;
  final double size;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.center,
        end: Alignment.bottomCenter,
        colors: [bgDeepClear, bgDeep90],
      ),
    ),
    child: Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: EdgeInsets.fromLTRB(size * .25, 0, 0, size * .15),
        child: KanjiMark(kanjiNumerals[rank - 1], size: size, color: fgBright),
      ),
    ),
  );
}

/// The card width that fills a row of [available] width exactly, with
/// [padding] at both ends and [gap] between cards no narrower than
/// [minWidth], so a desktop shelf never ends in empty space.
double fittedCardWidth(
  double available,
  double minWidth, {
  required double padding,
  required double gap,
}) {
  final room = available - padding * 2;
  final count = math.max(1, ((room + gap) / (minWidth + gap)).floor());
  return (room - gap * (count - 1)) / count;
}

class PosterRow extends StatefulWidget {
  const PosterRow({
    super.key,
    required this.title,
    required this.items,
    required this.isTV,
    required this.onOpen,
    this.progress,
    this.captions,
    this.trailing,
    this.landscape = false,
    this.onMenu,
    this.kanji,
    this.ranked = false,
  });
  final String title;

  /// Goes before the title; see [SectionLabel.kanji].
  final String? kanji;

  /// Numbers the covers in kanji, first to tenth.
  final bool ranked;
  final List<Anime> items;

  /// More for one card, such as removing it from Continue watching.
  final void Function(Anime)? onMenu;
  final bool isTV, landscape;
  final void Function(Anime) onOpen;
  final double? Function(Anime)? progress;
  final String? Function(Anime)? captions;
  final Widget? trailing;
  @override
  State<PosterRow> createState() => _PosterRowState();
}

class _PosterRowState extends State<PosterRow> {
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    if (isDesktop) {
      // Desktop rows size the cards so they fill the window edge to edge.
      return LayoutBuilder(
        builder: (context, box) => row(
          context,
          fittedCardWidth(
            box.maxWidth,
            widget.landscape ? 380 : 200,
            padding: widget.isTV ? 48 : 20,
            gap: widget.isTV ? 26 : 12,
          ),
        ),
      );
    }
    return row(
      context,
      widget.landscape
          ? (widget.isTV ? 340.0 : 218.0)
          : (widget.isTV ? 143.0 : 132.0),
    );
  }

  Widget row(BuildContext context, double width) {
    final artHeight = widget.landscape
        ? width * 9 / 16
        : isDesktop
        ? width * 194 / 143
        : (widget.isTV ? 194.0 : 184.0);
    final text = MediaQuery.textScalerOf(context).scale(1);
    // The caption under a wide card takes a second line once text is larger.
    final captions =
        text *
        (widget.landscape ? (text > 1 ? 70 : 48) : (widget.isTV ? 108 : 120));
    return Padding(
      key: ValueKey('section-${widget.title}'),
      padding: const EdgeInsets.only(top: 28, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.isTV ? 48 : 20),
            child: Row(
              children: [
                Expanded(
                  child: SectionLabel(widget.title, kanji: widget.kanji),
                ),
                ?widget.trailing,
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: artHeight + (widget.landscape ? 28 + captions : captions),
            child: RemoteFocusRow(
              isTV: widget.isTV,
              controller: scroll,
              itemCount: widget.items.length,
              itemWidth: width,
              spacing: widget.isTV ? 26 : 12,
              padding: widget.isTV ? 48 : 20,
              child: ListView.separated(
                controller: scroll,
                key: PageStorageKey('row-${widget.title}'),
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(
                  horizontal: widget.isTV ? 48 : 20,
                  vertical: 8,
                ),
                clipBehavior: Clip.none,
                itemCount: widget.items.length,
                findItemIndexCallback: (key) {
                  final index = widget.items.indexWhere(
                    (anime) => ValueKey('shelf-${anime.key}') == key,
                  );
                  return index < 0 ? null : index;
                },
                separatorBuilder: (_, i) =>
                    SizedBox(width: widget.isTV ? 26 : 12),
                itemBuilder: (_, i) => RemoteFocusItem(
                  key: ValueKey('shelf-${widget.items[i].key}'),
                  index: i,
                  child: _firstCover(
                    i,
                    PosterCard(
                      key: ValueKey('${widget.title}-${widget.items[i].key}'),
                      anime: widget.items[i],
                      onOpen: () => widget.onOpen(widget.items[i]),
                      isTV: widget.isTV,
                      width: width,
                      landscape: widget.landscape,
                      cropped: !widget.landscape,
                      progress: widget.progress?.call(widget.items[i]),
                      caption: widget.captions?.call(widget.items[i]),
                      rank: widget.ranked ? i + 1 : null,
                      onMenu: widget.onMenu == null
                          ? null
                          : () => widget.onMenu!(widget.items[i]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The tour of Home points at the first cover it finds.
  Widget _firstCover(int i, Widget card) => i > 0
      ? card
      : NoteSpot(
          widget.title == tr('Continue watching') ? 'continue' : 'covers',
          child: card,
        );
}

/// Opens [onMenu] from a right click, or the remote's Info or Menu key while
/// the card inside has focus.
class CardMenu extends StatelessWidget {
  const CardMenu({super.key, required this.onMenu, required this.child});
  final VoidCallback? onMenu;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final menu = onMenu;
    if (menu == null) return child;
    return Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event.logicalKey == LogicalKeyboardKey.info ||
            event.logicalKey == LogicalKeyboardKey.contextMenu) {
          if (event is KeyDownEvent) menu();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      // A right click means nothing to a screen reader, which would be told
      // of a second, nameless button here.
      child: GestureDetector(
        onSecondaryTap: menu,
        excludeFromSemantics: true,
        child: child,
      ),
    );
  }
}

/// What went wrong, with a way to try again. Without internet it says so, and
/// tries by itself when the connection is back.
class FailureView extends StatefulWidget {
  const FailureView({
    super.key,
    required this.message,
    required this.onRetry,
    this.isTV = false,
    this.connection,
  });
  final String message;
  final VoidCallback onRetry;
  final bool isTV;

  /// Another connection than the app's own, in tests.
  final Connection? connection;

  @override
  State<FailureView> createState() => _FailureViewState();
}

class _FailureViewState extends State<FailureView> {
  late final connection = widget.connection ?? Connection.instance;
  late bool offline = connection.offline;

  @override
  void initState() {
    super.initState();
    connection.addListener(changed);
  }

  @override
  void dispose() {
    connection.removeListener(changed);
    super.dispose();
  }

  void changed() {
    if (!mounted || offline == connection.offline) return;
    setState(() => offline = connection.offline);
    if (!offline) widget.onRetry();
  }

  @override
  Widget build(BuildContext context) => EmptyState(
    error: true,
    message: offline
        ? tr('No internet. This loads by itself when it is back.')
        : widget.message,
    action: AppButton(
      label: tr('Retry'),
      onPressed: widget.onRetry,
      isTV: widget.isTV,
    ),
  );
}

/// The days of the week, Monday first, each with its kanji.
List<(String, String)> get weekdays => [
  for (final (i, kanji) in '月火水木金土日'.split('').indexed) (kanji, dayName(i + 1)),
];

/// The one list row: Settings, More, Accounts, pickers. An optional icon,
/// a title with an optional line under it, then a value, a switch, a custom
/// trailing widget or a chevron. A chosen row gets the darker panel and a
/// 3 px Shu bar on its leading edge.
class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.value,
    this.trailing,
    this.onTap,
    this.toggle,
    this.selected = false,
    this.danger = false,
    this.external = false,
    this.divider = false,
    this.enabled = true,
    this.isTV = false,
    this.autofocus = false,
    this.focusNode,
    this.leading,
  });
  final String title;
  final String? subtitle, value;
  final IconData? icon;

  /// Replaces [icon], for avatars and seals.
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Shows a switch in this state; tapping the row flips it.
  final bool? toggle;
  final bool selected, danger, external, divider, enabled, isTV, autofocus;
  final FocusNode? focusNode;

  /// The room a phone has for a value beside the title.
  static const _valueWidth = 120.0;

  static bool _wide(BuildContext context, String value) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: uiStyle(context, size: 15)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final wide = painter.width > _valueWidth;
    painter.dispose();
    return wide;
  }

  @override
  Widget build(BuildContext context) {
    final live = enabled && (onTap != null || toggle != null);
    final hasValue = value != null && value!.isNotEmpty;
    // On a phone a long value, or one in large text, goes below: beside the
    // title it was cut and left the title a word wide.
    final stacked = hasValue && !isTV && _wide(context, value!);
    // A TV sits across the room; the computer shares TV layouts but is read
    // up close, so it keeps rows compact.
    final tall = isTV && !isDesktop;
    final ink = !enabled
        ? muted
        : danger
        ? KageColors.danger
        : selected
        ? fgBright
        : fg;
    return FocusBox(
      isTV: isTV,
      autofocus: autofocus,
      focusNode: focusNode,
      radius: KageRadius.md,
      onPressed: enabled ? onTap : null,
      button: live || !enabled,
      selected: selected ? true : null,
      toggled: toggle,
      child: Container(
        constraints: BoxConstraints(minHeight: tall ? 72 : (isTV ? 44 : 56)),
        padding: EdgeInsets.symmetric(
          horizontal: tall ? 20 : 16,
          vertical: tall ? 12 : 10,
        ),
        decoration: BoxDecoration(
          color: selected ? selectedPanel : Colors.transparent,
          borderRadius: divider ? null : BorderRadius.circular(KageRadius.md),
          border: selected
              ? Border(left: BorderSide(color: context.accent, width: 3))
              : divider
              ? Border(bottom: BorderSide(color: hairline))
              : null,
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              SizedBox(width: tall ? 16 : 14),
            ] else if (icon != null) ...[
              Icon(
                icon,
                size: tall ? 24 : 20,
                color: danger && enabled
                    ? KageColors.danger
                    : selected
                    ? fgBright
                    : muted,
              ),
              SizedBox(width: tall ? 16 : 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: uiStyle(
                      context,
                      color: ink,
                      weight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: uiStyle(context, size: 15, color: muted),
                    ),
                  ],
                  if (hasValue && stacked) ...[
                    const SizedBox(height: 2),
                    Text(value!, style: uiStyle(context, size: 15, color: fg)),
                  ],
                ],
              ),
            ),
            if (hasValue && !stacked) ...[
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isTV ? 320 : _valueWidth),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: uiStyle(context, size: 15, color: muted),
                ),
              ),
            ],
            if (toggle != null) ...[
              const SizedBox(width: 12),
              // The row is the switch: one node with its label, state
              // and tap for screen readers, not an empty focused one.
              ExcludeFocus(
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: SealSwitch(
                      value: toggle!,
                      enabled: enabled,
                      large: tall,
                    ),
                  ),
                ),
              ),
            ] else if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing!,
            ] else if (live) ...[
              const SizedBox(width: 8),
              Icon(
                external ? LucideIcons.arrowUpRight : LucideIcons.chevronRight,
                size: 18,
                color: muted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The Settings switch row on a page of text and fields: its words start where
/// the page's own do. On a TV its focus ring keeps to that edge instead.
class PageSwitch extends StatelessWidget {
  const PageSwitch({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    required this.isTV,
    this.autofocus = false,
  });
  final String title;
  final String? subtitle;
  final bool value, isTV, autofocus;

  /// Null while the switch cannot be changed.
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => FrameOutdent(
    by: isTV && !isDesktop ? 7 : 23,
    child: AppRow(
      title: title,
      subtitle: subtitle,
      toggle: value,
      enabled: onChanged != null,
      isTV: isTV,
      autofocus: autofocus,
      onTap: () => onChanged!(!value),
    ),
  );
}

/// The dot on an icon behind which something waits to be seen.
class WaitingDot extends StatelessWidget {
  const WaitingDot({
    super.key,
    required this.shown,
    this.color,
    required this.child,
  });
  final bool shown;
  final Color? color;
  final Widget child;
  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: shown,
    backgroundColor: color ?? context.accent,
    smallSize: 8,
    child: child,
  );
}

/// A book lying on its side, as in "Who's watching?": what it is on the band
/// at its spine, its title, and a thin line in its colour near the far edge.
class BookTile extends StatelessWidget {
  const BookTile({
    super.key,
    required this.band,
    required this.title,
    this.caption,
    this._captionColor,
    this.lines = 3,
    this._bandColor,
    this._edge,
    this.bandWidth = 64,
    this.height = 64,
    this.isTV = false,
    this.gold = false,
    this._color,
    this.trailing,
    this.children = const [],
  });

  /// Bound in molten gold with black words, in place of its colours.
  final bool gold;

  /// The front of the book.
  final Color? _color;
  Color get color => _color ?? panel;

  /// Shown in the middle of the band, or all of it for a picture as wide.
  final Widget band;
  final String title;
  final String? caption;
  final Color? _edge;
  Color get edge => _edge ?? lineStrong;
  final Color? _bandColor;
  Color get bandColor => _bandColor ?? panelRaised;
  final Color? _captionColor;
  Color get captionColor => _captionColor ?? muted;

  /// The most lines the caption takes; the title takes up to three of them.
  final int lines;

  /// The least it is tall; larger text and more words make a thicker book.
  final double bandWidth, height;
  final bool isTV;
  final Widget? trailing;

  /// More under the caption, such as buttons.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final book = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: bandWidth,
            child: ColoredBox(
              color: gold ? Colors.transparent : bandColor,
              child: Center(child: band),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isTV ? 20 : 14,
                vertical: isTV && lines > 1 ? 14 : 8,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: math.min(lines, 3),
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      size: 18,
                      weight: FontWeight.w700,
                      color: gold ? bgDeep : fgBright,
                      height: 1.25,
                    ),
                  ),
                  if (caption != null && caption!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      caption!,
                      maxLines: lines,
                      overflow: TextOverflow.ellipsis,
                      style: uiStyle(
                        context,
                        size: 15,
                        color: gold ? bgDeep : captionColor,
                        height: 1.3,
                      ),
                    ),
                  ],
                  ...children,
                ],
              ),
            ),
          ),
          if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(child: trailing),
            ),
          ColoredBox(
            color: gold ? bgDeep : edge,
            child: const SizedBox(width: 3),
          ),
          const SizedBox(width: 9),
        ],
      ),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      constraints: BoxConstraints(minHeight: height),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(KageRadius.spine),
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.spine),
      ),
      child: gold ? GoldCloth(child: book) : book,
    );
  }
}

/// The name over a group of rows.
class GroupHeading extends StatelessWidget {
  const GroupHeading(this.title, {super.key, this.padding});
  final String title;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding ?? const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Heading(
      child: Text(title, style: roleStyle(context, TextRole.heading)),
    ),
  );
}

class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    required this.onTap,
    this.autofocus = false,
    this.trailing,
    this.selected = false,
  });
  final Widget title;
  final VoidCallback? onTap;
  final bool autofocus;
  final Widget? trailing;

  /// The current choice: a raised row with a Shu check, as in the pickers.
  final bool selected;
  @override
  Widget build(BuildContext context) => FocusBox(
    autofocus: autofocus,
    onPressed: onTap,
    selected: selected,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: selected
          ? BoxDecoration(
              color: selectedPanel,
              borderRadius: BorderRadius.all(
                Radius.circular(KageRadius.button),
              ),
            )
          : null,
      child: Row(
        children: [
          Expanded(child: title),
          ?trailing,
          if (selected) const SealCheck(size: 20),
        ],
      ),
    ),
  );
}

/// Lets the viewer pick one of [values]. The same call looks right on each
/// screen: a bottom sheet on a phone, a side panel on a TV and a menu at the
/// pointer on a computer. A computer question that carries a [note] stays a
/// dialog, because a menu has no room to explain.
Future<String?> chooseValue(
  BuildContext context,
  String title,
  List<String> values, {
  String? selected,
  String? note,
}) {
  final tv = AppLayout.tvOf(context);
  if (isDesktop) {
    final anchor = note == null ? _pickerAnchor(context) : null;
    if (anchor != null) {
      return _chooseMenu(context, anchor, values, selected);
    }
    return _chooseDialog(context, title, values, selected, note);
  }
  if (tv) return _choosePanel(context, title, values, selected, note);
  return _chooseSheet(context, title, values, selected, note);
}

List<Widget> _pickerRows(
  BuildContext context,
  List<String> values,
  String? selected, {
  required bool tv,
}) => [
  for (final value in values)
    _PickerOption(
      label: value,
      selected: value == selected,
      tv: tv,
      autofocus: value == (values.contains(selected) ? selected : values.first),
      onTap: () => Navigator.pop(context, value),
    ),
];

/// One choice in a picker: a compact line, the current one on a raised tile
/// with a Shu check.
class _PickerOption extends StatelessWidget {
  const _PickerOption({
    required this.label,
    required this.selected,
    required this.tv,
    required this.autofocus,
    required this.onTap,
  });
  final String label;
  final bool selected, tv, autofocus;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => FocusBox(
    autofocus: autofocus,
    isTV: tv,
    radius: KageRadius.button,
    frameGap: 2,
    onPressed: onTap,
    selected: selected,
    child: Container(
      constraints: BoxConstraints(minHeight: tv ? 52 : 48),
      padding: const EdgeInsets.symmetric(horizontal: KageSpace.s3),
      decoration: BoxDecoration(
        color: selected ? selectedPanel : Colors.transparent,
        borderRadius: const BorderRadius.all(
          Radius.circular(KageRadius.button),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: uiStyle(
                context,
                color: selected ? fgBright : fg,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (selected) SealCheck(size: tv ? 24 : 20),
        ],
      ),
    ),
  );
}

/// Picker title, and an optional note under it.
Widget _pickerHeading(BuildContext context, String title, String? note) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(
        KageSpace.s3,
        0,
        KageSpace.s3,
        KageSpace.s2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(
            child: Text(
              title,
              maxLines: 3,
              style: roleStyle(
                context,
                TextRole.heading,
                color: fgBright,
                weight: FontWeight.w700,
              ),
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: KageSpace.s1),
              child: Text(note, style: uiStyle(context, color: muted)),
            ),
        ],
      ),
    );

/// The floating plate both pickers sit on: panel colour, hairline edge and
/// one soft shadow, like the phone nav bar.
Widget _pickerPlate({required Widget child, required EdgeInsets padding}) =>
    Container(
      padding: padding,
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.all(Radius.circular(KageRadius.sheet)),
        border: Border.fromBorderSide(BorderSide(color: line)),
        boxShadow: [
          BoxShadow(color: scrim, offset: Offset(0, 8), blurRadius: 24),
        ],
      ),
      child: child,
    );

Future<String?> _chooseSheet(
  BuildContext context,
  String title,
  List<String> values,
  String? selected,
  String? note,
) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  constraints: BoxConstraints(
    maxHeight: MediaQuery.sizeOf(context).height * .7,
  ),
  builder: (context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.only(bottom: KageSpace.s3),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: KageSpace.s3),
      child: _pickerPlate(
        padding: const EdgeInsets.fromLTRB(
          KageSpace.s2,
          KageSpace.s2,
          KageSpace.s2,
          KageSpace.s2,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: KageSpace.s3),
                decoration: BoxDecoration(
                  color: lineStrong,
                  borderRadius: BorderRadius.all(
                    Radius.circular(KageRadius.full),
                  ),
                ),
              ),
            ),
            _pickerHeading(context, title, note),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _pickerRows(context, values, selected, tv: false),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

Future<String?> _choosePanel(
  BuildContext context,
  String title,
  List<String> values,
  String? selected,
  String? note,
) => showGeneralDialog<String>(
  context: context,
  barrierDismissible: true,
  barrierLabel: title,
  barrierColor: shade40,
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : KageMotion.base,
  transitionBuilder: (context, animation, _, child) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: KageMotion.enter,
      reverseCurve: KageMotion.exit,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(.08, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  },
  // A compact plate at the right edge, as tall as its list: the page stays
  // in view beside it.
  pageBuilder: (context, _, _) => SafeArea(
    child: Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.all(KageSpace.s6),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 400,
            maxHeight: MediaQuery.sizeOf(context).height * .8,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: _pickerPlate(
              padding: const EdgeInsets.fromLTRB(
                KageSpace.s2,
                KageSpace.s4,
                KageSpace.s2,
                KageSpace.s2,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _pickerHeading(context, title, note),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _pickerRows(
                          context,
                          values,
                          selected,
                          tv: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// The control that opened a desktop picker: the focused one with the
/// keyboard, else the spot the mouse went down. Null when neither is known.
Rect? _pickerAnchor(BuildContext context) {
  final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
  if (overlay is! RenderBox) return null;
  if (DesktopInput.keyboard) {
    final box = FocusManager.instance.primaryFocus?.context?.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      final topLeft = overlay.globalToLocal(box.localToGlobal(Offset.zero));
      final bottomRight = overlay.globalToLocal(
        box.localToGlobal(box.size.bottomRight(Offset.zero)),
      );
      return Rect.fromPoints(topLeft, bottomRight);
    }
    return null;
  }
  final down = DesktopInput.lastPointerDown;
  if (down == null) return null;
  return overlay.globalToLocal(down) & Size.zero;
}

Future<String?> _chooseMenu(
  BuildContext context,
  Rect anchor,
  List<String> values,
  String? selected,
) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  return showMenu<String>(
    context: context,
    color: panel,
    position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
    constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
    items: [
      for (final value in values)
        PopupMenuItem(
          value: value,
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: value == selected
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: SealCheck(size: 18),
                      )
                    : null,
              ),
              Expanded(
                child: Text(
                  value,
                  style: uiStyle(
                    context,
                    color: value == selected ? fgBright : fg,
                    weight: value == selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

Future<String?> _chooseDialog(
  BuildContext context,
  String title,
  List<String> values,
  String? selected,
  String? note,
) => showDialog<String>(
  context: context,
  builder: (context) => AlertDialog(
    backgroundColor: panel,
    title: Text(title),
    content: ConstrainedBox(
      // Grows with the list so a short one never needs scrolling.
      constraints: const BoxConstraints(
        minWidth: 460,
        maxWidth: 460,
        maxHeight: 420,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(note, style: uiStyle(context, color: muted)),
              ),
            ..._pickerRows(
              context,
              values,
              selected,
              tv: AppLayout.tvOf(context),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
    ],
  ),
);

class TransportButton extends StatelessWidget {
  const TransportButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.text,
    this.primary = false,
    this.focusNode,
  });
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final String? text;
  final bool primary;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) {
    final tv = AppLayout.tvOf(context);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: FocusBox(
        onPressed: onPressed,
        semanticLabel: label,
        isTV: tv,
        focusNode: focusNode,
        radius: KageRadius.full,
        // Phones get smaller circles so the picture stays in view.
        child: Container(
          width: primary ? (tv ? 64 : 52) : (tv ? 56 : 44),
          height: primary ? (tv ? 64 : 52) : (tv ? 56 : 44),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: primary ? context.accent : panel.withValues(alpha: .85),
          ),
          child: Center(
            child: icon != null
                ? Icon(
                    icon,
                    color: primary ? bgDeep : fgBright,
                    size: primary ? (tv ? 30 : 24) : (tv ? 24 : 20),
                  )
                : Text(
                    text!,
                    style: mono.copyWith(
                      color: fgBright,
                      fontSize: AppLayout.tvOf(context) ? 20 : 15,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The window draws under a phone's camera cutout (see MainActivity). In
/// landscape the cutout sits on the left or right edge, so menus and pages
/// keep their content beside it while the background still fills the
/// screen. Players call [enter] and [leave] so video runs edge to edge; their
/// controls stay in their own safe area.
class FullBleed {
  static final screens = ValueNotifier<int>(0);

  static void enter() => _change(1);
  static void leave() => _change(-1);

  // Players start and stop while the tree builds or is locked, so the count
  // moves after the frame.
  static void _change(int by) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => screens.value += by)
      ..scheduleFrame();
  }
}

/// Keeps app content out of a side cutout unless a player is showing.
class CutoutInset extends StatelessWidget {
  const CutoutInset({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: FullBleed.screens,
    builder: (context, screens, _) => ColoredBox(
      color: bg,
      child: SafeArea(
        top: false,
        bottom: false,
        left: screens == 0,
        right: screens == 0,
        child: child,
      ),
    ),
  );
}

/// Part of a page that takes the remote's Back before the app does, like a
/// settings pane that hands focus back to its section in the sidebar.
class BackTo extends StatefulWidget {
  const BackTo({super.key, required this.onBack, required this.child});
  final VoidCallback onBack;
  final Widget child;

  static final _open = <_BackToState>{};

  /// Runs the Back of the innermost part holding focus. False when focus
  /// sits outside every such part.
  static bool handle() {
    for (final part in _open.toList().reversed) {
      if (part.node.hasFocus) {
        part.widget.onBack();
        return true;
      }
    }
    return false;
  }

  @override
  State<BackTo> createState() => _BackToState();
}

class _BackToState extends State<BackTo> {
  final node = FocusNode(debugLabel: 'Back to', skipTraversal: true);
  @override
  void initState() {
    super.initState();
    BackTo._open.add(this);
  }

  @override
  void dispose() {
    BackTo._open.remove(this);
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: node, canRequestFocus: false, child: widget.child);
}
