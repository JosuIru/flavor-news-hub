import 'package:flutter/material.dart';
import 'package:flavor_news_hub/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/preferences_provider.dart';
import '../data/actualizaciones_provider.dart';
import 'instalador_actualizacion.dart';

/// Widget invisible que dispara un diálogo cuando el backend anuncia
/// una actualización del APK. Se monta cerca del root de la app para
/// que la detección sea temprana. Mientras se resuelve el provider no
/// hace nada (el AsyncValue.loading queda en silencio).
///
/// Flujo al pulsar "Actualizar":
///  1. Descarga el APK a cacheDir (path_provider.getTemporaryDirectory).
///  2. Lanza el instalador del sistema vía FileProvider + open_filex.
///  3. Android pide confirmación al usuario (no se puede saltar fuera
///     de Google Play) y continúa la instalación.
///
/// Fallback: si la descarga o el instalador fallan, abre la URL en
/// navegador externo (flujo antiguo). Así nunca nos quedamos sin
/// camino para actualizar.
class AvisoActualizacion extends ConsumerStatefulWidget {
  const AvisoActualizacion({required this.child, super.key});
  final Widget child;

  @override
  ConsumerState<AvisoActualizacion> createState() => _EstadoAvisoActualizacion();
}

class _EstadoAvisoActualizacion extends ConsumerState<AvisoActualizacion> {
  bool _mostrado = false;

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<EstadoActualizacion>>(actualizacionProvider(false),
        (prev, next) {
      next.whenData((estado) {
        if (!estado.hayActualizacion || _mostrado || !mounted) return;
        _mostrado = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _mostrarDialogo(context, ref, estado);
        });
      });
    });
    return widget.child;
  }

  Future<void> _mostrarDialogo(
    BuildContext context,
    WidgetRef ref,
    EstadoActualizacion estado,
  ) async {
    final textos = AppLocalizations.of(context);
    final urlDescarga = estado.urlDescarga ?? '';
    final changelog = (estado.changelog ?? '').trim();
    await showDialog<void>(
      context: context,
      barrierDismissible: !estado.esObligatoria,
      builder: (ctx) => AlertDialog(
        title: Text(textos.updateTitle(estado.versionRemota ?? '')),
        content: SingleChildScrollView(
          child: Text(
            changelog.isEmpty ? textos.updateBodyGeneric : changelog,
          ),
        ),
        actions: [
          if (!estado.esObligatoria)
            TextButton(
              onPressed: () {
                final version = estado.versionRemota;
                if (version != null && version.isNotEmpty) {
                  final prefs = ref.read(sharedPreferencesProvider);
                  descartarActualizacion(prefs, version);
                }
                Navigator.of(ctx).pop();
              },
              child: Text(textos.updateDismiss),
            ),
          FilledButton.icon(
            icon: const Icon(Icons.download),
            label: Text(textos.updateDownload),
            onPressed: () async {
              Navigator.of(ctx).pop();
              if (urlDescarga.isEmpty) return;
              await descargarEInstalarActualizacion(
                context: context,
                ref: ref,
                url: urlDescarga,
                version: estado.versionRemota ?? '',
                textos: textos,
              );
            },
          ),
        ],
      ),
    );
  }
}
