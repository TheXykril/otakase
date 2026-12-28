import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

String? tizenBrain;
void readTizenArguments(List<String> args) {}
void confirmTizenStart() {}
String? tizenDeviceName() => null;

abstract final class TizenPaths {
  static String get resource => '';
  static String get data => '';
}

abstract final class TizenCore {
  static Future<int> start(String input) => throw UnimplementedError();
  static Future<String> result(int id) => throw UnimplementedError();
  static Future<void> cancel(int id) => throw UnimplementedError();
  static Future<String> installUpdate(String input) =>
      throw UnimplementedError();
}

class TizenPlayer extends PlatformPlayer {
  TizenPlayer({super.configuration = const PlayerConfiguration()});
  Future<void> setProperty(String name, String value) async {}
}

class TizenPicture extends StatelessWidget {
  const TizenPicture(this.player, {super.key});
  final TizenPlayer player;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
