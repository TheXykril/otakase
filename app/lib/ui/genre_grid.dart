import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/movies.dart';
import '../services.dart';
import 'components.dart';
import 'device_status.dart';
import 'taste.dart';
import '../words/words.dart';

/// Genres to pick from, each behind a cover people know it by.
class GenreGrid extends StatelessWidget {
  const GenreGrid({
    super.key,
    required this.genres,
    required this.art,
    required this.picked,
    required this.isTV,
    required this.onPicked,
    this.first,
  });
  final List<String> genres;

  /// A cover for each genre, once they are here.
  final Map<String, String> art;
  final Set<String> picked;
  final bool isTV;

  /// Turns a genre on or off.
  final ValueChanged<String> onPicked;
  final FocusNode? first;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Each tile has the room of its frame around it.
      const frame = 4.0;
      final wide = box.maxWidth + frame * 2;
      // All of them fit on a TV and a computer; a side panel and a phone
      // scroll.
      final across = isTV
          ? (wide > 800 ? 6 : 3)
          : MediaQuery.textScalerOf(context).scale(1) > 1.3
          ? 2
          : math.max(3, wide ~/ 170);
      final width = (wide / across).floorToDouble() - frame * 2;
      return FrameOutdent(
        by: frame,
        child: Wrap(
          children: [
            for (final (i, genre) in genres.indexed)
              _GenreTile(
                key: ValueKey('genre-$genre'),
                genre: genre,
                cover: art[genre] ?? '',
                width: width,
                height: (width * (isTV ? .8 : 1.1)).roundToDouble(),
                picked: picked.contains(genre),
                isTV: isTV,
                focusNode: i == 0 ? first : null,
                onPressed: () => onPicked(genre),
              ),
          ],
        ),
      );
    },
  );
}

class _GenreTile extends StatelessWidget {
  const _GenreTile({
    super.key,
    required this.genre,
    required this.cover,
    required this.width,
    required this.height,
    required this.picked,
    required this.isTV,
    required this.onPressed,
    this.focusNode,
  });
  final String genre, cover;
  final double width, height;
  final bool picked, isTV;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => FocusBox(
    isTV: isTV,
    focusNode: focusNode,
    radius: KageRadius.tile,
    frameGap: 2,
    onPressed: onPressed,
    toggled: picked,
    semanticLabel: genreTitle(genre),
    child: Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: panelRaised,
        borderRadius: BorderRadius.circular(KageRadius.tile),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KageRadius.tile),
        border: Border.all(
          width: picked ? 3 : 1,
          color: picked ? context.accent : line,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cover.isNotEmpty)
            CoverImage(
              cover,
              width: width,
              height: height,
              alignment: const Alignment(0, -.4),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [.35, .75, 1],
                colors: [bgClear, bg85, bg],
              ),
            ),
          ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 8,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Text(
                genreTitle(genre),
                style: roleStyle(context, TextRole.label, color: fgBright),
              ),
            ),
          ),
          if (picked)
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: context.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(LucideIcons.check, size: 16, color: bgDeep),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Changes the genres later, from More, Look & sound.
class GenresPage extends StatefulWidget {
  const GenresPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<GenresPage> createState() => _GenresPageState();
}

class _GenresPageState extends State<GenresPage> {
  late final content = contentModeOf(widget.services.store);
  late final genres = tasteGenres(content);
  late final picked = widget.services.store.strings('Genres').toSet();
  Map<String, String> art = const {};

  @override
  void initState() {
    super.initState();
    unawaited(
      genreCovers(widget.services, content).then((found) {
        if (mounted) setState(() => art = found);
      }),
    );
  }

  void toggle(String genre) {
    setState(() {
      if (!picked.remove(genre)) picked.add(genre);
    });
    unawaited(
      widget.services.store.set(
        'Genres',
        genres.where(picked.contains).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(isTV: widget.isTV),
    body: ListView(
      padding: pagePadding(context),
      children: [
        PageHeading(tr('Genres you like'), '好'),
        Text(
          tr('Home has a row picked from these.'),
          style: roleStyle(context, TextRole.body, color: muted),
        ),
        const SizedBox(height: KageSpace.s4),
        GenreGrid(
          genres: genres,
          art: art,
          picked: picked,
          isTV: widget.isTV,
          onPicked: toggle,
        ),
      ],
    ),
  );
}
