import 'dart:async';

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'app/services.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'fr_FR';
  await initializeDateFormatting('fr_FR');
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Fluent Emoji'], await rootBundle.loadString('assets/dessins/LICENSE.txt'));
  });
  runApp(const _Bootstrap());
}

/// Ouvre la base de données puis lance l'application ; affiche une erreur
/// lisible si le démarrage échoue (au lieu d'un écran blanc).
class _Bootstrap extends StatefulWidget {
  const _Bootstrap();
  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  AppServices? _services;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final s = await AppServices.create();
      setState(() => _services = s);
      unawaited(s.startDrive().catchError((Object e) => debugPrint('Google Drive : $e')));
      // Le reste concerne les fichiers et les versions installées.
      if (kIsWeb) return;
      unawaited(s.backup.autoBackupIfDue().catchError((Object e) => debugPrint('Sauvegarde auto : $e')));
      if (s.sync.enabled) unawaited(s.sync.start());
      unawaited(s.updates.startup().catchError((Object e) {
        debugPrint('Mises à jour : $e');
        return false;
      }));
    } catch (e, st) {
      debugPrint('$e\n$st');
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _services;
    if (s != null) {
      return ProviderScope(
        overrides: [servicesProvider.overrideWithValue(s)],
        child: const MijoteApp(),
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: _error == null
              ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline_rounded, size: 40),
                    const SizedBox(height: 16),
                    const Text('Clairemomix n\'a pas pu démarrer', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Text('$_error', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: () {
                      setState(() => _error = null);
                      _start();
                    }, child: const Text('Réessayer')),
                  ]),
                ),
        ),
      ),
    );
  }
}
