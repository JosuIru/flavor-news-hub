import 'package:flutter/widgets.dart';

/// El puño de la marca, para lo que tiene que ver con organizarse:
/// colectivos y "¿Quién se organiza sobre esto?". Toma el color del
/// tema como cualquier otro icono.
class IconoUkabila extends StatelessWidget {
  const IconoUkabila({this.size, this.color, super.key});

  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ImageIcon(
        const AssetImage('assets/brand/ukabila-ikonoa.png'),
        size: size,
        color: color,
      );
}
