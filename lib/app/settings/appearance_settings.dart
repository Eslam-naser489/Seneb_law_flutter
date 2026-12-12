import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../l10n/app_localizations.dart';

class AppearanceSettings extends ChangeNotifier {
  AppearanceSettings({this.file});

  static AppearanceSettings current = AppearanceSettings();

  final File? file;
  Locale _locale = const Locale('ar');
  ThemeMode _themeMode = ThemeMode.light;
  bool _saving = false;

  static const locales = [Locale('ar'), Locale('en')];
  static const delegates = [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  Locale get locale => _locale;
  ThemeMode get themeMode => _themeMode;
  bool get saving => _saving;

  Future<void> load() async {
    final file = this.file;
    if (file == null) return;
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map<String, dynamic>) {
        _locale = data['language'] == 'en' ? locales[1] : locales[0];
        _themeMode = data['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light;
      }
    } on FileSystemException {
      return;
    } on FormatException {
      return;
    }
  }

  Future<void> update({Locale? locale, ThemeMode? themeMode}) async {
    if (_saving) return;
    final nextLocale = locale ?? _locale;
    final nextMode = themeMode ?? _themeMode;
    if (nextLocale == _locale && nextMode == _themeMode) return;

    _saving = true;
    notifyListeners();
    try {
      final file = this.file;
      if (file != null) {
        final pending = File('${file.path}.tmp');
        await pending.writeAsString(
          jsonEncode({
            'language': nextLocale.languageCode,
            'theme': nextMode.name,
          }),
          flush: true,
        );
        await pending.rename(file.path);
      }
      _locale = nextLocale;
      _themeMode = nextMode;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}

extension InterfaceLanguage on BuildContext {
  String bilingual(String arabic, String english) =>
      AppLocalizations.of(this)?.localeName == 'en' ? english : arabic;
}
