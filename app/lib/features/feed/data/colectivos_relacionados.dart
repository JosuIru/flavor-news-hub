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
///
/// [slugsDestacados] son las temáticas de las que de verdad habla el
/// titular (ver [temasDeLosQueHabla]); cuentan el triple que las que la
/// noticia sólo hereda de su medio.
List<ColectivoRelacionado> ordenarColectivosRelacionados({
  required List<Collective> candidatos,
  required Set<String> slugsDelItem,
  required String territorioDelMedio,
  Set<String> slugsDestacados = const {},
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
      math.log(1 + candidatos.length / (frecuencia[slug] ?? candidatos.length)) *
      (slugsDestacados.contains(slug) ? 3 : 1);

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

/// De las temáticas que la noticia hereda de su medio, cuáles aparecen
/// de verdad en el titular o la entradilla.
///
/// Las noticias no se etiquetan una a una: reciben todas las temáticas
/// del medio que las publica. Buscar unas pocas palabras clave por
/// temática no es una clasificación, pero basta para que una noticia
/// sobre un desahucio enseñe primero a quien trabaja vivienda. Si no
/// casa ninguna, el conjunto queda vacío y el orden es el de siempre.
Set<String> temasDeLosQueHabla({
  required String texto,
  required Set<String> slugsDelItem,
}) {
  if (texto.isEmpty || slugsDelItem.isEmpty) return const {};
  final limpio = normalizarParaBusqueda(texto.replaceAll(RegExp(r'<[^>]*>'), ' '))
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  final relleno = ' $limpio ';
  return {
    for (final slug in slugsDelItem)
      if ((_raicesPorTema[slug] ?? const <String>[]).any((raiz) => relleno.contains(' $raiz')))
        slug,
  };
}

/// Comienzos de palabra (sin tildes, en minúsculas) que delatan cada
/// temática en castellano, euskera, catalán y gallego. Cortas a
/// propósito para cubrir plurales y derivados.
const _raicesPorTema = <String, List<String>>{
  'vivienda': [
    'viviend', 'alquiler', 'desahuci', 'inquilin', 'hipotec', 'okupa', 'habitatge',
    'lloguer', 'desnona', 'etxebizitz', 'alokairu', 'etxegabetz', 'vivenda', 'aluguer',
    'despexo',
  ],
  'feminismos': [
    'feminis', 'machis', 'patriarca', 'aborto', 'feminicid', 'violencia de genero',
    'lgtb', 'transfob', 'homofob', 'matxis', 'masclis', 'emakume',
  ],
  'ecologismo': [
    'ecolog', 'clima', 'medioambient', 'medio ambiente', 'contamina', 'renovable',
    'eolic', 'biodiversidad', 'vertido', 'vertedero', 'incinerador', 'macrogranja',
    'mineria', 'ekolog', 'klima', 'ingurumen',
  ],
  'migraciones': [
    'migra', 'refugiad', 'asilo', 'frontera', 'deportaci', 'patera', 'extranjeria',
    'errefuxiatu', 'muga', 'estrangeria',
  ],
  'antirracismo': ['racis', 'xenofob', 'islamofob', 'antigitan', 'arrazakeri', 'arrazis'],
  'laboral': [
    'huelga', 'sindic', 'despid', 'trabajador', 'laboral', 'salari', 'convenio',
    'precari', 'plantilla', 'vaga general', 'vaguista', 'treballador', 'greba', 'langile', 'folga',
    'traballador',
  ],
  'memoria-historica': [
    'franquis', 'memoria historica', 'memoria democratica', 'fosa', 'exhuma',
    'represaliad', 'guerra civil', 'dictadura', 'frankis', 'memoria historiko',
  ],
  'internacional': [
    'palestin', 'gaza', 'israel', 'cisjordania', 'ucrania', 'sahara', 'kurd', 'liban',
    'venezuela', 'cuba', 'imperialis', 'otan', 'genocid',
  ],
  'alimentacion': ['alimenta', 'agroecolog', 'huert', 'comedor', 'elikadur', 'elikagai'],
  'rural': [
    'rural', 'campesin', 'agricult', 'ganader', 'despoblaci', 'baserri', 'nekazari',
    'labreg', 'pagesi',
  ],
  'educacion': [
    'educa', 'escuela', 'universi', 'estudiant', 'docente', 'profesor', 'alumn',
    'hezkuntz', 'ikasle', 'eskola', 'ensino',
  ],
  'cultura': [
    'cultur', 'libro', 'cine', 'teatro', 'music', 'festival', 'literatur', 'poesia',
    'exposicion', 'kultur', 'liburu', 'antzerki', 'musika', 'llibre',
  ],
  'juventud': ['juven', 'joven', 'gazte', 'xuvent', 'mocidade', 'jove'],
  'cuidados': [
    'cuidados', 'dependencia', 'residencias', 'sanidad', 'salud mental', 'zaintza',
    'osasun', 'sanitat',
  ],
  'economia-social': ['cooperativ', 'economia social', 'economia solidaria', 'kooperatib'],
  'derechos-civiles': [
    'represion', 'detenid', 'detencion', 'ley mordaza', 'libertad de expresion',
    'derechos humanos', 'tortura', 'presos', 'carcel', 'polic', 'absuel', 'errepresio',
    'atxilo', 'eskubide', 'drets humans', 'espionaje',
  ],
  'tecnologia-soberana': [
    'software libre', 'privacidad', 'vigilancia', 'algoritm', 'inteligencia artificial',
    'datos personales', 'ciberseguridad',
  ],
};
