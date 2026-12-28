// The ruler's editor: while it is on, the app itself is what they change. A
// press on a part of Home opens its book, a hold lifts it to another place,
// and only this app has any of it until the page is sent to everybody.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show HSVColor;
import 'package:flutter/widgets.dart' show Offset;

import '../core.dart' show errorMessage;
import '../data/app_log.dart';
import '../data/blocks.dart';
import '../data/effects.dart';
import '../data/house.dart';
import '../data/world.dart';
import 'block_sample.dart' show Samples;
import 'looks.dart';
import 'ruler_parts.dart';
import 'summon_side.dart' show TitleFinder;

/// What the book is about.
sealed class Opened {
  const Opened();
}

/// A part of Home, by its id.
class OpenBlock extends Opened {
  const OpenBlock(this.id);
  final String id;
}

/// Everything that is not one part.
class OpenWhole extends Opened {
  const OpenWhole();
}

/// One of the effects of the look that is changed.
class OpenEffect extends Opened {
  const OpenEffect(this.place);
  final int place;
}

/// The parts that can be put in before the one at [place].
class OpenNew extends Opened {
  const OpenNew(this.place);
  final int place;
}

class RulerEditor extends ChangeNotifier {
  RulerEditor(this.world, {required this.find});
  final World world;
  final TitleFinder find;

  /// Whether the ruler is in it. Their own message waits for them outside.
  static bool taken = false;

  static const _key = 'World.draft';

  Reign? _reign;
  Reign get reign => _reign!;
  bool get on => _reign != null;

  /// While a look with its days is tried, the page is as everybody would see
  /// it.
  bool _resting = false;
  bool get resting => _resting;
  set resting(bool value) {
    _resting = value;
    notifyListeners();
  }

  bool get editing => on && !_resting && !sending;

  /// What every app has, and what they had before.
  House everybody = House.plain;
  List<(int, House)> before = const [];

