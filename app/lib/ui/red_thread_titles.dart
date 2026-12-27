import 'dart:math';

import '../data/evening.dart' show Dish;
import '../data/red_thread.dart';
import '../services.dart';
import 'evening_dishes.dart';
import 'open_book.dart' show lengthText;
import '../words/words.dart';

/// "2014, 2 h 49 min", or how many episodes it has.
String threadFacts(Dish dish) {
  final anime = dish.anime, title = dish.title;
  final year = anime?.year ?? title!.year;
  final episodes = dish.film ? 0 : anime?.episodes ?? title!.airedEpisodes;
  final minutes = anime?.duration ?? title!.runtime;
  return [
    if (year > 0) '$year',
    if (episodes > 1)
      tr('{episodes} episodes', {'episodes': episodes})
    else if (minutes > 0)
      lengthText(minutes),
  ].join(', ');
}

ThreadCard threadCard(AppServices services, Dish dish) => ThreadCard(
  key: dish.key,
  name: dish.name,
  cover: dish.cover,
  facts: threadFacts(dish),
  start: {
    ...dish.toJson()..remove('count'),
    if (dish.anime != null) 'mode': services.store.text('SubOrDub'),
  },
);

/// What this person saved to watch one day, in another order every time.
Future<List<ThreadCard>> threadTitles(
  AppServices services, {
  Random? random,
}) async {
  final saved = await savedDishes(services);
  return [for (final dish in saved..shuffle(random)) threadCard(services, dish)]
      .take(RedThread.offers)
      .toList();
}

/// What the TV has to offer when both lists are through.
Future<List<ThreadCard>> popularTitles(AppServices services) async => [
  for (final dish in await popularDishes(services)) threadCard(services, dish),
];
