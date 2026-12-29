// What stands on the pages of the ruler's book.

import 'package:flutter/material.dart';

import '../data/blocks.dart';
import '../data/effects.dart';
import '../data/house.dart';
import '../data/ready_looks.dart';
import '../data/search.dart' show SearchHit;
import 'block_sample.dart';
import 'components.dart';
import 'home_blocks.dart' show EffectView;
import 'look_scenes.dart' show LookPage;
import 'ruler_book.dart';
import 'ruler_editor.dart';
import 'ruler_fields.dart';
import 'ruler_powers.dart';
import 'seal_controls.dart';
import '../words/words.dart';

/// What the pages need done around the book.
abstract interface class RulerHands {
  RulerEditor get edit;

  /// Every place on More by its title, in the app's own order.
  List<String> get places;
  void use(Power power, {AppLook? look});
  void send();
  void leave();

  /// Shows how the look comes in.
  void play();
  void burn(Block block);
}

/// The pages about what is opened, and what can be done with it.
({String title, List<BookLeaf> leaves, List<BookEnd> end}) bookOf(
  RulerHands hands,
) {
  final edit = hands.edit;
  switch (edit.opened!) {
    case OpenBlock(:final id):
      final block = edit.block(id)!;
      return (
        title: tr(block.what!.label),
        leaves: _blockLeaves(edit, block),
        end: [
          BookEnd(
            'move',
            LucideIcons.arrowUpDown,
            tr('Move'),
            () => edit.lift(id),
          ),
          BookEnd(
            'copy',
            LucideIcons.copy,
            tr('Copy'),
            () => edit.copyBlock(block),
          ),
          BookEnd('hide', LucideIcons.eyeOff, tr('Hide'), () {
            edit
              ..close()
              ..setBlock(block.copy(off: true));
          }),
          if (block.own)
            BookEnd(
              'burn',
              LucideIcons.flame,
              tr('Burn'),
              () => hands.burn(block),
              hot: true,
            ),
        ],
      );
    case OpenEffect(:final place):
      final effects = edit.recipe.effects, effect = effects[place];
      void put(Effect value, {bool slides = false}) => edit.setEffects([
        ...effects.take(place),
        value,
        ...effects.skip(place + 1),
      ], step: slides ? 'effect $place' : null);
      return (
        title: tr(effect.name),
        leaves: _effectLeaves(effect, put),
        end: [
          BookEnd('back', LucideIcons.arrowLeft, tr('Back'), edit.back),
          if (effects.length < LookRecipe.mostEffects)
            BookEnd('copy', LucideIcons.copy, tr('Copy'), () {
              edit
                ..setEffects([...effects, effect])
                ..open(OpenEffect(effects.length));
            }),
          BookEnd('burn', LucideIcons.flame, tr('Burn'), () {
            edit
              ..open(const OpenWhole(), leaf: RulerEditor.effectsLeaf)
              ..setEffects([...effects]..removeAt(place));
          }, hot: true),
        ],
      );
    case OpenNew(:final place):
      return (
        title: tr('New part'),
        leaves: [
          for (final (group, kanji) in const [
            (BlockGroup.shows, '棚'),
            (BlockGroup.time, '時'),
            (BlockGroup.ruler, '告'),
            (BlockGroup.person, '数'),
            (BlockGroup.decoration, '景'),
          ])
            BookLeaf(
              kanji,
              tr(group.label),
              (context) => [
                for (final MapEntry(:key, :value) in blockKinds.entries)
                  if (value.group == group)
                    _Kind(
                      key,
                      value,
                      edit.samples,
                      onPressed: () => edit.add(key, place),
                    ),
              ],
            ),
        ],
        end: const [],
      );
    case OpenWhole():
      return (
        title: '',
        leaves: _wholeLeaves(hands),
        end: [
          BookEnd(
            'order',
            LucideIcons.arrowUpDown,
            tr('Order'),
            () => edit.lift(''),
          ),
          BookEnd(
            'add',
            LucideIcons.plus,
            tr('Add'),
            () => edit.open(const OpenNew(0)),
          ),
          BookEnd('leave', LucideIcons.logOut, tr('Leave'), hands.leave),
          BookEnd(
            'send',
            LucideIcons.send,
            tr('Send'),
            edit.changed ? hands.send : null,
            strong: true,
          ),
        ],
      );
  }
}

