// What a phone says while it saves episodes, and what Pause and Cancel in
// that notification do.
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/data/stay_awake.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'download_errors_test.dart' show FakeDownloads;
import 'site_fixture.dart' show SiteCatalog, readShows, shows;

DownloadItem file(int episode, {int parts = 0, int at = 0}) => DownloadItem(
  id: 'show:$episode',
  kind: 'show',
  title: 'Severance',
  label: 'S1E$episode',
  base: '/x/$episode',
  poster: 'cover',
  state: 'running',
  parts: parts,
  partsTotal: 100,
  created: at,
);

void main() {
  readShows();

  test('names the episode that began first, and stops them all', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    WorkNote? said;
    final app = AppServices(
      catalog: SiteCatalog(shows.first),
      store: AppStore(await SharedPreferences.getInstance()),
      core: FakeDownloads(),
      awake: StayAwake(apply: (_, work) async => said = work),
    );
    void tell(List<DownloadItem> items) {
      app.downloads.items
        ..clear()
        ..addAll(items);
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      app.downloads.notifyListeners();
    }

    tell([file(4, at: 1)]);
    expect(said!.title, 'Saving 1 episode');
    expect((said!.text, said!.percent), ('Severance S1E4', null));
    expect((said!.picture, said!.downloads), ('cover', true));

    tell([file(5, parts: 80, at: 2), file(4, parts: 41, at: 1)]);
    expect(said!.title, 'Saving 2 episodes');
    expect((said!.text, said!.percent), ('Severance S1E4, 41%', 41));

    await app.pauseDownloads();
    expect(
      [for (final d in app.downloads.items) d.state],
      ['paused', 'paused'],
    );
    expect(said, isNull, reason: 'The phone may sleep again.');

    tell([file(6)]);
    await app.cancelDownloads();
    expect(app.downloads.items, isEmpty);
    expect(said, isNull);
  });
}
