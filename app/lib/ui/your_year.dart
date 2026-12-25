// The book of someone's year: closed at first, then two pages at a time on a
// TV or computer and one on a phone. Its last page is made to share.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/app_log.dart';
import '../data/lan_page.dart';
import '../data/pictures.dart';
import '../data/your_year.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../services.dart';
import 'components.dart';
import 'gold.dart';
import 'more_page.dart' show openAccounts;
import 'profile_books.dart' show BooksHeader;
import 'turning_book.dart';
import 'year_leaves.dart';

/// The newest book this person has opened.
const yearSeen = 'YearSeen';

Future<void> openYourYear(
  BuildContext context,
  AppServices services,
  bool isTV,
) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) => YourYearPage(services: services, isTV: isTV),
  ),
);

class YourYearPage extends StatefulWidget {
  const YourYearPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;

  @override
  State<YourYearPage> createState() => _YourYearPageState();
}

class _YourYearPageState extends State<YourYearPage> {
  late final int year = bookYear(yearClock());
  late YearBook? book = services.year.saved(year);
  bool reading = false;
  int place = 0;
  final next = FocusNode(debugLabel: 'Next page');
  final card = GlobalKey();

  AppServices get services => widget.services;
  String get name =>
      services.profiles?.active.name ??
      services.auth.accounts.values.firstOrNull?.username ??
      '';

  @override
  void initState() {
    super.initState();
    unawaited(read());
  }

  @override
  void dispose() {
    next.dispose();
    super.dispose();
  }

  Future<void> read() async {
    setState(() => reading = true);
    final read = await services.year.read(year);
    if (!mounted) return;
    setState(() {
      reading = false;
      // An open book keeps its pages, and a saved one is better than one
      // with a tracker missing.
      if (place == 0 && ((book?.empty ?? true) || read.missing.isEmpty)) {
        book = read;
      }
    });
    if (read.empty && read.missing.isEmpty) seen();
  }

  /// Home stops leading here.
  void seen() {
    if (services.store.integer(yearSeen) < year) {
      unawaited(services.store.set(yearSeen, year));
    }
  }

  /// The pages between the cover and the one to share. The longest night gets
  /// its own when they have to come out [even].
  List<Widget> pagesOf(YearBook book, {required bool even}) {
    final pages = _pages(book);
    if (!even || pages.length.isEven) return pages;
    final night = book.night;
    if (night == null) return [...pages, const _EndPaper()];
    return [
      ...pages.take(1),
      YearMonths(book, night: false),
      YearNight(night),
      ...pages.skip(2),
    ];
  }

  List<Widget> _pages(YearBook book) => [
    YearNumbers(book, name: name),
    YearMonths(book),
    if (book.most.isNotEmpty) YearMost(book),
    if (book.best.isNotEmpty) YearBest(book),
    if (book.week.isNotEmpty) YearWeek(book),
    if (book.first != null && book.first!.title.key != book.last!.title.key)
      YearEdges(book, over: yearClock().year > book.year),
  ];