/// The end of a page: what is done with the whole of it, side by side.
class BookEnds extends StatelessWidget {
  const BookEnds(this.ends, {super.key});
  final List<BookEnd> ends;
  @override
  Widget build(BuildContext context) => ends.isEmpty
      ? const SizedBox(height: KageSpace.s2)
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: KageSpace.s2),
          child: Row(
            spacing: 4,
            children: [
              for (final end in ends) Expanded(child: _plate(context, end)),
            ],
          ),
        );

  Widget _plate(BuildContext context, BookEnd end) {
    final off = end.onPressed == null, full = end.strong && !off;
    final ink = off
        ? muted.withValues(alpha: .6)
        : full
        ? plateInk(context, true)
        : end.hot
        ? context.accentText
        : fgBright;
    return FocusBox(
      key: Key('end-${end.name}'),
      radius: KageRadius.xs,
      frameGap: 1,
      onPressed: end.onPressed,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        decoration: full ? choicePlate(context, true) : actionPlate,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(end.icon, size: 20, color: ink),
            const SizedBox(height: 4),
            // Up to four share a phone's width, so the words grow only a bit.
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.15,
              child: Text(
                end.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: uiStyle(
                  context,
                  size: 13,
                  height: 1.2,
                  weight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// A part of Home.

const _space = {'pad', 'above', 'below', 'gap'};
const _who = {'screens', 'who', 'from', 'until'};

bool _means(Setting setting, Block block) => switch (setting.needs) {
  null => true,
  (final key, final Object value) => switch (value) {
    final bool on => block.on(key) == on,
    _ => block.choice(key) == value,
  },
};

List<BookLeaf> _blockLeaves(RulerEditor edit, Block block) {
  final kind = block.what!;
  Iterable<Setting> among(bool Function(Setting) test) => kind.all.where(
    (setting) =>
        setting is! ColorSetting && _means(setting, block) && test(setting),
  );
  void put(String key, Object? value, {bool slides = false}) => edit.setBlock(
    edit.block(block.id)!.put(key, value),
    step: slides ? '${block.id} $key' : null,
  );
  List<Widget> fields(Iterable<Setting> settings) => [
    for (final setting in settings)
      ?settingField(
        setting,
        block,
        tongues: edit.reign.tongues,
        find: edit.find,
        put: (value, {slides = false}) =>
            put(setting.key, value, slides: slides),
        effect: (setting) => EffectPick(
          block.effect(setting.key)?.name ?? '',
          onPick: (effect) => put(setting.key, effect.name),
        ),
      ),
  ];
  final inside = among(kind.settings.contains).toList();
  return [
    if (inside.isNotEmpty) BookLeaf('中', tr('Settings'), (_) => fields(inside)),
    BookLeaf(
      '姿',
      tr('Look'),
      (_) => fields(
        among(
          (setting) =>
              !kind.settings.contains(setting) &&
              !_space.contains(setting.key) &&
              !_who.contains(setting.key),
        ),
      ),
    ),
    BookLeaf(
      '色',
      tr('Colours'),
      (context) => [
        const SizedBox(height: KageSpace.s2),
        ColorsField([
          for (final setting in kind.all.whereType<ColorSetting>())
            (
              label: tr(setting.label),
              value: block.color(setting.key),
              usual: _usual(context, switch (setting.key) {
                'words' => 'text',
                'sheet' => 'card',
                final key => key,
              }),
              set: (color) => put(
                setting.key,
                color == null ? null : hexOf(color),
                slides: true,
              ),
            ),
        ]),
      ],
    ),
    BookLeaf(
      '間',
      tr('Spacing'),
      (_) => fields(among((setting) => _space.contains(setting.key))),
    ),
    BookLeaf(
      '誰',
      tr('Who sees it'),
      (_) => fields(among((setting) => _who.contains(setting.key))),
    ),
  ];
}

Color _usual(BuildContext context, String part) => switch (part) {
  'accent' => context.accent,
  'page' => bg,
  'card' => panel,
  'quiet' => muted,
  'gold' => sealGold,
  _ => fgBright,
};

/// A part that can be put in, as it will look on Home.
class _Kind extends StatelessWidget {
  const _Kind(this.name, this.kind, this.samples, {required this.onPressed});
  final String name;
  final BlockKind kind;
  final Samples? samples;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KageSpace.s3),
    child: FocusBox(
      key: Key('kind-$name'),
      semanticLabel: tr(kind.label),
      radius: KageRadius.md,
      frameGap: 1,
      onPressed: onPressed,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: panelRaised,
          borderRadius: BorderRadius.circular(KageRadius.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (samples case final samples?)
              ColoredBox(color: bg, child: BlockSample(name, samples)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    KanjiMark(kind.kanji, size: 22),
                    const SizedBox(width: KageSpace.s2),
                    Expanded(
                      child: Text(
                        tr(kind.label),
                        style: uiStyle(
                          context,
                          height: 1.2,
                          weight: FontWeight.w600,
                          color: fgBright,
                        ),
                      ),
                    ),
                    Icon(LucideIcons.plus, size: 20, color: sealGold),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// Effects.

/// A picture of something with its name under it.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.name,
    required this.child,
    required this.onPressed,
    this.on = false,
    this.height = 118,
  });
  final String name;
  final Widget child;
  final VoidCallback? onPressed;
  final bool on;
  final double height;
  static const width = 92.0;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: FocusBox(
      selected: on,
      radius: KageRadius.sm,
      frameGap: 1,
      onPressed: onPressed,
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            Container(
              width: width,
              height: height,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: bgDeep,
                borderRadius: BorderRadius.circular(KageRadius.sm),
              ),
              foregroundDecoration: on
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(KageRadius.sm),
                      border: Border.all(color: context.accent, width: 3),
                    )
                  : null,
              child: child,
            ),
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: uiStyle(
                context,
                size: 14,
                height: 1.2,
                weight: on ? FontWeight.w700 : FontWeight.w500,
                color: on ? fgBright : muted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Tiles beside each other, as high as they need with this text.
class _Strip extends StatelessWidget {
  const _Strip({required this.count, required this.builder, this.height = 118});
  final int count;
  final Widget Function(int i) builder;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height + 14 + MediaQuery.textScalerOf(context).scale(36),
    child: ListView.builder(
      scrollDirection: Axis.horizontal,
      itemCount: count,
      itemBuilder: (_, i) => builder(i),
    ),
  );
}

Widget _effectTile(
  Effect effect, {
  Key? key,
  bool on = false,
  required VoidCallback? onPressed,
}) => _Tile(
  key: key,
  name: tr(effect.name),
  on: on,
  onPressed: onPressed,
  child: Opacity(
    opacity: effect.off ? .35 : 1,
    child: EffectView(effect, burns: true, most: 14),
  ),
);

/// One of the ready ones.
class EffectPick extends StatelessWidget {
  const EffectPick(this.now, {super.key, required this.onPick, this.onNone});
  final String now;
  final ValueChanged<Effect> onPick;

  /// Takes it away, where there can be none.
  final VoidCallback? onNone;
  @override
  Widget build(BuildContext context) {
    final all = readyEffects.values.toList(), none = onNone == null ? 0 : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(tr('Effect')),
        _Strip(
          count: all.length + none,
          builder: (i) => i < none
              ? _Tile(
                  name: tr('Nothing'),
                  on: now.isEmpty,
                  onPressed: onNone,
                  child: const SizedBox.expand(),
                )
              : _effectTile(
                  all[i - none],
                  key: Key('pick-${all[i - none].name}'),
                  on: all[i - none].name == now,
                  onPressed: () => onPick(all[i - none]),
                ),
        ),
      ],
    );
  }
}

List<BookLeaf> _effectLeaves(
  Effect effect,
  void Function(Effect effect, {bool slides}) put,
) {
  final light = effect.light != null;
  NumberField number(
    String label,
    double value,
    double least,
    double most,
    Effect Function(double value) set, {
    double step = .1,
  }) => NumberField(
    key: ValueKey(label),
    label: label,
    value: value,
    least: least,
    most: most,
    step: step,
    onChanged: (value) => put(set(value), slides: true),
  );
  return [
    BookLeaf(
      '形',
      tr('Shape'),
      (_) => [
        if (light)
          ChoiceField(
            label: '',
            choices: trAll(lightNames),
            value: effect.light!,
            onChanged: (light) => put(effect.copy(light: light)),
          )
        else ...[
          ChoiceField(
            label: '',
            choices: trAll(shapeNames),
            value: effect.shape,
            onChanged: (shape) => put(effect.copy(shape: shape)),
          ),
          if (effect.shape == 'text')
            _Letters(
              effect.text,
              onChanged: (text) => put(effect.copy(text: text), slides: true),
            ),
        ],
      ],
    ),
    BookLeaf(
      '動',
      tr('Movement'),
      (_) => [
        if (!light)
          ChoiceField(
            label: tr('How it moves'),
            choices: trAll(motionNames),
            value: effect.motion,
            onChanged: (motion) => put(effect.copy(motion: motion)),
          ),
        number(tr('Speed'), effect.speed, 0, 6, (v) => effect.copy(speed: v)),
        if (!light) ...[
          number(tr('Wind'), effect.wind, -5, 5, (v) => effect.copy(wind: v)),
          number(tr('Sway'), effect.sway, 0, 5, (v) => effect.copy(sway: v)),
          number(tr('Turning'), effect.spin, 0, 6, (v) => effect.copy(spin: v)),
        ],
      ],
    ),
    BookLeaf(
      '色',
      tr('Colours'),
      (context) => [
        const SizedBox(height: KageSpace.s2),
        ColorsField([
          for (final (i, color) in effect.colors.indexed)
            (
              label: '${i + 1}',
              value: color,
              usual: color,
              // The last one stays.
              set: (color) => put(
                effect.copy(
                  colors: [
                    ...effect.colors.take(i),
                    if (color != null)
                      color
                    else if (effect.colors.length == 1)
                      effect.colors.single,
                    ...effect.colors.skip(i + 1),
                  ],
                ),
                slides: true,
              ),
            ),
        ], free: tr('Take it out')),
        if (effect.colors.length < Effect.mostColors)
          Align(
            alignment: Alignment.centerLeft,
            child: WordButton(
              tr('One more colour'),
              icon: LucideIcons.plus,
              onPressed: () => put(
                effect.copy(
                  colors: [
                    ...effect.colors,
                    effect.colors.lastOrNull ?? context.accent,
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
    BookLeaf(
      '量',
      tr('Amount'),
      (_) => [
        if (!light)
          number(
            tr('How many'),
            effect.n.toDouble(),
            1,
            200,
            (v) => effect.copy(n: v.round()),
            step: 1,
          ),
        number(tr('Size'), effect.size, 1, 70, (v) => effect.copy(size: v)),
        if (!light) ...[
          number(
            tr('Big and small ones'),
            effect.vary,
            0,
            1,
            (v) => effect.copy(vary: v),
            step: .05,
          ),
          number(
            tr('Glow'),
            effect.glow,
            0,
            1,
            (v) => effect.copy(glow: v),
            step: .05,
          ),
        ],
        number(
          tr('Strength'),
          effect.alpha,
          .05,
          1,
          (v) => effect.copy(alpha: v),
          step: .05,
        ),
        SwitchField(
          label: tr('In front of the page'),
          value: effect.front,
          onChanged: (front) => put(effect.copy(front: front)),
        ),
        SwitchField(
          label: tr('Shown'),
          value: !effect.off,
          onChanged: (on) => put(effect.copy(off: !on)),
        ),
      ],
    ),
  ];
}

class _Letters extends StatefulWidget {
  const _Letters(this.text, {required this.onChanged});
  final String text;
  final ValueChanged<String> onChanged;
  @override
  State<_Letters> createState() => _LettersState();
}

class _LettersState extends State<_Letters> {
  late final text = TextEditingController(text: widget.text);

  @override
  void didUpdateWidget(_Letters old) {
    super.didUpdateWidget(old);
    if (widget.text != text.text) text.text = widget.text;
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KageSpace.s3),
    child: FieldName(
      tr('Letters'),
      controller: text,
      child: RemoteTextInput(
        builder: (focus, resting) => TextField(
          focusNode: focus,
          readOnly: resting,
          controller: text,
          maxLength: 24,
          decoration: InputDecoration(
            labelText: tr('Letters'),
            counterText: '',
          ),
          onChanged: widget.onChanged,
        ),
      ),
    ),
  );
}

// Everything that is not one part.

const _categoryKanji = {
  'Nature': '花',
  'Weather': '雪',
  'Sky': '空',
  'Light': '光',
  'Fire and gold': '炎',
  'Festival': '祭',
  'Water': '水',
  'Living': '蝶',
  'Letters': '字',
  'Screen': '画',
  'Touch': '指',
};

List<BookLeaf> _wholeLeaves(RulerHands hands) {
  final edit = hands.edit, recipe = edit.recipe;
  final about = [
    BookLeaf('季', tr('Themes'), (context) => _themes(context, hands)),
    BookLeaf('花', tr('Effects'), (context) => _effects(context, edit)),
    BookLeaf(
      '色',
      tr('Colours'),
      (context) => [
        const SizedBox(height: KageSpace.s2),
        ColorsField([
          for (final MapEntry(key: part, value: label)
              in LookRecipe.colorParts.entries)
            (
              label: tr(label),
              value: recipe.colors[part],
              usual: _usual(context, part),
              set: (color) => edit.dress(
                recipe.copy(
                  colors: color == null
                      ? ({...recipe.colors}..remove(part))
                      : {...recipe.colors, part: color},
                ),
                step: 'color $part',
              ),
            ),
        ]),
        Align(
          alignment: Alignment.centerLeft,
          child: WordButton(
            tr('Surprise me'),
            key: const Key('surprise-colors'),
            icon: LucideIcons.dices,
            onPressed: edit.surprise,
          ),
        ),
      ],
    ),
    BookLeaf('景', tr('Behind the page'), (context) => _behind(context, edit)),
    BookLeaf('着', tr('How it comes'), (context) => _arrival(context, hands)),
    BookLeaf('他', tr('More page'), (context) => [_Places(hands)]),
    BookLeaf('隠', tr('Hidden parts'), (context) => _hidden(context, edit)),
    BookLeaf('時', tr('Back in time'), (context) => _time(context, hands)),
    BookLeaf(
      '力',
      tr('Powers'),
      (context) => [Powers(edit.reign, onUse: hands.use)],
    ),
  ];
  return [
    BookLeaf(
      '本',
      tr('Whole app'),
      (context) => [_Contents(about, onPick: (i) => edit.turn(i + 1))],
    ),
    ...about,
  ];
}

bool _worn(LookRecipe a, LookRecipe b) =>
    '${a.copy(name: '').toJson()}' == '${b.copy(name: '').toJson()}';

List<Widget> _themes(BuildContext context, RulerHands hands) {
  final edit = hands.edit, house = edit.house;
  const plain = LookRecipe(name: LookRecipe.everyday, back: Backdrop.plain);
  final every = [
    (tr('Plain'), plain),
    for (final look in readyLooks) (tr(look.name), look),
    for (final look in AppLook.all) (look.label, look.asRecipe),
  ];
  final dated = AppLook.within(house);
  final daily = edit.look == LookRecipe.everyday;
  final own = !daily && AppLook.all.every((look) => look.name != edit.look)
      ? house.look(edit.look)
      : null;
  return [
    FieldLabel(tr('Every day')),
    _Strip(
      height: 156,
      count: every.length,
      builder: (i) {
        final (name, look) = every[i];
        return _Tile(
          key: Key('every-$i'),
          name: name,
          height: 156,
          on: daily && _worn(look, edit.recipe),
          onPressed: () => edit.everyDay(look),
          child: LookPicture(AppLook.mixed(look)),
        );
      },
    ),
    if (!daily)
      Align(
        alignment: Alignment.centerLeft,
        child: WordButton(
          tr('Change the everyday one'),
          icon: LucideIcons.palette,
          onPressed: () => edit.wear(LookRecipe.everyday),
        ),
      ),
    FieldLabel(tr('On their days')),
    _Strip(
      height: 156,
      count: dated.length,
      builder: (i) => _Tile(
        key: Key('look-${dated[i].name}'),
        name: dated[i].label,
        height: 156,
        on: edit.look == dated[i].name,
        onPressed: () => edit.wear(dated[i].name),
        child: LookPicture(dated[i]),
      ),
    ),
    if (!daily)
      Wrap(
        spacing: 6,
        children: [
          WordButton(
            tr('Its days'),
            key: const Key('look-days'),
            icon: LucideIcons.calendarDays,
            onPressed: () =>
                hands.use(Power.theme, look: AppLook.from(house, edit.look)),
          ),
          if (house.look(edit.look) != null)
            WordButton(
              own == null ? tr('As it was at first') : tr('Burn'),
              icon: own == null ? LucideIcons.undo2 : LucideIcons.flame,
              color: context.accentText,
              onPressed: () => edit.dropLook(edit.look),
            ),
        ],
      ),
    if (own != null)
      WordsField(
        key: ValueKey('label ${own.name}'),
        label: tr('Name'),
        value: own.label,
        tongues: edit.reign.tongues,
        most: 30,
        onChanged: (label) =>
            edit.dress(edit.recipe.copy(label: label), step: 'label'),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: WordButton(
        tr('Keep what is on now as a theme'),
        key: const Key('keep-look'),
        icon: LucideIcons.bookmark,
        onPressed: () {
          final own = dated.length - AppLook.all.length + 1;
          edit.keepLook(tr('My theme {n}', {'n': own}));
        },
      ),
    ),
  ];
}

List<Widget> _effects(BuildContext context, RulerEditor edit) {
  final on = edit.recipe.effects, full = on.length >= LookRecipe.mostEffects;
  return [
    FieldLabel(on.isEmpty ? tr('None is on') : tr('On now')),
    if (on.isNotEmpty)
      _Strip(
        count: on.length,
        builder: (i) => _effectTile(
          on[i],
          key: Key('effect-$i'),
          onPressed: () => edit.open(OpenEffect(i)),
        ),
      ),
    if (full)
      Text(
        tr('No more than {n} at once.', {'n': LookRecipe.mostEffects}),
        style: uiStyle(context, size: 15, color: muted),
      ),
    for (final MapEntry(key: category, value: effects)
        in effectLibrary.entries) ...[
      Padding(
        padding: const EdgeInsets.only(top: KageSpace.s3, bottom: 6),
        child: Row(
          children: [
            KanjiMark(_categoryKanji[category] ?? '花', size: 20),
            const SizedBox(width: KageSpace.s2),
            Text(
              tr(category),
              style: uiStyle(context, weight: FontWeight.w700, color: fgBright),
            ),
          ],
        ),
      ),
      _Strip(
        count: effects.length,
        builder: (i) => _effectTile(
          effects[i],
          key: Key('ready-${effects[i].name}'),
          onPressed: full ? null : () => edit.setEffects([...on, effects[i]]),
        ),
      ),
    ],
  ];
}

List<Widget> _behind(BuildContext context, RulerEditor edit) {
  final recipe = edit.recipe;
  final sky = recipe.sky.isEmpty ? AppLook.mixed(recipe).sky : recipe.sky;
  ChoiceField looks(
    String label,
    String? value,
    LookRecipe Function(String? name) set,
  ) => ChoiceField(
    label: label,
    choices: {
      '': tr('Nothing'),
      for (final look in AppLook.all) look.name: look.label,
    },
    value: value ?? '',
    onChanged: (name) => edit.dress(set(name.isEmpty ? null : name)),
  );
  return [
    ChoiceField(
      label: '',
      choices: {
        Backdrop.town.name: tr('Town'),
        Backdrop.fade.name: tr('Colour fade'),
        Backdrop.plain.name: tr('One colour'),
        Backdrop.kanji.name: tr('Huge kanji'),
        Backdrop.picture.name: tr('Picture'),
      },
      value: recipe.back.name,
      onChanged: (back) =>
          edit.dress(recipe.copy(back: Backdrop.values.byName(back))),
    ),
    if (recipe.back != Backdrop.plain && recipe.back != Backdrop.picture) ...[
      FieldLabel(tr('Its colours, from the top')),
      ColorsField([
        for (final (i, color) in sky.indexed)
          (
            label: '${i + 1}',
            value: color,
            usual: color,
            set: (color) => edit.dress(
              recipe.copy(
                sky: [
                  ...sky.take(i),
                  if (color != null) color else if (sky.length <= 2) sky[i],
                  ...sky.skip(i + 1),
                ],
              ),
              step: 'sky $i',
            ),
          ),
      ], free: tr('Take it out')),
      if (sky.length < LookRecipe.mostSky)
        Align(
          alignment: Alignment.centerLeft,
          child: WordButton(
            tr('One more colour'),
            icon: LucideIcons.plus,
            onPressed: () => edit.dress(recipe.copy(sky: [...sky, sky.last])),
          ),
        ),
    ],
    if (recipe.back == Backdrop.kanji)
      WordsField(
        label: tr('Kanji'),
        value: Said({'en': recipe.kanji}),
        short: true,
        most: 2,
        tongues: edit.reign.tongues,
        onChanged: (said) =>
            edit.dress(recipe.copy(kanji: said.now), step: 'kanji'),
      ),
    if (recipe.back == Backdrop.town) ...[
      looks(
        tr('In the sky'),
        recipe.above,
        (name) => recipe.copy(above: () => name),
      ),
      looks(
        tr('Between the houses'),
        recipe.among,
        (name) => recipe.copy(among: () => name),
      ),
      looks(
        tr('In front of the houses'),
        recipe.before,
        (name) => recipe.copy(before: () => name),
      ),
      NumberField(
        label: tr('Snow on the roofs'),
        value: recipe.snow,
        least: 0,
        most: 1,
        step: .05,
        onChanged: (snow) => edit.dress(recipe.copy(snow: snow), step: 'snow'),
      ),
    ],
    if (recipe.back == Backdrop.picture) ...[
      TitlesField(
        label: tr('From a title'),
        value: const [],
        find: edit.find,
        onChanged: (_) {},
        onPick: (SearchHit hit, picture) =>
            edit.dress(recipe.copy(picture: picture)),
      ),
      NumberField(
        label: tr('Darker'),
        value: recipe.dim,
        least: 0,
        most: 1,
        step: .05,
        onChanged: (dim) => edit.dress(recipe.copy(dim: dim), step: 'dim'),
      ),
    ],
    looks(
      tr('Lies on the cards'),
      recipe.lies,
      (name) => recipe.copy(lies: () => name),
    ),
  ];
}

List<Widget> _arrival(BuildContext context, RulerHands hands) {
  final edit = hands.edit, recipe = edit.recipe;
  final look = AppLook.mixed(recipe);
  return [
    ChoiceField(
      label: '',
      choices: {
        Change.kanji.name: tr('Through the kanji'),
        Change.none.name: tr('Quietly'),
      },
      value: recipe.change.name,
      onChanged: (change) =>
          edit.dress(recipe.copy(change: Change.values.byName(change))),
    ),
    if (recipe.change == Change.kanji) ...[
      WordsField(
        key: ValueKey('kanji ${recipe.name}'),
        label: tr('Kanji'),
        value: Said({'en': look.kanji}),
        short: true,
        most: 2,
        tongues: edit.reign.tongues,
        onChanged: (said) =>
            edit.dress(recipe.copy(kanji: said.now), step: 'kanji'),
      ),
      WordsField(
        key: ValueKey('words ${recipe.name}'),
        label: tr('Words under it'),
        value: recipe.words,
        most: 80,
        tongues: edit.reign.tongues,
        onChanged: (words) =>
            edit.dress(recipe.copy(words: words), step: 'words'),
      ),
      NumberField(
        label: tr('Seconds'),
        value: recipe.seconds,
        least: 2,
        most: 10,
        step: .1,
        onChanged: (seconds) =>
            edit.dress(recipe.copy(seconds: seconds), step: 'seconds'),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: WordButton(
          tr('Play it'),
          key: const Key('play-look'),
          icon: LucideIcons.play,
          onPressed: hands.play,
        ),
      ),
    ],
  ];
}

List<Widget> _hidden(BuildContext context, RulerEditor edit) {
  final hidden = edit.blocks.where((block) => block.off && block.what != null);
  return [
    if (hidden.isEmpty)
      Padding(
        padding: const EdgeInsets.only(top: KageSpace.s3),
        child: Text(
          tr('Every part of Home is shown.'),
          style: uiStyle(context, color: muted),
        ),
      ),
    for (final block in hidden)
      _Row(
        kanji: block.what!.kanji,
        title: tr(block.what!.label),
        child: WordButton(
          tr('Bring back'),
          key: Key('back-${block.id}'),
          icon: LucideIcons.eye,
          onPressed: () => edit.setBlock(block.copy(off: false)),
        ),
      ),
  ];
}

class _Row extends StatelessWidget {
  const _Row({required this.kanji, required this.title, required this.child});
  final String kanji, title;
  final Widget child;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 52),
    child: Row(
      children: [
        if (kanji.isNotEmpty) ...[
          SizedBox(width: 34, child: KanjiMark(kanji, size: 22)),
          const SizedBox(width: KageSpace.s2),
        ],
        Expanded(
          child: Text(
            title,
            style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
          ),
        ),
        const SizedBox(width: KageSpace.s2),
        child,
      ],
    ),
  );
}

List<Widget> _time(BuildContext context, RulerHands hands) {
  final edit = hands.edit;
  return [
    Wrap(
      spacing: 6,
      children: [
        WordButton(
          tr('Undo'),
          key: const Key('time-undo'),
          icon: LucideIcons.undo2,
          onPressed: edit.canUndo ? edit.undo : null,
        ),
        WordButton(
          tr('Redo'),
          icon: LucideIcons.redo2,
          onPressed: edit.canRedo ? edit.redo : null,
        ),
      ],
    ),
    _Row(
      kanji: '',
      title: tr('As everybody has it now'),
      child: WordButton(
        tr('Take it'),
        key: const Key('time-now'),
        icon: LucideIcons.check,
        onPressed: edit.changed ? () => edit.change(edit.everybody) : null,
      ),
    ),
    for (final (at, house) in edit.before)
      _Row(
        kanji: '',
        title: tr('Until {time}', {'time': momentLabel(at)}),
        child: WordButton(
          tr('Take it'),
          icon: LucideIcons.check,
          onPressed: () => edit.change(house),
        ),
      ),
    _Row(
      kanji: '',
      title: tr('As the app came'),
      child: WordButton(
        tr('Take it'),
        icon: LucideIcons.check,
        onPressed: () => edit.change(
          House(
            looks: [
              for (final look in edit.house.looks)
                if (look.name != LookRecipe.everyday) look,
            ],
          ),
        ),
      ),
    ),
  ];
}

/// Every page of the book by its kanji and name, two beside each other where
/// their names have room.
class _Contents extends StatelessWidget {
  const _Contents(this.leaves, {required this.onPick});
  final List<BookLeaf> leaves;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final beside = box.maxWidth >= MediaQuery.textScalerOf(context).scale(290)
          ? 2
          : 1;
      return Column(
        children: [
          for (var row = 0; row < leaves.length; row += beside)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    for (var i = row; i < row + beside; i++)
                      Expanded(
                        child: i < leaves.length
                            ? _entry(context, i)
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _entry(BuildContext context, int i) => FocusBox(
    key: Key('contents-${leaves[i].kanji}'),
    radius: KageRadius.sm,
    frameGap: 1,
    onPressed: () => onPick(i),
    child: Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: panelRaised,
        borderRadius: BorderRadius.circular(KageRadius.sm),
      ),
      child: Row(
        children: [
          KanjiMark(leaves[i].kanji, size: 26, color: context.accentText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              leaves[i].label,
              style: uiStyle(
                context,
                height: 1.2,
                weight: FontWeight.w600,
                color: fgBright,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The More page: held rows move, and a switch hides one.
class _Places extends StatelessWidget {
  const _Places(this.hands);
  final RulerHands hands;
  @override
  Widget build(BuildContext context) {
    final edit = hands.edit, house = edit.house;
    final all = House.ordered(hands.places, house.menu);
    return ReorderableListView.builder(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      proxyDecorator: (child, _, _) =>
          Material(color: selectedPanel, child: child),
      itemCount: all.length,
      onReorderItem: (from, to) => edit.change(
        house.copy(
          menu: [...all]
            ..removeAt(from)
            ..insert(to, all[from]),
        ),
      ),
      itemBuilder: (context, i) {
        final title = all[i], shown = !house.hidden.contains(title);
        final fixed = fixedDestinations.contains(title);
        return ReorderableDelayedDragStartListener(
          key: ValueKey(title),
          index: i,
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: i,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 14, 12, 14),
                  child: Icon(LucideIcons.gripVertical, size: 22, color: muted),
                ),
              ),
              Expanded(
                child: FocusBox(
                  toggled: fixed ? null : shown,
                  radius: KageRadius.xs,
                  frameGap: 1,
                  onPressed: fixed
                      ? null
                      : () => edit.change(
                          house.copy(
                            hidden: shown
                                ? {...house.hidden, title}
                                : ({...house.hidden}..remove(title)),
                          ),
                        ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 50),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(title),
                            style: uiStyle(
                              context,
                              weight: FontWeight.w600,
                              color: shown || fixed ? fgBright : muted,
                            ),
                          ),
                        ),
                        if (!fixed) SealSwitch(value: shown),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A small page of the app in [look].
class LookPicture extends StatelessWidget {
  const LookPicture(this.look, {super.key});
  final AppLook look;
  @override
  Widget build(BuildContext context) {
    final effect = look.recipe?.effects.where((e) => !e.off).firstOrNull;
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _SmallPage(look)),
          if (effect != null) EffectView(effect, burns: true, most: 10),
          Positioned(
            right: 5,
            bottom: 2,
            child: KanjiMark(look.kanji, size: 30, color: look.accent),
          ),
        ],
      ),
    );
  }
}

class _SmallPage extends CustomPainter {
  const _SmallPage(this.look);
  final AppLook look;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn as large as a phone, so that nothing in it is too thick.
    const page = Size(412, 700);
    final palette = AppLook.paletteOf(look.recipe);
    canvas
      ..save()
      ..scale(size.width / page.width);
    final box = Offset.zero & Size(page.width, size.height / size.width * 412);
    final sky = look.sky.length == 1
        ? [look.sky.first, look.sky.first]
        : look.sky;
    canvas.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: sky,
        ).createShader(box),
    );
    look.scene?.back(
      canvas,
      LookPage(box.size, wide: false, header: 72, cards: const []),
    );
    void bar(Rect bar, Color color) => canvas.drawRRect(
      RRect.fromRectXY(bar, KageRadius.md, KageRadius.md),
      Paint()..color = color,
    );
    bar(const Rect.fromLTWH(24, 40, 150, 22), palette.fgBright);
    bar(const Rect.fromLTWH(24, 330, 110, 18), look.accent);
    for (final x in const [24.0, 156.0, 288.0]) {
      bar(Rect.fromLTWH(x, 366, 116, 164), palette.panel);
    }
    bar(const Rect.fromLTWH(24, 556, 170, 16), palette.muted);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SmallPage old) => old.look != look;
}
