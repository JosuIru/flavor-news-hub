import 'package:flutter/material.dart';
import 'package:flavor_news_hub/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

/// Radio generativa de Ravero.
const urlRaveroEscuchar = 'https://raverostudio.app/index.html?renderprobe=1';

/// Mesa de mezcla y estudio. Hace falta `renderprobe=0`: en el móvil la
/// portada de Ravero abre directamente la radio.
const urlRaveroCrear = 'https://raverostudio.app/index.html?renderprobe=0';

/// Compone una canción a partir de un nombre, una fecha o una frase.
const urlRaveroTuCancion = 'https://raverostudio.app/tu-cancion.html';

/// Acceso a Ravero Studio desde el inicio de Música.
///
/// Se abre en el navegador externo y no en un WebView: Ravero sintetiza el
/// audio en la propia página (no hay stream que dar a nuestro reproductor) y
/// carga analítica propia, que no debe ejecutarse dentro de esta app.
class TarjetaRavero extends StatelessWidget {
  const TarjetaRavero({super.key});

  @override
  Widget build(BuildContext context) {
    final textos = AppLocalizations.of(context);
    final tema = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ravero Studio',
                    style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(
                  Icons.open_in_new,
                  size: 18,
                  color: tema.colorScheme.onSurfaceVariant,
                  semanticLabel: textos.raveroOpensInBrowser,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              textos.raveroDescription,
              style: tema.textTheme.bodyMedium?.copyWith(
                color: tema.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.icon(
                  onPressed: () => _abrir(urlRaveroEscuchar),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(textos.raveroListen),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _abrir(urlRaveroCrear),
                  icon: const Icon(Icons.tune),
                  label: Text(textos.raveroCreate),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _abrir(urlRaveroTuCancion),
                  icon: const Icon(Icons.edit_note),
                  label: Text(textos.raveroYourSong),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _abrir(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}
