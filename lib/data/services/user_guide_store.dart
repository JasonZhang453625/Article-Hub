import 'package:hive/hive.dart';

/// Device-local guide visibility; never part of the knowledge vault or sync.
class UserGuideStore {
  static const boxName = 'user_guide';

  static Future<void> initialize({required bool isNewInstall}) async {
    final box = await Hive.openBox<bool>(boxName);
    if (!box.containsKey('visible')) {
      await box.put('visible', isNewInstall);
    }
  }

  static Future<bool> isVisible() async =>
      (await Hive.openBox<bool>(boxName)).get('visible', defaultValue: false)!;

  static Future<void> dismiss() async =>
      (await Hive.openBox<bool>(boxName)).put('visible', false);
}
