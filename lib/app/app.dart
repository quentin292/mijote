import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../core/theme/app_theme.dart';
import '../import/platform.dart';
import 'providers.dart';
import 'router.dart';
import 'update_overlay.dart';

class MijoteApp extends ConsumerStatefulWidget {
  const MijoteApp({super.key});
  @override
  ConsumerState<MijoteApp> createState() => _MijoteAppState();
}

class _MijoteAppState extends ConsumerState<MijoteApp> with WidgetsBindingObserver {
  StreamSubscription<dynamic>? _shareSub;
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenIncoming();
  }

  /// Liens reçus : menu Partager (Android/iOS) ou lien « mijote://importer?url=… ».
  void _listenIncoming() {
    if (kIsWeb) return;
    try {
      _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen(_onShared, onError: (_) {});
      ReceiveSharingIntent.instance.getInitialMedia().then((files) {
        _onShared(files);
        ReceiveSharingIntent.instance.reset();
      }).catchError((_) {});
    } catch (_) {
      // Plateforme sans menu de partage (Windows, macOS).
    }
    try {
      final links = AppLinks();
      _linkSub = links.uriLinkStream.listen(_onLink, onError: (_) {});
    } catch (_) {}
  }

  void _onShared(List<SharedMediaFile> files) {
    for (final f in files) {
      final url = extractUrl(f.path) ?? extractUrl(f.message ?? '');
      if (url != null) {
        _openImport(url);
        return;
      }
    }
  }

  void _onLink(Uri uri) {
    if (uri.scheme != 'mijote') return;
    final url = uri.queryParameters['url'];
    if (url != null && extractUrl(url) != null) _openImport(url);
  }

  void _openImport(String url) {
    appRouter.push('/importer?url=${Uri.encodeComponent(url)}&auto=1');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final sync = ref.read(servicesProvider).sync;
    if (state == AppLifecycleState.resumed) unawaited(ref.read(servicesProvider).drive.syncNow());
    // Sur iPhone, le serveur ne tourne qu'au premier plan : on le relance au retour.
    if (state == AppLifecycleState.resumed && sync.enabled) {
      sync.start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shareSub?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(themeModeProvider);
    final palette = ref.watch(paletteProvider);
    return MaterialApp.router(
      title: 'Clairemomix',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light, palette),
      darkTheme: buildTheme(Brightness.dark, palette),
      themeMode: mode,
      themeAnimationDuration: const Duration(milliseconds: 250),
      routerConfig: appRouter,
      builder: (context, child) => Stack(children: [
        if (child != null) Positioned.fill(child: child),
        const AutoUpdateOverlay(),
      ]),
      locale: const Locale('fr', 'FR'),
      supportedLocales: const [Locale('fr', 'FR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
    );
  }
}
