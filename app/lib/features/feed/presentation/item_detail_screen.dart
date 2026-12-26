import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flavor_news_hub/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/models/collective.dart';
import '../../../core/models/item.dart';
import '../../../core/providers/api_provider.dart';
import '../../../core/widgets/icono_ukabila.dart';
import '../data/colectivos_relacionados.dart';
import '../../history/data/historial_provider.dart';

/// El botón de "compartir" del detalle comparte el permalink del item en la
/// web de Flavor. Mientras esa web esté a medias, lo mantenemos oculto.
/// Poner a `true` para reactivarlo cuando la web sea pública.
const bool _webFlavorPublica = false;

/// Provider del detalle de un item concreto. Family por id.
///
/// Ids negativos identifican items del seed RSS o de fuentes personales:
/// no tienen endpoint en el backend, así que vamos directos a cache.
///
/// Para ids positivos pedimos al backend; si falla por red, caemos a
/// cache — así el detalle funciona también con el servidor caído.
final itemDetalleProvider = FutureProvider.autoDispose.family<Item, int>((ref, idItem) async {
  if (idItem <= 0) {
    final dao = await ref.watch(itemsLocalesDaoProvider.future);
    final cacheado = await dao.obtenerPorId(idItem);
    if (cacheado != null) return cacheado;
    throw const FlavorNewsApiException(
      statusCode: 404,
      errorCode: 'not_found_in_cache',
      message: 'El item no está cacheado localmente.',
    );
  }
  // Cache-first: si el item ya está en la BD local —lo habitual, porque el
  // feed cachea todo lo que muestra— lo servimos sin pegar a la red. El
  // detalle pinta el mismo modelo `Item` que trae la lista (`fetchItems` y
  // `fetchItem` comparten `Item.fromJson`), así que el contenido es
  // idéntico y nos ahorramos una petición por cada artículo abierto. Sólo
  // vamos a la red si el item no está cacheado (búsqueda, deep link…).
  final dao = await ref.watch(itemsLocalesDaoProvider.future);
  final cacheado = await dao.obtenerPorId(idItem);
  if (cacheado != null) return cacheado;

  final api = ref.watch(flavorNewsApiProvider);
  return api.fetchItem(idItem);
});

/// Argumentos para [colectivosRelacionadosProvider].
@immutable
class ConsultaColectivosRelacionados {
  const ConsultaColectivosRelacionados({
    required this.slugsTopicsCsv,
    required this.territorio,
    this.slugsDestacadosCsv = '',
  });

  final String slugsTopicsCsv;

  /// Temáticas de las que habla el titular, de entre las anteriores.
  final String slugsDestacadosCsv;
  final String territorio;

  @override
  bool operator ==(Object other) =>
      other is ConsultaColectivosRelacionados &&
      other.slugsTopicsCsv == slugsTopicsCsv &&
      other.slugsDestacadosCsv == slugsDestacadosCsv &&
      other.territorio == territorio;

  @override
  int get hashCode => Object.hash(slugsTopicsCsv, slugsDestacadosCsv, territorio);
}

/// Lo que enseña el bloque "¿Quién se organiza sobre esto?".
class ColectivosRelacionados {
  const ColectivosRelacionados({
    this.items = const [],
    this.porTerritorio = false,
    this.hayMas = false,
  });

  final List<ColectivoRelacionado> items;

  /// `true` si ningún colectivo comparte temática y los que se enseñan
  /// son sólo los de la zona del medio. El bloque lo dice, para no
  /// presentarlos como si trataran el tema de la noticia.
  final bool porTerritorio;
  final bool hayMas;
}

