import 'package:flutter/material.dart';

import '../core.dart';
import '../data/account.dart';
import '../data/movies.dart';
import '../data/profiles.dart';
import '../data/store.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'components.dart';
import 'genre_grid.dart';
import 'movies_pages.dart' show traktSignIn;
import 'profile_look.dart';
import 'settings.dart';
import 'taste.dart';
import 'tracker_sign_in.dart';

/// What was answered so far. A page's answers are saved when it is left with
/// Next; skipping it leaves the profile as it was.
class SetupAnswers {
  SetupAnswers(Profile profile, AppStore store)
    : name = TextEditingController(text: isNamed(profile) ? profile.name : ''),
      color = profile.color,
      mark = profile.mark,
      picture = profile.picture,
      content = store.isSet('Content')
          ? contentModeOf(store)
          : ContentMode.both,
      genres = store.strings('Genres').toSet(),
      dubbed = store.text('SubOrDub') == 'dub',
      subtitles = store.text('SubsLanguage'),
      skips = store.flag('SkipOp') && store.flag('SkipEd'),
      alerts = store.flag('EpisodeAlerts'),
      discord = store.flag('DiscordPresence'),
      score = store.flag('ScoreOnCompletion');

  /// The name a profile has until somebody gives it one.
  static final _placeholder = RegExp(r'^Profile \d+$');
  static bool isNamed(Profile profile) => !_placeholder.hasMatch(profile.name);

  final TextEditingController name;
  int color;
  String mark, subtitles;
  bool picture, dubbed, skips, alerts, discord, score;
  ContentMode content;
  Set<String> genres;

  bool get named => name.text.trim().isNotEmpty;

  /// [profile] as it will look.
  Profile shown(Profile profile) => profile.copyWith(
    name: named ? name.text.trim() : profile.name,
    color: color,
    mark: mark,
    // The picture was picked against the kanji, so it is shown or gone.
    avatar: picture ? null : '',
  );

  /// The name and the picture of an account just signed in to.
  void take(AccountSession account) {
    name.text = String.fromCharCodes(account.name.trim().runes.take(32));
    picture = account.avatar.isNotEmpty;
  }

  Future<void> saveWho(ProfileManager manager, String id) => manager.edit(
    id,
    name: named ? name.text : manager.profile(id).name,
    color: color,
    mark: mark,
    picture: picture,
  );

  Future<void> saveTaste(AppStore store) async {
    await store.set('Content', content.name);
    await store.set(
      'Genres',
      tasteGenres(content).where(genres.contains).toList(),
    );
  }

  Future<void> saveHabits(AppStore store) async {
    for (final MapEntry(:key, :value) in {
      'SubOrDub': dubbed ? 'dub' : 'sub',
      'SubsLanguage': subtitles,
      'SkipOp': skips,
      'SkipEd': skips,
      'EpisodeAlerts': alerts,
      'DiscordPresence': discord,
      'ScoreOnCompletion': score,
    }.entries) {
      if (store.value(key) != value) await store.set(key, value);
    }
  }

  Future<void> forget(AppStore store) => store.applyRemote({
    for (final key in ['Content', 'Genres'])
      if (store.isSet(key)) key: null,
  });

  void dispose() => name.dispose();
}

class WhoStep extends StatelessWidget {
  const WhoStep({
    super.key,
    required this.answers,
    required this.picture,
    required this.isTV,
    required this.onChanged,
  });
  final SetupAnswers answers;

  /// The Discord or Google picture of the profile's account.
  final String picture;
  final bool isTV;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isTV ? 480 : double.infinity),
        child: RemoteTextInput(
          isTV: isTV,
          builder: (focus) => TextField(
            key: const Key('setup-name'),
            focusNode: focus,
            controller: answers.name,
            maxLength: 32,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name',
              counterText: '',
            ),
            onChanged: (_) => onChanged(),
          ),
        ),
      ),
      const SizedBox(height: KageSpace.s4),
      ProfileLook(
        color: answers.color,
        mark: answers.mark,
        picture: picture,
        pictured: answers.picture,
        isTV: isTV,
        onColor: (value) {
          answers.color = value;
          onChanged();
        },
        onMark: (value) {
          answers
            ..mark = value
            ..picture = false;
          onChanged();
        },
        onPicture: () {
          answers.picture = true;
          onChanged();
        },
      ),
    ],
  );
}

class TasteStep extends StatelessWidget {
  const TasteStep({
    super.key,
    required this.answers,
    required this.art,
    required this.isTV,
    required this.first,
    required this.onChanged,
  });
  final SetupAnswers answers;

  /// A cover for each genre, once they are here.
  final Map<String, String> art;
  final bool isTV;
  final FocusNode first;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSegmented<ContentMode>(
          options: const [
            (ContentMode.anime, 'Anime'),
            (ContentMode.movies, 'Movies & shows'),
            (ContentMode.both, 'Both'),
          ],
          selected: answers.content,
          isTV: isTV,
          expand: !isTV,
          byLength: true,
          columns: largeText && !isTV ? 1 : null,
          keyOf: (value) => ValueKey('setup-${value.name}'),
          onChanged: (value) {
            answers.content = value;
            onChanged();
          },
        ),
        const SizedBox(height: KageSpace.s4),
        GenreGrid(
          genres: tasteGenres(answers.content),
          art: art,
          picked: answers.genres,
          isTV: isTV,
          first: first,
          onPicked: (genre) {
            if (!answers.genres.remove(genre)) answers.genres.add(genre);
            onChanged();
          },
        ),
      ],
    );
  }
}

