import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers what the user entered between launches.
abstract final class Settings {
  static late final SharedPreferencesWithCache _prefs;

  static Future<void> load() async {
    _prefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    );
  }

  /// A text field controller that starts with the saved value, or
  /// [fallback], and saves every edit.
  static TextEditingController text(String key, String fallback) {
    final controller = TextEditingController(
      text: _prefs.getString(key) ?? fallback,
    );
    controller.addListener(() {
      if (_prefs.getString(key) != controller.text) {
        _prefs.setString(key, controller.text);
      }
    });
    return controller;
  }

  static bool flag(String key, bool fallback) =>
      _prefs.getBool(key) ?? fallback;

  static void setFlag(String key, bool value) => _prefs.setBool(key, value);
}
