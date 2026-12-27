import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flavor_news_hub/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/api_provider.dart';
import '../data/actualizaciones_provider.dart';

// Flujo OTA compartido por el diálogo automático (`AvisoActualizacion`)
// y por el botón "Comprobar actualizaciones" de Ajustes: ambos descargan
// el APK dentro de la app y lanzan el instalador del sistema, en vez de
// mandar al usuario a la página de la release en el navegador.

/// Descarga el APK y lanza el instalador. En iOS / desktop no aplica
/// — abrimos la URL en navegador. Si la descarga falla por red, también
/// caemos al navegador para no dejar al usuario sin camino.
Future<void> descargarEInstalarActualizacion({
  required BuildContext context,
  required WidgetRef ref,
  required String url,
  required String version,
  required AppLocalizations textos,
}) async {
  if (!Platform.isAndroid) {
    await _abrirEnNavegador(url);
    return;
  }

  final progresoController = ValueNotifier<double?>(0.0);

  final dialogoProgreso = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(textos.updateDownloadingTitle),
      content: ValueListenableBuilder<double?>(
        valueListenable: progresoController,
        builder: (_, valor, __) => SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LinearProgressIndicator(value: valor),
              const SizedBox(height: 12),
              Text(
                valor == null
                    ? textos.updateDownloadingIndeterminate
                    : '${((valor) * 100).round()} %',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  File? apk;
  try {
    apk = await _descargarAPK(
      ref: ref,
      url: url,
      version: version,
      onProgreso: (recibido, total) {
        if (total > 0) {
          progresoController.value = recibido / total;
        } else {
          progresoController.value = null;
        }
      },
    );
  } catch (e) {
    debugPrint('[Actualizaciones] descarga falló: $e');
  }

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }
  await dialogoProgreso;
  progresoController.dispose();

  if (apk == null) {
    if (context.mounted) {
      _mostrarSnack(context, textos.updateDownloadFallback);
    }
    await _abrirEnNavegador(url);
    return;
  }

  final resultado = await OpenFilex.open(
    apk.path,
    type: 'application/vnd.android.package-archive',
  );
  if (resultado.type != ResultType.done) {
    debugPrint(
      '[Actualizaciones] OpenFilex error: '
      '${resultado.type} — ${resultado.message}',
    );
    if (context.mounted) {
      _mostrarSnack(context, textos.updateInstallFallback);
    }
    await _abrirEnNavegador(url);
  }
  // Nota: si Android niega `REQUEST_INSTALL_PACKAGES` al usuario, el
  // intent lo redirige a Ajustes → "Instalar aplicaciones desconocidas".
  // Tras permitir, volverá aquí y open_filex se resolverá en un
  // siguiente intento — no nos toca gestionarlo.
}

Future<File> _descargarAPK({
  required WidgetRef ref,
  required String url,
  required String version,
  required void Function(int recibido, int total) onProgreso,
}) async {
  // Re-validamos la URL antes de descargar — la respuesta del backend
  // pudo haberse cacheado en SharedPreferences antes de que la
  // validación se introdujera, o un downgrade podría haber pasado.
  if (!urlDescargaParecesegura(url)) {
    throw Exception('URL descarga rechazada por validación: $url');
  }
  final cliente = ref.read(httpClientProvider);
  final dirCache = await getTemporaryDirectory();
  // Versión en el nombre para que descargas antiguas no "se acumulen"
  // indistinguibles; si existe una con el mismo nombre, la sobrescribimos.
  final sufijo = version.isEmpty ? 'latest' : version.replaceAll('/', '_');
  final ruta = '${dirCache.path}/flavor-news-hub-$sufijo.apk';
  final archivo = File(ruta);
  if (await archivo.exists()) {
    await archivo.delete();
  }

  final peticion = http.Request('GET', Uri.parse(url));
  final respuesta = await cliente.send(peticion);
  if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
    throw Exception('HTTP ${respuesta.statusCode}');
  }
  final total = respuesta.contentLength ?? 0;
  int recibido = 0;
  final sink = archivo.openWrite();
  // Timeout total de la descarga: con conexión lenta (200 KB/s) un APK
  // de 30 MB tarda ~2.5 min. Damos 5 min como margen razonable. Sin
  // este límite, una conexión que se quedaba abierta pero sin tráfico
  // mantenía el `listen` en flight indefinidamente — el usuario veía
  // el diálogo de progreso congelado y los bytes descargados se iban
  // acumulando en cacheDir sin terminar nunca.
  const timeoutDescarga = Duration(minutes: 5);
  try {
    await respuesta.stream.listen((chunk) {
      recibido += chunk.length;
      sink.add(chunk);
      onProgreso(recibido, total);
    }).asFuture<void>().timeout(timeoutDescarga);
  } on TimeoutException {
    await sink.flush();
    await sink.close();
    // Borramos el archivo parcial: dejarlo en cacheDir confunde al
    // siguiente intento (`exists` true → `delete` antes de descargar
    // — funciona, pero el espacio queda ocupado mientras tanto).
    try {
      if (await archivo.exists()) await archivo.delete();
    } catch (_) {}
    throw Exception('Descarga del APK excedió ${timeoutDescarga.inMinutes} min');
  }
  await sink.flush();
  await sink.close();
  return archivo;
}

Future<void> _abrirEnNavegador(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

void _mostrarSnack(BuildContext context, String mensaje) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(mensaje)));
}