  House get house => world.house;
  bool get changed => !_same(house, everybody);
  static bool _same(House a, House b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  final _past = <House>[], _undone = <House>[];
  bool get canUndo => _past.isNotEmpty;
  bool get canRedo => _undone.isNotEmpty;
  Object? _step;
  DateTime _stepped = DateTime(0);
  Timer? _keeping;

  /// Where on the page the gold cracks start.
  Offset? from;

  void enter(Throne throne, {Offset? from}) {
    if (on) return;
    taken = true;
    this.from = from;
    _reign = Reign(throne, live: world);
    everybody = world.house;
    before = const [];
    _past.clear();
    _undone.clear();
    final kept = _kept;
    look = world.lookOn?.name ?? LookRecipe.everyday;
    world.draft = kept ?? everybody;
    world.trying = look;
    notifyListeners();
    unawaited(_learn(fresh: kept == null));
  }

  /// What was not sent the last time.
  House? get _kept {
    try {
      return House.read(jsonDecode(world.preferences.getString(_key) ?? ''));
    } on FormatException {
      return null;
    }
  }

  Future<void> _learn({required bool fresh}) async {
    final reign = _reign!;
    try {
      final known = await reign.throne.arrangement();
      if (_reign != reign) return;
      final untouched = fresh && !changed && _past.isEmpty;
      everybody = known.house;
      before = known.before;
      if (untouched) world.draft = everybody;
      notifyListeners();
    } catch (caught) {
      logCaught('editor', caught);
    }
  }

  House? _ahead;

  /// Shows the page as everybody had it, with [older], until [catchUp].
  void lookBack(House older) {
    _ahead = house;
    world
      ..trying = null
      ..draft = older;
  }

  void catchUp() {
    if (_ahead case final ahead?) world.draft = ahead;
    _ahead = null;
  }

  /// Out again. What was not sent waits for the next time.
  void leave() {
    if (!on) return;
    catchUp();
    _keep();
    close();
    taken = false;
    _reign!.dispose();
    _reign = null;
    _resting = false;
    sending = false;
    world
      ..trying = null
      ..draft = null;
    notifyListeners();
  }

  void _keep() {
    _keeping?.cancel();
    unawaited(
      changed
          ? world.preferences.setString(_key, jsonEncode(house.toJson()))
          : world.preferences.remove(_key),
    );
  }

  void _set(House house) {
    world.draft = house;
    _keeping?.cancel();
    _keeping = Timer(const Duration(milliseconds: 500), _keep);
    notifyListeners();
  }

  /// Changes the page. Changes of one [step] right after each other, like
  /// those of a slider, are undone together.
  void change(House house, {Object? step}) {
    final now = DateTime.now();
    if (step == null ||
        step != _step ||
        now.difference(_stepped) > const Duration(milliseconds: 900)) {
      _past.add(this.house);
      if (_past.length > 80) _past.removeAt(0);
    }
    _step = step;
    _stepped = now;
    _undone.clear();
    _set(house);
  }

  void undo() => _back(_past, _undone);
  void redo() => _back(_undone, _past);
  void _back(List<House> to, List<House> other) {
    if (to.isEmpty) return;
    other.add(house);
    _step = null;
    _set(to.removeLast());
    _check();
  }

  /// Closes the book of something that is gone.
  void _check() {
    final gone = switch (opened) {
      OpenBlock(:final id) => blocks.every((block) => block.id != id),
      OpenEffect(:final place) => place >= recipe.effects.length,
      _ => false,
    };
    if (gone) close();
  }

  // The book.

  /// What Home lends to the parts that can be put in.
  Samples? samples;

  /// The pages about effects and about the More page in the book of the whole
  /// app. Its first one leads to all of them.
  static const effectsLeaf = 2, moreLeaf = 6;

  Opened? opened;
  int leaf = 0;

  /// Goes up when the same book is to be shown anew.
  void open(Opened what, {int leaf = 0}) {
    opened = what;
    this.leaf = leaf;
    notifyListeners();
  }

  void turn(int leaf) {
    this.leaf = leaf;
    notifyListeners();
  }

  void close() {
    opened = null;
    notifyListeners();
  }

  /// One step back out, or false when there is none left.
  bool back() {
    if (lifted != null) {
      put(null);
    } else if (opened is OpenEffect) {
      open(const OpenWhole(), leaf: effectsLeaf);
    } else if (opened is OpenWhole && leaf > 0) {
      turn(0);
    } else if (opened != null) {
      close();
    } else {
      return false;
    }
    return true;
  }

  // The parts of Home.

  List<Block> get blocks => house.blocks;
  Block? block(String id) =>
      blocks.where((block) => block.id == id).firstOrNull;

  void setBlock(Block block, {Object? step}) => change(
    house.copy(
      home: [
        for (final each in blocks)
          if (each.id == block.id) block else each,
      ],
    ),
    step: step,
  );

  void order(List<String> ids) => change(
    house.copy(
      home: [
        for (final id in House.ordered([for (final b in blocks) b.id], ids))
          block(id)!,
      ],
    ),
  );

  /// Moves a part by one place among those that are seen.
  void shift(String id, int by) {
    final seen = [
      for (final block in blocks)
        if (!block.off) block.id,
    ];
    final at = seen.indexOf(id), to = at + by;
    if (at < 0 || to < 0 || to >= seen.length) return;
    order(
      seen
        ..removeAt(at)
        ..insert(to, id),
    );
  }

  static String _new(String kind) =>
      '$kind-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  void add(String kind, int place) {
    final block = Block(kind, id: _new(kind)), all = [...blocks];
    change(house.copy(home: all..insert(math.min(place, all.length), block)));
    open(OpenBlock(block.id));
  }

  void copyBlock(Block block) {
    final all = [...blocks];
    final copy = Block(
      block.kind,
      id: _new(block.kind),
      options: block.options,
    );
    change(
      house.copy(
        home: all..insert(all.indexWhere((b) => b.id == block.id) + 1, copy),
      ),
    );
    open(OpenBlock(copy.id));
  }

  /// Takes a part away: one the app has by itself is only hidden.
  void burn(Block block) {
    close();
    if (!block.own) return setBlock(block.copy(off: true));
    change(
      house.copy(
        home: [
          for (final each in blocks)
            if (each.id != block.id) each,
        ],
      ),
    );
  }

  // Lifting a part to another place.

  /// The part that is held, or an empty text while nothing is held yet and
  /// all of them lie there to be put in order.
  String? lifted;

  /// Where the finger is, from the top left of the screen.
  final finger = ValueNotifier<Offset?>(null);

  void lift(String id, [Offset? at]) {
    opened = null;
    lifted = id;
    finger.value = at;
    notifyListeners();
  }

  /// Lays them down again, in the order of [ids] unless it is null.
  void put(List<String>? ids) {
    lifted = null;
    finger.value = null;
    if (ids != null) order(ids);
    notifyListeners();
  }

  // The look.

  /// The name of the one that is changed.
  String look = LookRecipe.everyday;

  LookRecipe get recipe =>
      AppLook.from(house, look)?.asRecipe ??
      const LookRecipe(name: LookRecipe.everyday, back: Backdrop.plain);

  void dress(LookRecipe recipe, {Object? step}) =>
      change(house.dressed(recipe), step: step);

  /// Goes on with the look [name].
  void wear(String name) {
    look = name;
    world.trying = name;
    notifyListeners();
  }

