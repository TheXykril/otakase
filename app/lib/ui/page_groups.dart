// The pages under More that share one place: accounts with profiles, the
// schedule with the new season, everything done with friends, and the news
// with its settings.
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/movies.dart' show ContentMode, contentModeOf;
import '../data/tv_remote.dart' show RemotePairCode;
import '../desktop/desktop_core.dart' show isDesktop;
import '../services.dart';
import '../words/words.dart';
import 'catalog_pages.dart';
import 'components.dart';
import 'lit_windows_page.dart';
import 'more_page.dart' show AccountsPage;
import 'movies_pages.dart' show openTitle, titleCardsOf;
import 'notices_page.dart';
import 'profiles_page.dart';
import 'red_thread_page.dart';
import 'red_thread_tv.dart';
import 'season_page.dart';
import 'settings.dart';
import 'show_page.dart';
import 'top_line.dart';
import 'watch_party_page.dart';

Future<void> _open(BuildContext context, Widget page) =>
    Navigator.push(context, OtakaseRoute<void>(builder: (_) => page));

Future<void> openAccounts(
  BuildContext context,
  AppServices services,
  bool isTV,
) => openSubPage<void>(
  context,
  PageTabs([
    PageTab(
      tr('Accounts'),
      '帳',
      (_) => AccountsPage(services: services, isTV: isTV),
    ),
    if (services.profiles case final manager?)
      PageTab(tr('Profiles'), '人', (_) => ProfilesPage(manager: manager)),
  ]),
  isTV: isTV,
);

/// Whether the new anime of the season has a page: not for those who only
/// watch films and series.
bool seasonShown(AppServices services) =>
    contentModeOf(services.store) != ContentMode.movies;

/// Schedule shows anime airing, and the viewer's series once movies &
/// shows are on and Trakt is signed in.
bool scheduleShown(AppServices services) =>
    seasonShown(services) || services.trakt.signedIn;

/// The airing schedule, or with [season] the new anime beside it.
Future<void> openSchedule(
  BuildContext context,
  AppServices services,
  bool isTV, {
  bool season = false,
}) => _open(
  context,
  PageTabs(first: season ? 1 : 0, [
    PageTab(
      tr('Schedule'),
      '暦',
      titled: isDesktop,
      (context) => Scaffold(
        appBar: PageBar(isTV: isTV),
        body: SchedulePage(
          services: services,
          isTV: isTV,
          onOpen: (a) {
            // Series rows open their own page.
            if (titleCardsOf(services).title(a) case final title?) {
              unawaited(openTitle(context, services, title, isTV));
              return;
            }
            unawaited(
              _open(
                context,
                ShowPage(services: services, anime: a, isTV: isTV),
              ),
            );
          },
        ),
      ),
    ),
    if (seasonShown(services))
      PageTab(
        tr('In season'),
        '旬',
        titled: true,
        (_) => SeasonPage(services: services, isTV: isTV),
      ),
  ]),
);

/// What friends do together. The order is that of the tabs.
enum Together { parties, windows, thread }

/// [invite] is a watch party's, [friend] a friend's code and [tv] a TV's code,
/// each from a link.
Future<void> openTogether(
  BuildContext context,
  AppServices services,
  bool isTV, {
  Together first = Together.parties,
  String? invite,
  String? friend,
  RemotePairCode? tv,
}) => _open(
  context,
  ListenableBuilder(
    listenable: services.litWindows,
    builder: (_, _) => PageTabs(first: first.index, [
      PageTab(
        tr('Watch parties'),
        '宴',
        (_) => WatchPartiesPage(services: services, isTV: isTV, invite: invite),
      ),
      PageTab(tr('Lit windows'), '灯', waiting: services.litWindows.asking > 0, (
        _,
      ) {
        // Coming back to the tab doesn't ask again.
        final code = friend;
        friend = null;
        return LitWindowsPage(services: services, isTV: isTV, code: code);
      }),
      PageTab(
        tr('Pick together'),
        '縁',
        (_) => isTV
            ? ThreadTVPage(services: services)
            : RedThreadPage(services: services, pairCode: tv),
      ),
    ]),
  ),
);

Future<void> openNotices(
  BuildContext context,
  AppServices services,
  bool isTV,
) => openSubPage<void>(
  context,
  PageTabs([
    PageTab(
      tr('News'),
      '報',
      (_) => NoticesPage(services: services, isTV: isTV),
    ),
    if (notificationSettingsShown)
      PageTab(
        tr('Settings'),
        '設',
        (_) => SettingsPage(
          services: services,
          isTV: isTV,
          section: 'Notifications',
        ),
      ),
  ]),
  isTV: isTV,
  label: tr('Notifications'),
);
