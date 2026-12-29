// Where the ruler picks the title that goes on top of every Home.
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/availability.dart' show upcomingTitle;
import '../data/models.dart';
import '../data/search.dart';
import 'catalog_pages.dart' show catalogMessage;
import 'components.dart';
import 'home_page.dart' show ResumeCard;
import 'movies_pages.dart' show TitleCards;
import '../words/words.dart';

/// Looks for anime, films and series by name, or for popular ones without
/// one.
typedef TitleFinder = Future<List<SearchHit>> Function(String name);

/// What the ruler looks for and has picked.
class SummonSearch extends ChangeNotifier {
  SummonSearch(this.finder, {String name = ''})
    : name = TextEditingController(text: name) {
    unawaited(look());
  }
  final TitleFinder finder;
  final TextEditingController name;
  final _cards = TitleCards();
  List<SearchHit> found = const [];
  SearchHit? picked;
  Object? error;
  bool busy = false;
  Timer? _typing;
  int _asked = 0;
  bool _closed = false;

  Anime card(SearchHit hit) => hit.anime ?? _cards.card(hit.title!);

  void typed() {
    _typing?.cancel();
    _typing = Timer(KageMotion.typing, look);
  }

  Future<void> look() async {
    _typing?.cancel();
    final asked = ++_asked;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final hits = await finder(name.text.trim());
      if (asked == _asked) found = hits;
    } catch (caught) {
      logCaught('summon_side', caught);
      if (asked == _asked) error = caught;
    }
    if (_closed || asked != _asked) return;
    busy = false;
    notifyListeners();
  }

  void pick(SearchHit? hit) {
    picked = hit;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _typing?.cancel();
    name.dispose();
    super.dispose();
  }
}

class SummonField extends StatelessWidget {
  const SummonField(this.search, {super.key});
  final SummonSearch search;
  static String get _hint => tr('Search anime, movies and shows');

  @override
  Widget build(BuildContext context) => FieldName(
    _hint,
    controller: search.name,
    child: RemoteTextInput(
      builder: (focus, resting) => TextField(
        focusNode: focus,
        readOnly: resting,
        key: const Key('summon-search'),
        controller: search.name,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: _hint,
          prefixIcon: const Icon(LucideIcons.search),
        ),
        onChanged: (_) => search.typed(),
        onSubmitted: (_) => unawaited(search.look()),
      ),
    ),
  );
}

/// What was found, as covers to pick from.
class SummonResults extends StatelessWidget {
  const SummonResults(this.search, {super.key, required this.isTV});
  final SummonSearch search;
  final bool isTV;

  @override
  Widget build(BuildContext context) {
    final found = search.found;
    if (search.error case final error?) {
      return SliverToBoxAdapter(
        child: FailureView(
          message: catalogMessage(error, tr('Titles could not be loaded.')),
          onRetry: () => unawaited(search.look()),
          isTV: isTV,
        ),
      );
    }
    if (found.isEmpty) {
      return SliverToBoxAdapter(
        child: search.busy
            ? const SkeletonBlock(height: 260)
            : Text(
                tr('Nothing by that name.'),
                style: uiStyle(context, color: muted),
              ),
      );
    }
    return SliverLayoutBuilder(
      builder: (context, box) {
        final (width, layout) = posterGrid(
          context,
          box.crossAxisExtent,
          isTV: isTV,
        );
        return SliverGrid.builder(
          itemCount: found.length,
          gridDelegate: layout,
          itemBuilder: (_, i) => PosterCard(
            key: ValueKey('summon-${found[i].key}'),
            anime: search.card(found[i]),
            width: width,
            isTV: isTV,
            caption: [
              found[i].label,
              if (found[i].year > 0) '${found[i].year}',
            ].join(' · '),
            onOpen: () => search.pick(found[i]),
          ),
        );
      },
    );
  }
}

/// The picked title as it will stand on every Home.
class SummonPreview extends StatelessWidget {
  const SummonPreview(this.search, {super.key});
  final SummonSearch search;

  @override
  Widget build(BuildContext context) {
    final hit = search.picked!, card = search.card(hit);
    final upcoming = switch (hit.title) {
      final title? => upcomingTitle(title),
      _ => card.status == 'NOT_YET_RELEASED',
    };
    return Semantics(
      label: tr('{title}, as everybody will see it', {'title': card.title}),
      child: ExcludeSemantics(
        child: ExcludeFocus(
          child: IgnorePointer(
            child: ResumeCard(
              entry: WatchEntry(anime: card),
              summoned: true,
              action: hit.title?.isShow == false
                  ? tr('Play movie')
                  : tr('Play episode 1'),
              onResume: upcoming ? null : () {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );
  }
}