  void go(int to) {
    setState(() => place = to);
    if (to > 0) seen();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isTV) next.requestFocus();
    });
  }

  Future<Uint8List> picture() async {
    final page =
        card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await page.toImage(pixelRatio: 3);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return png!.buffer.asUint8List();
  }

  void say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> save() async {
    try {
      final png = await picture();
      if (isDesktop) {
        await savePicture('My $year', png);
      } else if (await _device.invokeMethod<bool>('savePicture', {
            'png': png,
            'name': 'otakase-$year.png',
          }) !=
          true) {
        if (mounted) say('This Android can only share it');
        return;
      }
      if (mounted) say('Saved in Pictures/Otakase');
    } catch (caught) {
      logCaught('your_year', caught);
      if (mounted) say('The picture could not be saved');
    }
  }

  Future<void> share() async {
    try {
      await _device.invokeMethod<void>('sharePicture', {
        'png': await picture(),
        'name': 'otakase-$year.png',
      });
    } catch (caught) {
      logCaught('your_year', caught);
      if (mounted) say('The picture could not be shared');
    }
  }

  static const _device = MethodChannel('otakase/device');

  @override
  Widget build(BuildContext context) {
    final wide =
        AppLayout.tvOf(context) || MediaQuery.sizeOf(context).width >= 720;
    final book = this.book,
        pages = book == null || book.empty
            ? const <Widget>[]
            : pagesOf(book, even: wide);
    final leaves = <Widget Function(bool? right)>[
      for (final page in pages) (right) => YearLeaf(right: right, child: page),
      // The page to share lies on the left, beside how to share it.
      if (pages.isNotEmpty)
        (right) => wide
            ? YearLeaf(
                right: right,
                child: Center(child: _card(book!)),
              )
            : Center(child: _card(book!)),
      if (pages.isNotEmpty && wide)
        (right) => YearLeaf(
          right: right,
          child: _HowToShare(picture: picture, isTV: widget.isTV),
        ),
    ];
    final count = 1 + leaves.length;
    final last = TurningBook.places(count, spread: wide) - 1;
    final words = _Words(
      book: book,
      reading: reading,
      pages: pages.length + 1,
      wide: wide,
      button: wide ? _open(book) : null,
    );
    final turning = TurningBook(
      count: count,
      spread: wide,
      place: place,
      onPlace: go,
      leaf: (i) => i == 0
          ? Column(
              children: [
                Expanded(
                  child: YearCover(year: year, name: name),
                ),
                // Keeps the room its words take, which don't turn with it.
                if (!wide)
                  ExcludeSemantics(
                    child: Visibility.maintain(visible: false, child: words),
                  ),
              ],
            )
          : leaves[i - 1](wide ? i.isEven : null),
    );
    final whole = Stack(
      children: [
        Positioned.fill(child: turning),
        Positioned(
          left: 0,
          bottom: 0,
          top: wide ? 0 : null,
          width: wide ? _canvas.width / 2 : null,
          right: wide ? null : 0,
          child: IgnorePointer(
            ignoring: place > 0,
            child: AnimatedOpacity(
              opacity: place == 0 ? 1 : 0,
              duration: KageMotion.base,
              child: ExcludeSemantics(
                excluding: place > 0,
                child: ExcludeFocus(excluding: place > 0, child: words),
              ),
            ),
          ),
        ),
      ],
    );
    return Scaffold(
      backgroundColor: bgDeep,
      body: Column(
        children: [
          BooksHeader(isTV: wide, back: true),
          Expanded(
            child: wide
                ? Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: _canvas.width * 1.25,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(40, 12, 40, 16),
                        child: FittedBox(
                          child: MediaQuery.withNoTextScaling(
                            child: SizedBox.fromSize(
                              size: _canvas,
                              child: whole,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                    child: whole,
                  ),
          ),
          SafeArea(
            top: false,
            minimum: EdgeInsets.fromLTRB(20, wide ? 0 : 20, 20, wide ? 20 : 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: wide ? 64 : 48),
              child: wide
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: _buttons(last, wide: true),
                    )
                  : place == 0
                  ? FrameOutdent(
                      child: SizedBox(
                        width: double.infinity,
                        child: _open(book),
                      ),
                    )
                  : FrameOutdent(
                      child: Row(children: _buttons(last, wide: false)),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// The size the two open pages are drawn at. They are then made to fit.
  static const _canvas = Size(1160, 560);

  Widget _card(YearBook book) => FittedBox(
    child: MediaQuery(
      // Its picture is three times this size, and so are its covers.
      data: MediaQuery.of(context).copyWith(devicePixelRatio: 3),
      child: RepaintBoundary(
        key: card,
        child: YearCard(book, name: name),
      ),
    ),
  );

  /// The button of the closed book.
  Widget? _open(YearBook? book) {
    final (String label, VoidCallback press)? action = book == null
        ? null
        : book.empty
        ? book.missing.isEmpty
              ? (
                  'Accounts',
                  () => unawaited(openAccounts(context, services, widget.isTV)),
                )
              : ('Try again', () => unawaited(read()))
        : ('Open the book', () => go(1));
    if (action == null) return null;
    return AppButton(
      key: const Key('open-year'),
      label: action.$1,
      filled: true,
      isTV: AppLayout.tvOf(context),
      autofocus: widget.isTV,
      focusNode: place == 0 ? next : null,
      onPressed: reading && book!.empty ? null : action.$2,
    );
  }

  List<Widget> _buttons(int last, {required bool wide}) {
    if (place == 0) return const [];
    final isTV = AppLayout.tvOf(context);
    final end = place == last;
    final back = AppButton(
      label: 'Page before',
      icon: LucideIcons.arrowLeft,
      iconOnly: !wide,
      isTV: isTV,
      onPressed: () => go(place - 1),
    );
    AppButton main(String label, VoidCallback press, {IconData? icon}) =>
        AppButton(
          key: Key('year-${label.toLowerCase().replaceAll(' ', '-')}'),
          label: label,
          icon: icon,
          filled: true,
          isTV: isTV,
          focusNode: next,
          onPressed: press,
        );
    final rest = !end
        ? [main('Next page', () => go(place + 1))]
        : [
            if (isDesktop)
              main('Save picture', save, icon: LucideIcons.download)
            else if (widget.isTV)
              main('Close the book', () => Navigator.maybePop(context))
            else ...[
              AppButton(
                label: 'Save',
                icon: LucideIcons.download,
                onPressed: save,
              ),
              main('Share', share),
            ],
          ];
    return [
      back,
      for (final button in rest) ...[
        const SizedBox(width: KageSpace.s3),
        if (wide) button else Expanded(child: button),
      ],
    ];
  }
}

/// What the closed book says.
class _Words extends StatelessWidget {
  const _Words({
    required this.book,
    required this.reading,
    required this.pages,
    required this.wide,
    this.button,
  });
  final YearBook? book;
  final bool reading, wide;
  final int pages;
  final Widget? button;

  static const _numbers = {
    3: 'Three',
    4: 'Four',
    5: 'Five',
    6: 'Six',
    7: 'Seven',
  };

  @override
  Widget build(BuildContext context) {
    final book = this.book;
    final (title, text) = switch (book) {
      null => ('Writing your year', 'This takes a moment.'),
      YearBook(empty: true, missing: []) => (
        'Nothing to write yet',
        'This book is written from AniList, MyAnimeList, Trakt and what you '
            'watch on this device.',
      ),
      YearBook(empty: true, :final missing) => (
        'Your year could not be read',
        '${missing.join(' and ')} did not answer.',
      ),
      _ => (
        'Your year is written',
        '${_numbers[pages] ?? '$pages'} pages from what you watched. They '
            'stay on your device until you share one.',
      ),
    };
    final late = book != null && !book.empty && book.missing.isNotEmpty
        ? '${book.missing.join(' and ')} did not answer, so its part is not '
              'in it.'
        : null;
    final align = wide ? TextAlign.start : TextAlign.center;
    return Padding(
      padding: wide
          ? const EdgeInsets.fromLTRB(40, 0, 72, 0)
          : const EdgeInsets.only(top: KageSpace.s5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: wide
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.stretch,
        children: [
          Heading(
            child: Text(
              title,
              textAlign: align,
              style: roleStyle(
                context,
                wide ? TextRole.display : TextRole.title,
              ),
            ),
          ),
          const SizedBox(height: KageSpace.s3),
          Text(
            text,
            textAlign: align,
            style: roleStyle(context, TextRole.body, color: muted),
          ),
          if (late != null)
            Padding(
              padding: const EdgeInsets.only(top: KageSpace.s2),
              child: Text(
                late,
                textAlign: align,
                style: roleStyle(context, TextRole.body, color: warn),
              ),
            ),
          if (reading && (book == null || book.empty))
            const Padding(
              padding: EdgeInsets.only(top: KageSpace.s5),
              child: WorkingLine(label: 'Writing your year'),
            ),
          if (button case final button?) ...[
            const SizedBox(height: KageSpace.s6),
            FrameOutdent(child: button),
          ],
        ],
      ),
    );
  }
}

/// What is on a page that has nothing to say.
class _EndPaper extends StatelessWidget {
  const _EndPaper();

  @override
  Widget build(BuildContext context) =>
      const Center(child: KanjiMark('任', size: 180, color: hairline));
}

/// How the page beside it gets to other people.
class _HowToShare extends StatefulWidget {
  const _HowToShare({required this.picture, required this.isTV});
  final Future<Uint8List> Function() picture;
  final bool isTV;

  @override
  State<_HowToShare> createState() => _HowToShareState();
}

class _HowToShareState extends State<_HowToShare> {
  final phone = LanPage();
  Uri? link;
  String? failure;

  /// A TV has nowhere to send a picture, so a phone fetches it.
  bool get byPhone => widget.isTV && !isDesktop;

  @override
  void initState() {
    super.initState();
    if (byPhone) unawaited(open());
  }

  @override
  void dispose() {
    unawaited(phone.close());
    super.dispose();
  }

  Future<void> open() async {
    try {
      final link = await phone.open(
        title: 'Your year',
        message: 'Hold the picture to save or share it.',
        picture: widget.picture,
        lifetime: const Duration(minutes: 30),
      );
      if (mounted) setState(() => this.link = link);
    } on Object catch (caught) {
      logCaught('your_year', caught);
      if (mounted) {
        setState(
          () => failure = caught is StateError
              ? caught.message
              : 'This TV can’t reach your phone.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Heading(
        child: Text(
          byPhone ? 'Get it on your phone' : 'Show it to others',
          textAlign: TextAlign.center,
          style: roleStyle(context, TextRole.title),
        ),
      ),
      const SizedBox(height: KageSpace.s5),
      if (byPhone)
        Container(
          width: 236,
          height: 236,
          padding: const EdgeInsets.all(KageSpace.s3),
          decoration: BoxDecoration(
            color: link == null ? panelRaised : Colors.white,
            borderRadius: BorderRadius.circular(KageRadius.sm),
          ),
          child: link == null
              ? null
              : QrImageView(data: '$link', padding: EdgeInsets.zero),
        )
      else
        ExcludeSemantics(child: MoltenMark.kanji('年', size: 200)),
      const SizedBox(height: KageSpace.s5),
      Text(
        failure ??
            (byPhone
                ? 'Point its camera here. Phone and TV need the same Wi-Fi.'
                : 'Save the page as a picture and send it anywhere.'),
        textAlign: TextAlign.center,
        style: roleStyle(context, TextRole.body, color: muted),
      ),
      const SizedBox(height: KageSpace.s3),
      Text(
        'The book stays under More.',
        textAlign: TextAlign.center,
        style: roleStyle(context, TextRole.body, color: muted),
      ),
    ],
  );
}

/// Leads from Home to the book around New Year, until it was opened.
class YearStrip extends StatelessWidget {
  const YearStrip({super.key, required this.onOpen});
  final VoidCallback onOpen;

  static bool shown(AppServices services) {
    final now = yearClock();
    return bookSeason(now) &&
        services.store.integer(yearSeen) < bookYear(now) &&
        services.year.possible;
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return FrameOutdent(
      child: FocusBox(
        key: const Key('your-year'),
        isTV: wide,
        radius: KageRadius.panel,
        onPressed: onOpen,
        child: Container(
          decoration: BoxDecoration(
            color: panel,
            border: Border.all(color: sealGold),
            borderRadius: BorderRadius.circular(KageRadius.panel),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 22 : 16,
            vertical: wide ? 14 : 12,
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: MoltenMark.kanji('年', size: wide ? 58 : 46),
              ),
              SizedBox(width: wide ? 20 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your ${bookYear(yearClock())} is written',
                      style: roleStyle(
                        context,
                        TextRole.body,
                        color: fgBright,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'A book of what you watched',
                      style: roleStyle(context, TextRole.meta),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KageSpace.s2),
              const Icon(LucideIcons.chevronRight, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
