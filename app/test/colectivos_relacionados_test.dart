import 'package:flavor_news_hub/core/models/collective.dart';
import 'package:flavor_news_hub/core/models/topic.dart';
import 'package:flavor_news_hub/features/feed/data/colectivos_relacionados.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var siguienteId = 1;
  Collective colectivo(String nombre, List<String> slugs, {String territorio = ''}) {
    return Collective(
      id: siguienteId++,
      slug: nombre.toLowerCase(),
      name: nombre,
      territory: territorio,
      topics: [
        for (final slug in slugs) Topic(id: slug.hashCode, name: 'Tema $slug', slug: slug),
      ],
    );
  }

  List<String> nombres(List<ColectivoRelacionado> lista) =>
      [for (final r in lista) r.colectivo.name];

  test('una temática poco frecuente pesa más que una muy común', () {
    final candidatos = [
      colectivo('Aaa', ['derechos-civiles']),
      colectivo('Bbb', ['derechos-civiles']),
      colectivo('Ccc', ['derechos-civiles']),
      colectivo('Zzz', ['vivienda']),
    ];
    final orden = ordenarColectivosRelacionados(
      candidatos: candidatos,
      slugsDelItem: {'derechos-civiles', 'vivienda'},
      territorioDelMedio: '',
    );
    expect(nombres(orden).first, 'Zzz');
  });

  test('compartir más temáticas sube puestos y no depende del abecedario', () {
    final candidatos = [
      colectivo('Aaa', ['cultura']),
      colectivo('Mmm', ['cultura', 'feminismos']),
      colectivo('Bbb', ['feminismos']),
    ];
    final orden = ordenarColectivosRelacionados(
      candidatos: candidatos,
      slugsDelItem: {'cultura', 'feminismos'},
      territorioDelMedio: '',
    );
    expect(nombres(orden).first, 'Mmm');
  });

  test('a igualdad temática gana el del territorio del medio', () {
    final candidatos = [
      colectivo('Aaa', ['vivienda'], territorio: 'Madrid'),
      colectivo('Bbb', ['vivienda'], territorio: 'Euskal Herria'),
    ];
    final orden = ordenarColectivosRelacionados(
      candidatos: candidatos,
      slugsDelItem: {'vivienda'},
      territorioDelMedio: 'euskal herria',
    );
    expect(nombres(orden), ['Bbb', 'Aaa']);
  });

  test('sólo enseña las temáticas en común, la más específica primero', () {
    final candidatos = [
      colectivo('Aaa', ['juventud', 'derechos-civiles', 'vivienda']),
      colectivo('Bbb', ['derechos-civiles']),
      colectivo('Ccc', ['derechos-civiles']),
    ];
    final orden = ordenarColectivosRelacionados(
      candidatos: candidatos,
      slugsDelItem: {'derechos-civiles', 'vivienda'},
      territorioDelMedio: '',
    );
    expect(orden.first.temasEnComun, ['Tema vivienda', 'Tema derechos-civiles']);
  });

  test('descarta a quien no comparte ninguna y respeta el límite', () {
    final candidatos = [
      colectivo('Aaa', ['rural']),
      for (var i = 0; i < 8; i++) colectivo('C$i', ['vivienda']),
    ];
    final orden = ordenarColectivosRelacionados(
      candidatos: candidatos,
      slugsDelItem: {'vivienda'},
      territorioDelMedio: '',
    );
    expect(orden, hasLength(5));
    expect(nombres(orden), isNot(contains('Aaa')));
  });

  test('sin temáticas en la noticia no hay relacionados', () {
    expect(
      ordenarColectivosRelacionados(
        candidatos: [colectivo('Aaa', ['vivienda'])],
        slugsDelItem: {},
        territorioDelMedio: '',
      ),
      isEmpty,
    );
  });

  group('temasDeLosQueHabla', () {
    const heredados = {'vivienda', 'cultura', 'feminismos', 'derechos-civiles'};

    test('detecta la temática del titular con tildes, plurales y HTML', () {
      expect(
        temasDeLosQueHabla(
          texto: 'Paran un <b>DESAHUCIO</b> en Vallecas: «la vivienda es un derecho»',
          slugsDelItem: heredados,
        ),
        {'vivienda'},
      );
      expect(
        temasDeLosQueHabla(texto: 'Etxebizitzaren aldeko manifestazioa', slugsDelItem: heredados),
        {'vivienda'},
      );
    });

    test('sólo mira comienzos de palabra y temáticas que la noticia tiene', () {
      expect(
        temasDeLosQueHabla(texto: 'Una oficina nueva en el barrio', slugsDelItem: heredados),
        isEmpty,
      );
      expect(
        temasDeLosQueHabla(texto: 'Huelga indefinida en el metal', slugsDelItem: heredados),
        isEmpty,
      );
    });

    test('la temática del titular manda sobre una heredada más rara', () {
      final candidatos = [
        colectivo('Raro', ['juventud']),
        colectivo('Casa1', ['vivienda']),
        colectivo('Casa2', ['vivienda']),
        colectivo('Casa3', ['vivienda']),
      ];
      final orden = ordenarColectivosRelacionados(
        candidatos: candidatos,
        slugsDelItem: {'juventud', 'vivienda'},
        slugsDestacados: {'vivienda'},
        territorioDelMedio: '',
      );
      expect(nombres(orden).last, 'Raro');
    });
  });
}
