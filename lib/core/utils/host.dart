/// Système sur lequel tourne l'application. `Platform` (dart:io) lève une
/// erreur dans un navigateur : ces accès-ci répondent simplement « non ».
library;

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

bool get onWindows => !kIsWeb && Platform.isWindows;
bool get onMacOS => !kIsWeb && Platform.isMacOS;
bool get onLinux => !kIsWeb && Platform.isLinux;
bool get onDesktop => onWindows || onMacOS || onLinux;