  /// Puts [recipe] on every day, as a copy.
  void everyDay(LookRecipe recipe) {
    wear(LookRecipe.everyday);
    dress(recipe.copy(name: LookRecipe.everyday));
  }

  /// Keeps the look that is on as a new one.
  void keepLook(String label) {
    final chance = math.Random();
    final name =
        'own${String.fromCharCodes([for (var i = 0; i < 10; i++) 97 + chance.nextInt(26)])}';
    dress(recipe.copy(name: name, label: Said.own(label)));
  }

  void dropLook(String name) {
    if (look == name) wear(LookRecipe.everyday);
    change(
      house.copy(
        looks: [
          for (final look in house.looks)
            if (look.name != name) look,
        ],
      ),
    );
  }

  void setEffects(List<Effect> effects, {Object? step}) =>
      dress(recipe.copy(effects: effects), step: step);

  /// Colours that go together, by chance.
  void surprise() {
    final chance = math.Random();
    final hue = chance.nextDouble() * 360, page = (hue + 200) % 360;
    Color mix(double hue, double full, double light) =>
        HSVColor.fromAHSV(1, hue % 360, full, light).toColor();
    dress(
      recipe.copy(
        colors: {
          'accent': mix(hue, .65, .97),
          'page': mix(page, .5, .06),
          'card': mix(page, .45, .13),
          'quiet': mix(page, .18, .7),
          'gold': mix(hue + 40, .6, .92),
        },
        sky: [
          for (final (i, light) in const [.06, .15, .32, .55].indexed)
            mix(page + 15 - i * 22, .7, light),
        ],
      ),
    );
  }

  // Sending it.

  /// How far the page is pulled down, and from where letting go sends it.
  final pull = ValueNotifier(0.0);
  static const enough = 230.0;

  bool sending = false;
  void sends(bool value) {
    sending = value;
    notifyListeners();
  }

  /// Everything the ruler wrote themselves that other languages lack.
  Iterable<String> get _unsaid sync* {
    String? own(Said said) => said.missing.isEmpty ? null : said.now;
    for (final block in house.home) {
      for (final setting in block.what?.all ?? const <Setting>[]) {
        if (setting is WordsSetting && !setting.short) {
          if (own(block.said(setting.key)) case final text?
              when text.isNotEmpty) {
            yield text;
          }
        }
      }
    }
    for (final look in house.looks) {
      for (final said in [look.label, look.words]) {
        if (own(said) case final text? when text.isNotEmpty) yield text;
      }
    }
  }

  /// Puts in the languages that are missing. False when some still are.
  Future<bool> _translate() async {
    final texts = _unsaid.toSet();
    if (texts.isEmpty) return true;
    final tongues = reign.tongues;
    final all = await tongues.learn(texts);
    Said whole(Said said) => said.missing.isEmpty || said.empty
        ? said
        : Said({...tongues.of(said.now).by, ...said.by});
    world.draft = house.copy(
      home: [
        for (final block in house.home)
          block.copy(
            options: {
              ...block.options,
              for (final setting in block.what?.all ?? const <Setting>[])
                if (setting is WordsSetting &&
                    !setting.short &&
                    block.options.containsKey(setting.key))
                  setting.key: whole(block.said(setting.key)).toJson(),
            },
          ),
      ],
      looks: [
        for (final look in house.looks)
          look.copy(label: whole(look.label), words: whole(look.words)),
      ],
    );
    return all;
  }

  /// Gives the page to everybody. Null when it went well, or what went wrong.
  Future<({String? failure, bool translated})> send() async {
    final translated = await _translate();
    final house = this.house;
    try {
      await reign.throne.arrange(house);
    } catch (caught) {
      return (failure: errorMessage(caught), translated: translated);
    }
    world.arranged(house);
    before = [(DateTime.now().millisecondsSinceEpoch, everybody), ...before];
    everybody = house;
    _keep();
    notifyListeners();
    return (failure: null, translated: translated);
  }

  /// Gives everybody [older] again, also once the editor is left. Null when it
  /// went well, or what went wrong.
  Future<String?> takeBack(Throne throne, House older) async {
    try {
      await throne.arrange(older);
    } catch (caught) {
      return errorMessage(caught);
    }
    world.arranged(older);
    if (on) {
      before = [(DateTime.now().millisecondsSinceEpoch, everybody), ...before];
      everybody = older;
      change(older);
    }
    return null;
  }

  @override
  void dispose() {
    _keeping?.cancel();
    if (on) taken = false;
    _reign?.dispose();
    finger.dispose();
    pull.dispose();
    super.dispose();
  }
}
