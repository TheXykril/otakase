// How a part of Home looks before the ruler has put anything in it.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/blocks.dart';
import '../data/continuation.dart' show UpcomingEpisode;
import '../data/models.dart';
import '../words/words.dart';
import 'block_cards.dart';
import 'components.dart';
import 'evening_page.dart' show EveningStrip;
import 'home_blocks.dart';
import 'list_shelf.dart';
import 'next_episodes.dart';
import 'season_page.dart' show SeasonStrip;

/// Home as it is now lends these to the parts that are only shown.
typedef Samples = ({BlockHands hands, List<Anime> titles});

/// [block] with something in it where the ruler has put nothing yet.
Block filledIn(Block block, List<Anime> titles) {
  if (!block.blank) return block;
  final words = tr('Your words stand here');
  return block.copy(
    options: {
      ...block.options,
      ...switch (block.kind) {
        'countdown' => {
          'title': block.text('title').isEmpty
              ? tr('Something good')
              : block.text('title'),
          'to': DateTime.now()
              .add(const Duration(days: 3, hours: 5))
              .millisecondsSinceEpoch,
        },
        'shelf' || 'picture' => {
          'shows': [
            for (final anime in [
              if (block.kind == 'picture')
                ...titles.where((anime) => anime.banner.isNotEmpty),
              ...titles,
            ].take(10))
              {'anime': anime.toJson()},
          ],
        },
        _ => {'say': words},
      },
    },
  );
}

/// A small look at a new part of [kind], as it will stand on Home.
class BlockSample extends StatelessWidget {
  const BlockSample(this.kind, this.samples, {super.key});
  final String kind;
  final Samples samples;

  /// How wide the page it is drawn for is, and the most of it that is seen.
  static const _page = 460.0, _most = .46;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ExcludeFocus(
      child: IgnorePointer(
        child: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.noScaling),
          child: LayoutBuilder(
            builder: (context, box) => ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: box.maxWidth,
                minHeight: 56,
                maxHeight: box.maxWidth * _most,
              ),
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: _page,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _part(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _part(BuildContext context) {
    final (:hands, :titles) = samples;
    final block = filledIn(Block(kind, id: 'sample-$kind'), titles);
    void nothing([Object? _]) {}
    Widget cards(
      String title,
      String kanji, {
      String Function(int i)? caption,
      double? Function(int i)? progress,
    }) => BlockCards(
      block,
      title: title,
      kanji: kanji,
      titles: [
        for (final (i, anime) in titles.take(8).indexed)
          ShelfTitle(
            anime,
            caption: caption?.call(i),
            progress: progress?.call(i),
          ),
      ],
      isTV: hands.isTV,
      onOpen: nothing,
    );
    return switch (kind) {
      'strips' => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          children: [
            const SizedBox(height: 20),
            EveningStrip(onOpen: nothing),
            const SizedBox(height: 14),
            SeasonStrip(services: hands.services, onOpen: nothing),
          ],
        ),
      ),
      'continue' => cards(
        tr('Continue watching'),
        '続',
        caption: (i) => tr('Episode {n}', {'n': i + 3}),
        progress: (i) => const [.7, .35, .5][i % 3],
      ),
      'next' => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        child: NextEpisodes(
          episodes: [
            for (final (i, anime) in titles.take(3).indexed)
              UpcomingEpisode(
                anime,
                i + 5,
                DateTime.now()
                        .add(Duration(hours: 7 + i * 26))
                        .millisecondsSinceEpoch ~/
                    1000,
              ),
          ],
          onOpen: nothing,
        ),
      ),
      'lists' => Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SectionLabel(tr('Your list'), kanji: '録'),
            ),
            ListShelf(
              id: 'sample',
              lists: [
                for (final (i, status) in const [
                  'PLANNING',
                  'CURRENT',
                  'COMPLETED',
                ].indexed)
                  ShelfList(status, [
                    for (final anime in titles.skip(i * 3).take(3))
                      ShelfTitle(anime),
                  ]),
              ].where((list) => list.titles.isNotEmpty).toList(),
              isTV: hands.isTV,
              onOpen: nothing,
            ),
          ],
        ),
      ),
      'picked' => cards(tr('Picked for you'), '選'),
      'trending' => cards(tr('Trending'), '熱'),
      'discover' => cards(tr('Trending'), '熱'),
      'genre' => cards(tr('Action'), '闘'),
      'season' => cards(tr('New season'), '季'),
      'today' => cards(
        tr('Airing today'),
        '放',
        caption: (i) => tr('Episode {n}', {'n': i + 5}),
      ),
      'space' => SizedBox(
        height: 100,
        child: Center(
          child: Container(
            width: _page - 60,
            height: math.max(24, block.number('tall')),
            decoration: BoxDecoration(
              border: Border.symmetric(
                horizontal: BorderSide(color: lineStrong, width: 2),
              ),
            ),
          ),
        ),
      ),
      _ => HomeBlock(block, hands: hands),
    };
  }
}