class ListsStep extends StatefulWidget {
  const ListsStep({
    super.key,
    required this.services,
    required this.content,
    required this.isTV,
  });
  final AppServices services;
  final ContentMode content;
  final bool isTV;
  @override
  State<ListsStep> createState() => _ListsStepState();
}

class _ListsStepState extends State<ListsStep> {
  String? error;

  Future<void> signIn(String service) async {
    setState(() => error = null);
    try {
      service == 'Trakt'
          ? await traktSignIn(context, widget.services, widget.isTV)
          : await signInTracker(context, widget.services, service, widget.isTV);
    } catch (caught) {
      if (mounted) setState(() => error = errorMessage(caught));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.services.auth, trakt = widget.services.trakt;
    return ListenableBuilder(
      listenable: Listenable.merge([auth, trakt]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.content != ContentMode.movies)
            for (final (service, name, badge, color) in [
              ('AniList', 'AniList', 'AL', aniListFill),
              ('MAL', 'MyAnimeList', 'MAL', malFill),
            ])
              row(
                service: service,
                name: name,
                badge: badge,
                color: color,
                about: 'Anime lists',
                who: auth.account(service)?.username,
              ),
          if (widget.content != ContentMode.anime)
            row(
              service: 'Trakt',
              name: 'Trakt',
              badge: 'T',
              color: traktFill,
              about: 'Movies and shows',
              who: trakt.signedIn ? trakt.username : null,
            ),
          if (error case final problem?) ...[
            const SizedBox(height: KageSpace.s3),
            Semantics(
              liveRegion: true,
              child: Text(
                problem,
                style: roleStyle(context, TextRole.body, color: warn),
              ),
            ),
          ],
          const SizedBox(height: KageSpace.s4),
          Text(
            'None of these? Go on without. Otakase remembers what you watch.',
            style: roleStyle(context, TextRole.meta),
          ),
        ],
      ),
    );
  }

  /// One tracker. [who] is signed in there, null when nobody is.
  Widget row({
    required String service,
    required String name,
    required String badge,
    required Color color,
    required String about,
    required String? who,
  }) {
    final tv = widget.isTV;
    return FrameOutdent(
      by: tv && !isDesktop ? 7 : 23,
      child: AppRow(
        key: ValueKey('setup-$service'),
        isTV: tv,
        divider: true,
        leading: ExcludeSemantics(
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(KageRadius.thumb),
            ),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  badge,
                  textScaler: TextScaler.noScaling,
                  style: uiStyle(
                    context,
                    size: 15,
                    weight: FontWeight.w700,
                    color: trackerInk,
                  ),
                ),
              ),
            ),
          ),
        ),
        title: name,
        subtitle: who == null
            ? about
            : who.isEmpty
            ? 'Signed in'
            : 'Signed in as $who',
        trailing: who == null
            ? Text(
                'Sign in',
                style: roleStyle(
                  context,
                  TextRole.label,
                  color: context.accentText,
                ),
              )
            : const Icon(LucideIcons.check, color: ok),
        onTap: who == null ? () => signIn(service) : null,
      ),
    );
  }
}

class HabitsStep extends StatelessWidget {
  const HabitsStep({
    super.key,
    required this.answers,
    required this.isTV,
    required this.onChanged,
  });
  final SetupAnswers answers;
  final bool isTV;
  final VoidCallback onChanged;

  String get language =>
      subtitleLanguages.entries
          .where((e) => e.value == answers.subtitles)
          .map((e) => e.key)
          .firstOrNull ??
      languageListLabel(answers.subtitles);

  @override
  Widget build(BuildContext context) {
    final anime = answers.content != ContentMode.movies;
    Widget toggle(String title, bool value, ValueChanged<bool> save) =>
        PageSwitch(
          title: title,
          value: value,
          isTV: isTV,
          onChanged: (value) {
            save(value);
            onChanged();
          },
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (anime) ...[
          AppSegmented<bool>(
            options: const [(false, 'Subtitles'), (true, 'Dubbed')],
            selected: answers.dubbed,
            isTV: isTV,
            expand: !isTV,
            onChanged: (value) {
              answers.dubbed = value;
              onChanged();
            },
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        FrameOutdent(
          by: isTV && !isDesktop ? 7 : 23,
          child: AppRow(
            title: 'Subtitle language',
            value: language,
            isTV: isTV,
            onTap: () async {
              final picked = await chooseValue(
                context,
                'Subtitle language',
                subtitleLanguages.keys.toList(),
                selected: language,
              );
              final value = subtitleLanguages[picked];
              if (value == null) return;
              answers.subtitles = value;
              onChanged();
            },
          ),
        ),
        toggle(
          'Skip openings and endings',
          answers.skips,
          (value) => answers.skips = value,
        ),
        if (anime && notificationSettingsShown(isTV))
          toggle(
            'Tell me about new episodes',
            answers.alerts,
            (value) => answers.alerts = value,
          ),
        if (isDesktop)
          toggle(
            'Show in Discord what I watch',
            answers.discord,
            (value) => answers.discord = value,
          ),
        toggle(
          'Ask for a score at the end',
          answers.score,
          (value) => answers.score = value,
        ),
      ],
    );
  }
}
