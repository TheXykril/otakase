// Where the weather outside is taken from: the place of the connection, or
// a town that is typed in.
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/auth.dart' show LoginFailure, openWebPage;
import '../data/outside.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../services.dart';
import 'components.dart';
import 'top_line.dart';
import '../words/words.dart';
import 'tab_note.dart';

/// Where the weather comes from. The data is free as long as this shows.
String get weatherSource => tr('Weather by Open-Meteo.com');

class SkyTownPage extends StatefulWidget {
  const SkyTownPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<SkyTownPage> createState() => _SkyTownPageState();
}

class _SkyTownPageState extends State<SkyTownPage> {
  final name = TextEditingController();
  Timer? typing;
  List<Town>? found;
  bool failed = false;
  int asked = 0;
  Outside get outside => widget.services.outside;

  @override
  void dispose() {
    typing?.cancel();
    name.dispose();
    super.dispose();
  }

  Future<void> look() async {
    typing?.cancel();
    final now = ++asked;
    final wanted = name.text.trim();
    List<Town>? towns;
    var broke = false;
    if (wanted.length > 1) {
      try {
        towns = await outside.towns(wanted);
      } catch (caught) {
        logCaught('sky_town', caught);
        broke = true;
      }
    }
    if (!mounted || now != asked) return;
    setState(() {
      found = towns;
      failed = broke;
    });
  }

  void pick(Town? town) {
    outside.town = town;
    Navigator.pop(context);
  }

  Future<void> openSource() async {
    try {
      await openWebPage(Uri.parse('https://open-meteo.com/'));
    } on LoginFailure catch (caught) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        TabNote(mark: TabNote.failed, content: Text(caught.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final town = outside.town;
    Widget outdent(Widget row) =>
        FrameOutdent(by: widget.isTV && !isDesktop ? 7 : 23, child: row);
    return Scaffold(
      appBar: PageBar(isTV: widget.isTV),
      body: ListView(
        padding: pagePadding(context),
        children: [
          PageHeading(tr('Your town'), '空'),
          Text(
            tr('Home has the weather and the hour of this place.'),
            style: roleStyle(context, TextRole.body, color: muted),
          ),
          const SizedBox(height: KageSpace.s4),
          outdent(
            AppRow(
              key: const Key('town-connection'),
              title: tr('Find it from my connection'),
              subtitle: tr(
                'Only roughly, and nothing is saved. With a VPN it can be '
                'the wrong place.',
              ),
              value: town == null && outside.place.isNotEmpty
                  ? outside.place
                  : null,
              selected: town == null,
              autofocus: widget.isTV,
              isTV: widget.isTV,
              onTap: () => pick(null),
            ),
          ),
          if (town != null)
            outdent(
              AppRow(
                title: town.name,
                subtitle: town.land,
                selected: true,
                isTV: widget.isTV,
                onTap: () => pick(town),
              ),
            ),
          const SizedBox(height: KageSpace.s4),
          RemoteTextInput(
            isTV: widget.isTV,
            builder: (focus, resting) => TextField(
              key: const Key('town-name'),
              focusNode: focus,
              readOnly: resting,
              controller: name,
              maxLength: 60,
              textInputAction: TextInputAction.search,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tr('Another town'),
                counterText: '',
              ),
              onChanged: (_) {
                typing?.cancel();
                typing = Timer(KageMotion.typing, look);
              },
              onSubmitted: (_) => unawaited(look()),
            ),
          ),
          const SizedBox(height: KageSpace.s2),
          if (failed)
            Text(
              tr(
                'Towns could not be loaded. Check your connection and try again.',
              ),
              style: uiStyle(context, color: muted),
            )
          else if (found case final found?)
            if (found.isEmpty)
              Text(
                tr('No town by that name.'),
                style: uiStyle(context, color: muted),
              )
            else
              for (final town in found)
                outdent(
                  AppRow(
                    title: town.name,
                    subtitle: town.land,
                    isTV: widget.isTV,
                    onTap: () => pick(town),
                  ),
                ),
          const SizedBox(height: KageSpace.s6),
          // A TV has no browser to open it in.
          if (widget.isTV && !isDesktop)
            Text(
              '$weatherSource, CC BY 4.0',
              style: roleStyle(context, TextRole.label, color: muted),
            )
          else
            outdent(
              AppRow(
                key: const Key('weather-source'),
                title: weatherSource,
                subtitle: tr('Free weather data under the licence CC BY 4.0.'),
                external: true,
                isTV: widget.isTV,
                onTap: () => unawaited(openSource()),
              ),
            ),
        ],
      ),
    );
  }
}
