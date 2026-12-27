import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/account.dart';
import '../data/movies.dart';
import '../data/profiles.dart';
import '../data/store.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import '../words/words.dart';
import 'components.dart';
import 'cover_wall.dart';
import 'first_start_language.dart';
import 'first_start_questions.dart';
import 'first_start_sign_in.dart';
import 'profile_books.dart';
import 'taste.dart';
import 'tour.dart';

/// What a new profile is asked, in this order. The place it stopped at is
/// saved, so an app closed halfway carries on there.
enum SetupStep { language, signIn, who, taste, lists, habits, done }

/// The first start of the app, and the same questions for every profile added
/// later. Shown in the place of the app until they are through.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  ProfileManager get manager => widget.services.profiles!;
  AppStore get store => widget.services.store;
  late final String id = widget.services.profileId;

  /// Someone else already has a profile here, so this is not the app's first
  /// start.
  late final bool adding = manager.profiles.length > 1;
  late SetupStep step =
      SetupStep.values[(manager.setupStep(id) ?? 0).clamp(
        0,
        SetupStep.values.length - 1,
      )];
  late final answers = SetupAnswers(manager.profile(id), store);

  /// The control a step starts on with a remote or a keyboard.
  final first = FocusNode(debugLabel: 'Setup');
  List<String> covers = const [];
  final genreArt = <ContentMode, Map<String, String>>{};

  bool get joined => manager.profile(id).account.isNotEmpty;

  /// The languages to pick from, the one of the device or of whoever was here
  /// last first.
  late final languages = {appLanguage.value, ...AppLanguage.values}.toList();

  /// The one the page that asks for it speaks. It goes round them, for
  /// somebody who reads only one.
  late AppLanguage saying = languages.first;
  Timer? _saying;

  /// Whether this step is one of the questions, which can be skipped.
  bool get asking =>
      step.index > SetupStep.signIn.index && step != SetupStep.done;
  bool get canGoBack => switch (step) {
    SetupStep.language => adding,
    // The account it signed in to already has this profile.
    SetupStep.who => !joined,
    _ => true,
  };

  @override
  void initState() {
    super.initState();
    unawaited(
      wallCovers(widget.services).then((found) {
        if (mounted) setState(() => covers = found);
      }),
    );
    unawaited(loadGenreArt());
    focusFirst();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    if (step != SetupStep.language ||
        media.disableAnimations ||
        media.accessibleNavigation) {
      return;
    }
    _saying ??= Timer.periodic(const Duration(seconds: 4), (_) => sayNext());
  }

  void sayNext() {
    if (step != SetupStep.language) return _saying?.cancel();
    setState(
      () => saying =
          languages[(languages.indexOf(saying) + 1) % languages.length],
    );
  }

  /// With a remote or keys the page speaks the language they stand on.
  void say(AppLanguage language) {
    if (language == saying) return;
    _saying?.cancel();
    setState(() => saying = language);
  }

  Future<void> pickLanguage(AppLanguage language) async {
    _saying?.cancel();
    saying = language;
    await manager.pickLanguage(language);
    if (mounted) await goTo(SetupStep.signIn);
  }

  @override
  void dispose() {
    _saying?.cancel();
    first.dispose();
    answers.dispose();
    super.dispose();
  }

  Future<void> loadGenreArt() async {
    final content = answers.content;
    if (genreArt.containsKey(content)) return;
    final found = await genreCovers(widget.services, content);
    if (mounted) setState(() => genreArt[content] = found);
  }

  void focusFirst() {
    if (!widget.isTV) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && first.context != null) first.requestFocus();
    });
  }

  Future<void> goTo(SetupStep next) async {
    setState(() => step = next);
    focusFirst();
    await manager.setSetupStep(id, next.index);
  }

  /// On from the first page: [account] is the one the profile is in now,
  /// null for this device only.
  Future<void> begin(AccountSession? account) async {
    // Someone else in this account has its name already.
    if (account != null &&
        !manager.profiles.any((p) => p.id != id && p.account == account.id)) {
      answers.take(account);
      await answers.saveWho(manager, id);
    }
    if (mounted) await goTo(SetupStep.who);
  }

  Future<void> back() async {
    if (!canGoBack) return;
    if (step == SetupStep.language) return manager.cancelSetup();
    final before = SetupStep.values[step.index - 1];
    // An account signed in to now may bring this profile with answers of its
    // own, which are the ones to keep.
    if (before == SetupStep.signIn) await answers.forget(store);
    if (mounted) await goTo(before);
  }

  Future<void> next({bool skip = false}) async {
    if (!skip) {
      switch (step) {
        case SetupStep.who:
          await answers.saveWho(manager, id);
        case SetupStep.taste:
          await answers.saveTaste(store);
        case SetupStep.habits:
          await answers.saveHabits(store);
        case _:
      }
    } else if (step == SetupStep.taste && !store.isSet('Content')) {
      await store.set('Content', store.text('Content'));
      answers.content = contentModeOf(store);
    }
    if (mounted) await goTo(SetupStep.values[step.index + 1]);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: step == SetupStep.language && !adding,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(back());
    },
    child: Scaffold(
      body: Semantics(
        key: ValueKey(step),
        namesRoute: true,
        scopesRoute: true,
        explicitChildNodes: true,
        label: title,
        child: widget.isTV ? wide(context) : phone(context),
      ),
    ),
  );

  String get title => switch (step) {
    SetupStep.language => saying.say('Hello!'),
    SetupStep.signIn =>
      adding ? tr('Who is it for?') : tr('Leave it to Otakase'),
    SetupStep.who => tr('Who is watching?'),
    SetupStep.taste => tr('What do you want to watch?'),
    SetupStep.lists => tr('Bring your lists'),
    SetupStep.habits => tr('How do you watch?'),
    SetupStep.done =>
      manager.profile(id).named
          ? tr('All set, {name}', {'name': manager.profile(id).name})
          : tr('All set'),
  };

  String get lead => switch (step) {
    SetupStep.language => saying.say('Pick your language.'),
    SetupStep.signIn =>
      adding
          ? tr('With their own login, their lists follow them everywhere.')
          : tr('Anime, movies and shows on every screen you own.'),
    SetupStep.who => tr('Name, colour and kanji go on the book on your shelf.'),
    SetupStep.taste => tr('Pick a few. Home starts with these.'),
    SetupStep.lists => tr(
      'Use one of these? Sign in, and what you watch is ticked off there too.',
    ),
    SetupStep.habits => tr('Every episode and movie starts this way.'),
    SetupStep.done =>
      store.strings('Genres').isEmpty
          ? tr('Home is ready.')
          : tr('Home is ready with things you like.'),
  };

  Widget heading(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // On a phone it stays above the page.
        if (asking && widget.isTV) ...[
          _Progress(step),
          const SizedBox(height: 20),
        ],
        SaidAnew(
          language: saying,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(
                child: Text(
                  title,
                  style: wholeWords(
                    context,
                    title,
                    roleStyle(context, TextRole.display),
                    box.maxWidth,
                  ),
                ),
              ),
              const SizedBox(height: KageSpace.s2),
              Text(lead, style: roleStyle(context, TextRole.body)),
            ],
          ),
        ),
        SizedBox(height: widget.isTV ? 28 : 20),
      ],
    ),
  );

  /// The new book as it looks so far.
  Profile get shown {
    final book = answers.shown(manager.profile(id));
    return step == SetupStep.signIn
        ? book.copyWith(name: tr('New book'))
        : book;
  }

  /// The questions of this step, under its heading.
  Widget body(BuildContext context) => switch (step) {
    SetupStep.language => LanguageStep(
      languages: languages,
      saying: saying,
      isTV: widget.isTV,
      first: first,
      onFocused: say,
      onPicked: pickLanguage,
    ),
    SetupStep.signIn => SignInStep(
      services: widget.services,
      isTV: widget.isTV,
      adding: adding,
      first: first,
      onNext: begin,
    ),
    SetupStep.who => WhoStep(
      answers: answers,
      picture: manager.accountPicture(manager.profile(id)),
      isTV: widget.isTV,
      onChanged: () => setState(() {}),
    ),
    SetupStep.taste => TasteStep(
      answers: answers,
      art: genreArt[answers.content] ?? const {},
      isTV: widget.isTV,
      first: first,
      onChanged: () {
        setState(() {});
        unawaited(loadGenreArt());
      },
    ),
    SetupStep.lists => ListsStep(
      services: widget.services,
      content: answers.content,
      isTV: widget.isTV,
    ),
    SetupStep.habits => HabitsStep(
      answers: answers,
      isTV: widget.isTV,
      onChanged: () => setState(() {}),
    ),
    SetupStep.done => doneButtons(context),
  };

  /// To Home, with the tour or only the notes that come up along the way.
  Future<void> finish({required bool tour}) async {
    await store.bringNotes();
    await store.set('Tour', tour);
    await manager.finishSetup(id);
  }

  Widget doneButtons(BuildContext context) {
    final buttons = [
      AppButton(
        key: const Key('setup-tour'),
        label: tr('Show me around'),
        filled: true,
        isTV: widget.isTV,
        focusNode: first,
        onPressed: () => finish(tour: true),
      ),
      AppButton(
        key: const Key('setup-home'),
        label: tr('Go to Home'),
        isTV: widget.isTV,
        onPressed: () => finish(tour: false),
      ),
    ];
    return Column(
      crossAxisAlignment: widget.isTV
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.stretch,
      children: [
        FrameOutdent(
          child: widget.isTV
              ? Wrap(children: buttons)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: buttons,
                ),
        ),
        const SizedBox(height: KageSpace.s3),
        Text(
          tr('Everything here can be changed later in More.'),
          style: roleStyle(context, TextRole.meta),
        ),
      ],
    );
  }

  // ---- Phone -------------------------------------------------------------

  Widget phone(BuildContext context) =>
      step == SetupStep.language ||
          step == SetupStep.done ||
          step == SetupStep.signIn && !adding
      ? hero(context)
      : question(context);

  Widget narrow(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: child,
      ),
    ),
  );

  /// The wall of covers with the words under it.
  Widget hero(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Stack(
      children: [
        Positioned.fill(
          bottom: box.maxHeight * .25,
          child: CoverWall(
            covers: covers,
            columns: math.max(3, box.maxWidth ~/ 170),
          ),
        ),
        const _TopShade(),
        Column(
          children: [
            BooksHeader(
              isTV: false,
              back: step == SetupStep.language && adding,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        const _Fade(),
                        ColoredBox(
                          color: bg,
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: math.max(
                                MediaQuery.viewPaddingOf(context).bottom,
                                KageSpace.s6,
                              ),
                            ),
                            child: narrow(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [heading(context), body(context)],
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
          ],
        ),
      ],
    ),
  );

  Widget question(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    final roomy =
        MediaQuery.sizeOf(context).height > 700 &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    final walled =
        roomy && (step == SetupStep.lists || step == SetupStep.habits);
    return Stack(
      children: [
        if (walled) ...[
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: _wallHeight,
            child: CoverWall(
              covers: covers,
              columns: math.max(3, MediaQuery.sizeOf(context).width ~/ 170),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: _wallHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [bg90, bg85, bg60, bg],
                  stops: [0, .4, .65, 1],
                ),
              ),
            ),
          ),
        ],
        Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(8, math.max(safe.top, 25), 8, 0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 62),
                child: Row(
                  children: [
                    if (canGoBack && !asking) const AppBackButton(),
                    const Spacer(),
                    if (asking)
                      AppButton(
                        key: const Key('setup-skip'),
                        label: tr('Skip'),
                        size: ButtonSize.sm,
                        variant: ButtonVariant.text,
                        onPressed: () => next(skip: true),
                      ),
                  ],
                ),
              ),
            ),
            if (asking)
              narrow(
                Align(alignment: Alignment.centerLeft, child: _Progress(step)),
              ),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    if (walled) const SizedBox(height: 90),
                    if (step == SetupStep.signIn || step == SetupStep.who) ...[
                      if (asking) const SizedBox(height: KageSpace.s3),
                      _BookOnBoard(shown),
                    ],
                    const SizedBox(height: KageSpace.s4),
                    narrow(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [heading(context), body(context)],
                      ),
                    ),
                    SizedBox(height: asking ? KageSpace.s4 : safe.bottom + 32),
                  ],
                ),
              ),
            ),
            if (asking)
              Padding(
                padding: EdgeInsets.only(
                  bottom: math.max(safe.bottom, KageSpace.s4),
                  top: KageSpace.s1,
                ),
                child: narrow(
                  FrameOutdent(
                    child: Row(
                      children: [
                        if (canGoBack)
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: AppButton(
                                label: tr('Back'),
                                variant: ButtonVariant.text,
                                onPressed: back,
                              ),
                            ),
                          ),
                        Expanded(
                          child: AppButton(
                            key: const Key('setup-next'),
                            label: step == SetupStep.habits
                                ? tr('Finish')
                                : tr('Next'),
                            filled: true,
                            onPressed: next,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  // ---- TV and computer ---------------------------------------------------

  Widget wide(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final safe = MediaQuery.paddingOf(context);
      final margin = math.max(48.0, math.max(safe.left, safe.right));
      final split = box.maxWidth * .475;
      final shelf = step == SetupStep.who || step == SetupStep.signIn && adding;
      final full = step == SetupStep.taste;
      final floor = shelf ? box.maxHeight * .1 : 0.0;
      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading(context),
          body(context),
          if (asking) ...[
            SizedBox(height: full ? 20 : 28),
            FrameOutdent(
              child: Wrap(
                children: [
                  AppButton(
                    key: const Key('setup-next'),
                    label: step == SetupStep.habits ? tr('Finish') : tr('Next'),
                    filled: true,
                    isTV: true,
                    focusNode: full ? null : first,
                    onPressed: next,
                  ),
                  AppButton(
                    key: const Key('setup-skip'),
                    label: tr('Skip'),
                    variant: ButtonVariant.text,
                    isTV: true,
                    onPressed: () => next(skip: true),
                  ),
                ],
              ),
            ),
          ],
        ],
      );
      return Stack(
        children: [
          if (shelf)
            Positioned.fill(
              child: _Shelf(
                floor: floor,
                left: split,
                right: margin,
                people: [
                  for (final p in manager.profiles)
                    if (p.id != id) p,
                ],
                mine: shown,
              ),
            )
          else if (!full) ...[
            Positioned(
              left: split,
              right: 0,
              top: 0,
              bottom: 0,
              child: CoverWall(covers: covers, columns: 5),
            ),
            Positioned(
              left: split - 1,
              width: box.maxWidth * .3,
              top: 0,
              bottom: 0,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [bg, bgClear]),
                ),
              ),
            ),
            const _TopShade(),
          ],
          Column(
            children: [
              BooksHeader(isTV: true, back: isDesktop && canGoBack),
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: full ? double.infinity : split,
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        margin,
                        full ? 12 : box.maxHeight * .055,
                        full ? margin : KageSpace.s5,
                        math.max(safe.bottom, KageSpace.s5),
                      ),
                      child: content,
                    ),
                  ),
                ),
              ),
              SizedBox(height: floor + (shelf ? ShelfFit.board : 0)),
            ],
          ),
        ],
      );
    },
  );
}

