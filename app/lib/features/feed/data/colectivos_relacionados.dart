import 'dart:math' as math;

import '../../../core/models/collective.dart';
import '../../../core/utils/normalizacion_texto.dart';

/// Un colectivo del bloque "¿Quién se organiza sobre esto?" junto con
/// las temáticas que comparte con la noticia, para poder enseñar por
/// qué aparece.
class ColectivoRelacionado {
  const ColectivoRelacionado(this.colectivo, this.temasEnComun);

  final Collective colectivo;

  /// Nombres de las temáticas compartidas, la más específica primero.
  final List<String> temasEnComun;
}

/// Ordena los candidatos por afinidad con la noticia y se queda con los
/// [limite] mejores.
///
/// La API devuelve cualquier colectivo que comparta al menos una
/// temática, por orden alfabético. Como las noticias heredan todas las
/// temáticas de su medio y algunas son muy amplias (la mitad del
/// directorio es «derechos civiles»), sin reordenar salían siempre los
/// mismos nombres del principio del abecedario. Aquí pesa más compartir
/// una temática poco frecuente que una muy común, y a igualdad temática
/// gana el colectivo del mismo territorio que el medio.
List<ColectivoRelacionado> ordenarColectivosRelacionados({
  required List<Collective> candidatos,
  required Set<String> slugsDelItem,
  required String territorioDelMedio,
  int limite = 5,
}) {
  if (candidatos.isEmpty || slugsDelItem.isEmpty) return const [];

  final frecuencia = <String, int>{};
  for (final colectivo in candidatos) {
    for (final slug in colectivo.topics.map((t) => t.slug).toSet()) {
      if (slugsDelItem.contains(slug)) {
        frecuencia[slug] = (frecuencia[slug] ?? 0) + 1;
      }
    }
  }
  double peso(String slug) =>
      math.log(1 + candidatos.length / (frecuencia[slug] ?? candidatos.length));

  final puntuados = <(double, ColectivoRelacionado)>[];
  for (final colectivo in candidatos) {
    final compartidas = <String, String>{
      for (final tema in colectivo.topics)
        if (slugsDelItem.contains(tema.slug)) tema.slug: tema.name,
    };
    if (compartidas.isEmpty) continue;
    final slugsPorPeso = compartidas.keys.toList()
      ..sort((a, b) => peso(b).compareTo(peso(a)));
    var puntos = slugsPorPeso.fold<double>(0, (suma, slug) => suma + peso(slug));
    if (_mismoTerritorio(colectivo.territory, territorioDelMedio)) puntos *= 1.5;
    puntuados.add((
      puntos,
      ColectivoRelacionado(
        colectivo,
        [for (final slug in slugsPorPeso) compartidas[slug]!],
      ),
    ));
  }
  puntuados.sort((a, b) {
    final porPuntos = b.$1.compareTo(a.$1);
    if (porPuntos != 0) return porPuntos;
    return a.$2.colectivo.name.toLowerCase().compareTo(b.$2.colectivo.name.toLowerCase());
  });
  return [for (final par in puntuados.take(limite)) par.$2];
}

bool _mismoTerritorio(String a, String b) {
  final na = normalizarParaBusqueda(a).trim();
  final nb = normalizarParaBusqueda(b).trim();
  if (na.isEmpty || nb.isEmpty) return false;
  return na == nb || na.contains(nb) || nb.contains(na);
}
