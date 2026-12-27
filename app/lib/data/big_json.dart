import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

/// From how many bytes on reading an answer is worth a thread of its own. A
/// list of 500 shows is about a megabyte, which holds a TV's screen still for
/// a moment; most answers are far below this.
const _big = 64 * 1024;

dynamic _read(Uint8List bytes) =>
    jsonDecode(utf8.decode(bytes, allowMalformed: true));

/// The JSON in [bytes], a big one read off the thread that draws the app.
Future<dynamic> readJson(Uint8List bytes) async =>
    bytes.length < _big ? _read(bytes) : await Isolate.run(() => _read(bytes));