/// How far down a phone the covers reach behind a question.
const _wallHeight = 250.0;

/// How far the questions are.
class _Progress extends StatelessWidget {
  const _Progress(this.step);
  final SetupStep step;
  static final of = SetupStep.habits.index - SetupStep.signIn.index;
  int get at => step.index - SetupStep.signIn.index;
  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Step {at} of {of}', {'at': at, 'of': of}),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= of; i++)
          Container(
            width: AppLayout.tvOf(context) ? 64 : 44,
            height: 3,
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: i <= at ? context.accent : line,
              borderRadius: BorderRadius.circular(KageRadius.mark),
            ),
          ),
      ],
    ),
  );
}

/// Keeps the logo and the clock readable over covers.
class _TopShade extends StatelessWidget {
  const _TopShade();
  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.topCenter,
    child: SizedBox(
      height: 130,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bg90, bg85, bgClear],
            stops: [0, .45, 1],
          ),
        ),
      ),
    ),
  );
}

/// The covers running out into the page under them.
class _Fade extends StatelessWidget {
  const _Fade();
  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 150,
    width: double.infinity,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bgClear, bg],
        ),
      ),
    ),
  );
}

/// The new book lying on its board, on a phone.
class _BookOnBoard extends StatelessWidget {
  const _BookOnBoard(this.profile);
  final Profile profile;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: LayoutBuilder(
                builder: (context, box) => ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 150),
                  child: ClipRRect(
                    borderRadius: bookCorners,
                    child: BookCover(
                      profile: profile,
                      last: null,
                      width: box.maxWidth,
                      band: 62,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const BookBoard(height: 3),
      ],
    ),
  );
}

/// The new book standing open beside the ones already on the shelf.
class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.floor,
    required this.left,
    required this.right,
    required this.people,
    required this.mine,
  });
  final double floor, left, right;
  final List<Profile> people;
  final Profile mine;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        const spine = 128.0, gap = KageSpace.s2;
        final tallest = math.min(520.0, box.maxHeight * .62);
        final room = box.maxWidth - left - right - KageSpace.s6;
        final cover = math.min(room, math.min(400.0, tallest * .72));
        final others = math.min(
          people.length,
          math.max(0, (room - cover) ~/ (spine + gap)),
        );
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: floor,
              child: const BookBoard(height: ShelfFit.board),
            ),
            Positioned(
              right: right,
              bottom: floor + ShelfFit.board,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: gap,
                children: [
                  for (final (i, p) in people.take(others).indexed)
                    StandingBook(
                      profile: p,
                      last: null,
                      sealed: false,
                      open: false,
                      height:
                          tallest *
                          ShelfFit.heights[(i + 1) % ShelfFit.heights.length],
                      spine: spine,
                      cover: cover,
                    ),
                  StandingBook(
                    profile: mine,
                    last: null,
                    sealed: false,
                    open: true,
                    height: tallest,
                    spine: spine,
                    cover: cover,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
