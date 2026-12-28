import 'finish.dart';
import 'house.dart' show Said;
import 'models.dart';

// What the ruler asks everybody, and the gates that open for the answers.

/// The most letters of a question, an answer and a wish, and how many
/// answers there can be.
const questionLetters = 80,
    answerLetters = 24,
    wishLetters = 140,
    mostAnswers = 6;

/// One answer. It has a gate with its kanji.
class Answer {
  const Answer(this.kanji, this.said, {this.own = false});

  static Answer? read(Object? json) => switch (json) {
    {'kanji': final String kanji, 'name': final String name}
        when kanji.isNotEmpty && name.isNotEmpty =>
      Answer(kanji, Said.sent(name, json['said']), own: json['own'] == true),
    _ => null,
  };

  final String kanji;
  final Said said;
  String get name => said.now;

  /// People write what they want behind it themselves.
  final bool own;

  Json toJson() => {
    'kanji': kanji,
    ...said.toSend('name'),
    if (own) 'own': true,
  };
}

class Question {
  const Question({
    required this.id,
    required this.said,
    required this.answers,
    required this.votes,
    required this.until,
    this.opened,
    this.finish = Finish.plain,
  });

  /// Null for one that can't be answered here.
  static Question? read(Object? json) {
    if (json case {
      'id': final String id,
      'text': final String text,
      'answers': final List list,
      'votes': final List votes,
      'until': final num until,
    }) {
      final answers = [for (final answer in list) ?Answer.read(answer)];
      if (answers.length < 2 ||
          answers.length != list.length ||
          answers.length != votes.length) {
        return null;
      }
      return Question(
        id: id,
        said: Said.sent(text, json['said']),
        answers: answers,
        votes: [for (final count in votes) number(count)],
        until: until.toInt(),
        opened: json['opened'] as int?,
        finish: Finish.read(json['finish']),
      );
    }
    return null;
  }

  final String id;
  final Said said;
  String get text => said.now;
  final List<Answer> answers;
  final Finish finish;

  /// How many picked each answer.
  final List<int> votes;

  /// When nobody can answer any more, in milliseconds.
  final int until;

  /// The answer whose gate the ruler opened.
  final int? opened;

  int get voters => votes.fold(0, (sum, count) => sum + count);
  int get most => votes.reduce((a, b) => a > b ? a : b);

  /// How far the gate at [i] stands open. Only the ruler opens one fully.
  double wide(int i) => votes[i] == 0 ? 0 : .88 * votes[i] / most;

  /// The share of [i] in percent.
  int percent(int i) => voters == 0 ? 0 : (votes[i] * 100 / voters).round();
}

/// A gate the ruler opened: what everybody gets next, or has now.
class OpenedGate {
  const OpenedGate({
    required this.id,
    required this.answer,
    required this.kanji,
    required this.said,
    required this.until,
    this.at = 0,
    this.ready = false,
  });

  static List<OpenedGate> readAll(Object? json) => [
    if (json is List)
      for (final gate in json)
        if (gate case {
          'id': final String id,
          'answer': final int answer,
          'kanji': final String kanji,
          'name': final String name,
          'until': final num until,
        })
          OpenedGate(
            id: id,
            answer: answer,
            kanji: kanji,
            said: Said.sent(name, gate['said']),
            at: number(gate['at']),
            until: until.toInt(),
            ready: gate['ready'] == true,
          ),
  ];

  /// The question it belongs to and which of its answers it is.
  final String id;
  final int answer;
  final String kanji;
  final Said said;
  String get name => said.now;

  /// When it was opened, and when apps opened later stop hearing of it.
  final int at, until;

  /// It is in the app now.
  final bool ready;
}

/// The kanji a gate can have, with the words that call for it, the first one its
/// name. The app's font `NotoSerifJP.ttf` holds these and no others.
const gateKanji = {
  '漫': 'Manga comic comics manhwa webtoon',
  '速': 'Fast faster speed quick quicker performance smooth',
  '色': 'Colour colours color colors theme themes dark light',
  '他': 'Other else',
  '本': 'Book books read reader reading novel novels',
  '遊': 'Game games play mmorpg rpg',
  '音': 'Music sound sounds audio song songs opening openings volume',
  '声': 'Voice voices dub dubs dubbed',
  '字': 'Text subtitle subtitles subs font letters captions',
  '画': 'Picture quality 4k video resolution sharper',
  '映': 'Film films movie movies cinema trailer trailers',
  '友': 'Friend friends together party social share follow',
  '話': 'Chat comment comments talk discuss review reviews',
  '知': 'Alert alerts notification notifications notice news reminder',
  '探': 'Search find discover filter filters',
  '選': 'Pick recommendation recommendations suggest random',
  '録': 'Stats statistics history record records year recap',
  '賞': 'Award awards badge badges trophy achievement achievements',
  '星': 'Rating ratings score scores stars favourites favorites',
  '棚': 'List lists shelf collection collections library',
  '届': 'Download downloads downloading offline',
  '雲': 'Sync cloud backup account accounts',
  '電': 'TV television remote chromecast cast casting',
  '機': 'Phone tablet device devices ios iphone widget widgets',
  '窓': 'Window windows desktop computer pc mac linux',
  '時': 'Time timer sleep clock calendar schedule',
  '夜': 'Night bedtime late',
  '鍵': 'Lock pin privacy private incognito kids',
  '絵': 'Art drawing wallpaper wallpapers avatar avatars',
  '美': 'Design look looks beautiful ui animation animations',
  '季': 'Season seasons seasonal event events',
  '祭': 'Festival party fun celebration',
  '言': 'Language languages translation lithuanian japanese english',
  '直': 'Fix fixes bug bugs repair stable stability',
  '新': 'New newest latest feature features',
  '猫': 'Cat cats pet pets mascot',
  '食': 'Food omakase sushi',
  '車': 'Car cars auto',
  '是': 'Yes yeah sure',
  '否': 'No nope never',
  '多': 'More many bigger',
  '少': 'Less fewer smaller',
};

/// The gates in turn, for answers that call for none of [gateKanji].
const plainGates = ['一', '二', '三', '四', '五', '六'];

/// Everybody's own wishes: the gate they go through and what they are
/// written under.
const ownGate = '他', wishKanji = '願';

/// Words that say little next to another one, as in "more languages".
const _vague = {'他', '新', '多', '少'};

/// The kanji for an answer called [name], or null.
String? kanjiFor(String name) {
  final words = name.toLowerCase().split(RegExp('[^a-z0-9]+'));
  final called = [
    for (final word in words)
      for (final MapEntry(key: kanji, value: calls) in gateKanji.entries)
        if (calls.toLowerCase().split(' ').contains(word)) kanji,
  ];
  return called.where((kanji) => !_vague.contains(kanji)).firstOrNull ??
      called.firstOrNull;
}