/// Colectivos relacionados con un item:
///
///  1. Por temática compartida, ordenados por afinidad (ver
///     [ordenarColectivosRelacionados]). Se piden todos los candidatos
///     —el directorio es pequeño— porque la API los da por orden
///     alfabético y quedarse con la primera página sesgaba el resultado.
///  2. Si ninguno comparte temática y el medio tiene territorio, los de
///     esa zona, marcados como tales.
final colectivosRelacionadosProvider = FutureProvider.autoDispose
    .family<ColectivosRelacionados, ConsultaColectivosRelacionados>(
  (ref, consulta) async {
    final api = ref.watch(flavorNewsApiProvider);
    if (consulta.slugsTopicsCsv.isNotEmpty) {
      final candidatos = <Collective>[];
      for (var pagina = 1; pagina <= _maxPaginasCandidatos; pagina++) {
        final lote = await api.fetchCollectives(
          topic: consulta.slugsTopicsCsv,
          page: pagina,
          perPage: 50,
        );
        candidatos.addAll(lote.items);
        if (!lote.tieneMasPaginas) break;
      }
      const limite = 5;
      final ordenados = ordenarColectivosRelacionados(
        candidatos: candidatos,
        slugsDelItem: consulta.slugsTopicsCsv.split(',').toSet(),
        territorioDelMedio: consulta.territorio,
        slugsDestacados: consulta.slugsDestacadosCsv.isEmpty
            ? const {}
            : consulta.slugsDestacadosCsv.split(',').toSet(),
        limite: limite,
      );
      if (ordenados.isNotEmpty) {
        return ColectivosRelacionados(
          items: ordenados,
          hayMas: candidatos.length > limite,
        );
      }
    }
    if (consulta.territorio.isNotEmpty) {
      final porZona = await api.fetchCollectives(
        territory: consulta.territorio,
        perPage: 5,
      );
      return ColectivosRelacionados(
        items: [for (final c in porZona.items) ColectivoRelacionado(c, const [])],
        porTerritorio: true,
        hayMas: porZona.tieneMasPaginas,
      );
    }
    return const ColectivosRelacionados();
  },
);

const _maxPaginasCandidatos = 4;

class ItemDetailScreen extends ConsumerStatefulWidget {
  const ItemDetailScreen({required this.idItem, super.key});
  final String idItem;

  @override
  ConsumerState<ItemDetailScreen> createState() => _EstadoItemDetail();
}

class _EstadoItemDetail extends ConsumerState<ItemDetailScreen> {
  bool _marcadoLeido = false;

  @override
  Widget build(BuildContext context) {
    final textos = AppLocalizations.of(context);
    final idNumerico = int.tryParse(widget.idItem) ?? 0;
    final asyncItem = ref.watch(itemDetalleProvider(idNumerico));
    final guardados = ref.watch(guardadosProvider).valueOrNull ?? const <int>{};
    final utiles = ref.watch(utilesProvider).valueOrNull ?? const <int>{};
    final estaGuardado = guardados.contains(idNumerico);
    final esUtil = utiles.contains(idNumerico);

    return Scaffold(
      appBar: AppBar(
        title: Text(textos.feedTitle),
        actions: [
          asyncItem.when(
            data: (item) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(esUtil ? Icons.lightbulb : Icons.lightbulb_outline),
                  tooltip: esUtil ? textos.itemUnmarkUseful : textos.itemMarkUseful,
                  onPressed: () => ref.read(utilesProvider.notifier).alternar(item),
                ),
                IconButton(
                  icon: Icon(estaGuardado ? Icons.bookmark : Icons.bookmark_border),
                  tooltip: estaGuardado ? textos.itemUnsave : textos.itemSave,
                  onPressed: () => ref.read(guardadosProvider.notifier).alternar(item),
                ),
              ],
            ),
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
        ],
      ),
      body: asyncItem.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorDetalle(
          error: error,
          onReintentar: () => ref.invalidate(itemDetalleProvider(idNumerico)),
        ),
        data: (item) {
          // Marca como leído al mostrar el detalle la primera vez.
          if (!_marcadoLeido) {
            _marcadoLeido = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              ref.read(leidosProvider.notifier).marcarLeido(item);
            });
          }
          return _CuerpoDetalle(item: item);
        },
      ),
    );
  }
}

