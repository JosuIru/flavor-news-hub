import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flavor_news_hub/features/music/presentation/tarjeta_ravero.dart';
import 'package:flavor_news_hub/l10n/app_localizations.dart';

void main() {
  const canal = MethodChannel('plugins.flutter.io/url_launcher');

  Future<void> montar(WidgetTester tester, {String idioma = 'es', double escala = 1}) {
    return tester.pumpWidget(
      MaterialApp(
        locale: Locale(idioma),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(escala)),
          child: Scaffold(body: ListView(children: const [TarjetaRavero()])),
        ),
      ),
    );
  }

  testWidgets('cada acceso abre su página de Ravero fuera de la app', (tester) async {
    final llamadas = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, (llamada) async {
      llamadas.add(llamada);
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, null),
    );

    await montar(tester);
    for (final etiqueta in ['Escuchar', 'Crear', 'Tu canción']) {
      await tester.tap(find.text(etiqueta));
      await tester.pump();
    }

    final aperturas = llamadas.where((l) => l.method == 'launch').toList();
    expect(
      aperturas.map((l) => (l.arguments as Map)['url']),
      [urlRaveroEscuchar, urlRaveroCrear, urlRaveroTuCancion],
    );
    expect(aperturas.every((l) => (l.arguments as Map)['useWebView'] == false), isTrue);
  });

  testWidgets('cabe en pantalla estrecha con texto grande en todos los idiomas', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await montar(tester, idioma: locale.languageCode, escala: 2);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: locale.languageCode);
    }
  });
}