class _CuerpoDetalle extends ConsumerWidget {
  const _CuerpoDetalle({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textos = AppLocalizations.of(context);
    final esquema = Theme.of(context).colorScheme;
    final localeCodigo = Localizations.localeOf(context).toLanguageTag();
    final timestampPublicacion = DateTime.tryParse(item.publishedAt);
    final fechaFormateada = timestampPublicacion != null
        ? DateFormat.yMMMMd(localeCodigo).add_Hm().format(timestampPublicacion.toLocal())
        : '';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.source != null || fechaFormateada.isNotEmpty)
            _MetaLinea(
              nombreMedio: item.source?.name,
              fechaHumana: fechaFormateada,
              onSourceTap: item.source != null
                  ? () => _abrirFichaMedio(context, item.source!.id)
                  : null,
            ),
          const SizedBox(height: 8),
          Text(
            item.title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
          ),
          const SizedBox(height: 12),
          if (item.topics.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final topic in item.topics)
                  Chip(
                    label: Text(topic.name),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          if (item.mediaUrl.isNotEmpty) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CachedNetworkImage(
                imageUrl: item.mediaUrl,
                fit: BoxFit.cover,
                // Imagen destacada del detalle: cap a 1080px de ancho.
                // Cubre pantallas xxxhdpi sin descomprimir originales
                // de 4K que algunos medios sirven y consumen ~20+ MB.
                memCacheWidth: 1080,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ],
          const SizedBox(height: 20),
          // Extracto: HTML saneado por el backend (wp_kses_post). Si ya
          // mostramos la imagen destacada arriba, quitamos las `<img>`
          // del excerpt para evitar ver dos veces la misma foto — RSS y
          // Atom suelen repetirla como primer elemento del description.
          HtmlWidget(
            _excerptSinImagenes(item.excerpt, eliminar: item.mediaUrl.isNotEmpty),
            textStyle: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.55),
            onTapUrl: (url) async {
              final uri = Uri.tryParse(url);
              if (uri == null) return false;
              return launchUrl(uri, mode: LaunchMode.externalApplication);
            },
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              if (item.originalUrl.isNotEmpty)
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.open_in_new),
                    label: Text(
                      textos.itemOpenInSource(item.source?.name ?? ''),
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _abrirUrlExterna(item.originalUrl),
                  ),
                ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: textos.itemCopyLink,
                onPressed: () async {
                  // Compartimos/copiamos el enlace del medio original. La web
                  // de Flavor (item.url) aún no es pública, así que no la
                  // filtramos: si no hay original, no hay enlace que copiar.
                  final url = item.originalUrl;
                  if (url.isEmpty) return;
                  await Clipboard.setData(ClipboardData(text: url));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(textos.itemLinkCopied)),
                    );
                  }
                },
                icon: const Icon(Icons.link),
              ),
              // Oculto hasta que la web de Flavor sea pública (ver
              // _webFlavorPublica). Al reactivarlo comparte el permalink del
              // item en Flavor (item.url).
              if (_webFlavorPublica)
                IconButton(
                  tooltip: textos.itemShare,
                  onPressed: () async {
                    final textoCompartir = item.url.isNotEmpty
                        ? '${item.title}\n${item.url}'
                        : item.title;
                    await Share.share(textoCompartir);
                  },
                  icon: const Icon(Icons.share),
                ),
            ],
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: esquema.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: esquema.outlineVariant),
            ),
            child: _BloqueOrganizing(item: item),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Future<void> _abrirUrlExterna(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _abrirFichaMedio(BuildContext context, int idSource) {
    GoRouter.of(context).push('/sources/$idSource');
  }
}

class _MetaLinea extends StatelessWidget {
  const _MetaLinea({this.nombreMedio, required this.fechaHumana, this.onSourceTap});
  final String? nombreMedio;
  final String fechaHumana;
  final VoidCallback? onSourceTap;

  @override
  Widget build(BuildContext context) {
    final colorSec = Theme.of(context).colorScheme.onSurfaceVariant;
    final estilo = Theme.of(context).textTheme.labelLarge?.copyWith(color: colorSec);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (nombreMedio != null && nombreMedio!.isNotEmpty)
          InkWell(
            onTap: onSourceTap,
            child: Text(nombreMedio!, style: estilo?.copyWith(fontWeight: FontWeight.w600)),
          ),
        if ((nombreMedio?.isNotEmpty ?? false) && fechaHumana.isNotEmpty)
          Text(' · ', style: estilo),
        if (fechaHumana.isNotEmpty) Text(fechaHumana, style: estilo),
      ],
    );
  }
}

class _BloqueOrganizing extends ConsumerWidget {
  const _BloqueOrganizing({required this.item});
  final Item item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textos = AppLocalizations.of(context);
    final slugsCsv = item.topics.map((t) => t.slug).join(',');
    // Territorio del source como fallback cuando el item no trae
    // topics: muchos feeds RSS no etiquetan, y sin esto la sección
    // queda casi siempre vacía. El territorio es señal débil pero
    // útil para que el usuario vea grupos de su zona aunque el
    // contenido del titular no les case por temática.
    final territorio = item.source?.territory ?? '';
    final asyncColectivos = ref.watch(colectivosRelacionadosProvider(
      ConsultaColectivosRelacionados(
        slugsTopicsCsv: slugsCsv,
        slugsDestacadosCsv: (temasDeLosQueHabla(
          texto: '${item.title} ${item.excerpt}',
          slugsDelItem: item.topics.map((t) => t.slug).toSet(),
        ).toList()
              ..sort())
            .join(','),
        territorio: territorio,
      ),
    ));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const IconoUkabila(size: 26),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                textos.itemOrganizingTitle,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        asyncColectivos.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (_, __) => Text(textos.itemOrganizingEmpty),
          data: (relacionados) {
            if (relacionados.items.isEmpty) {
              return Text(textos.itemOrganizingEmpty);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (relacionados.porTerritorio)
                  Text(
                    textos.itemOrganizingNearby(territorio),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                for (final relacionado in relacionados.items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      relacionado.colectivo.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _subtituloColectivo(relacionado),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        GoRouter.of(context).push('/collectives/${relacionado.colectivo.id}'),
                  ),
                if (relacionados.hayMas) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => GoRouter.of(context).go('/collectives'),
                      child: Text(textos.itemOrganizingSeeAll),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  /// Territorio y, de sus temáticas, las que comparte con la noticia:
  /// enseñar las dos primeras del colectivo, casaran o no, hacía que la
  /// etiqueta no tuviera que ver con el titular.
  String _subtituloColectivo(ColectivoRelacionado relacionado) {
    final c = relacionado.colectivo;
    final temas = relacionado.temasEnComun.isNotEmpty
        ? relacionado.temasEnComun
        : c.topics.map((t) => t.name);
    final piezas = <String>[
      if (c.territory.isNotEmpty) c.territory,
      ...temas.take(2),
    ];
    return piezas.join(' · ');
  }
}

class _ErrorDetalle extends StatelessWidget {
  const _ErrorDetalle({required this.error, required this.onReintentar});

  final Object error;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final textos = AppLocalizations.of(context);
    final apiError = error is FlavorNewsApiException ? error as FlavorNewsApiException : null;
    final mensaje = apiError?.message ?? error.toString();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 12),
            Text(mensaje, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: onReintentar,
              icon: const Icon(Icons.refresh),
              label: Text(textos.commonRetry),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quita las `<img>` del HTML del excerpt si `eliminar` es true. También
/// retira `<figure>`/`<picture>` vacíos que pueda dejar la operación.
/// Simplista a propósito: es suficiente para el caso real — los feeds
/// repiten la foto destacada como primer elemento del description.
String _excerptSinImagenes(String html, {required bool eliminar}) {
  if (!eliminar || html.isEmpty) return html;
  var salida = html.replaceAll(RegExp(r'<img[^>]*>', caseSensitive: false), '');
  salida = salida.replaceAll(
      RegExp(r'<(figure|picture)[^>]*>\s*</\1>', caseSensitive: false), '');
  return salida;
}
