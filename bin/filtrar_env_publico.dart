import 'dart:convert';
import 'dart:io';

// El archivo de trabajo puede tener credenciales para el CLI de Supabase.
// El paquete de la app solo recibe las variables públicas que consume.
const _variablesPublicas = {
  'SUPABASE_URL',
  'SUPABASE_ANON_KEY',
  'SUPABASE_BUCKET_NAME',
  'GOOGLE_SERVER_CLIENT_ID',
  'DEBUG_MODE',
};

final _asignacion = RegExp(
  r'''^\s*(?:export\s+)?([A-Za-z_][A-Za-z_0-9]*)\s*=\s*("(?:\\.|[^"\\])*"|'[^']*'|[^#]*?)\s*(?:#.*)?$''',
);

void main(List<String> args) {
  final entrada = File(_ruta(args, '--input='));
  final salida = File(_ruta(args, '--output='));
  final contenido = StringBuffer();

  for (final linea in entrada.readAsLinesSync()) {
    final asignacion = _asignacion.firstMatch(linea);
    if (asignacion == null) continue;
    final nombre = asignacion.group(1)!;
    if (!_variablesPublicas.contains(nombre)) continue;
    final valor = asignacion.group(2)!;
    if (nombre == 'SUPABASE_ANON_KEY' && _esClavePrivilegiada(valor)) {
      throw const FormatException(
        'SUPABASE_ANON_KEY debe ser una clave pública de la aplicación.',
      );
    }
    contenido.writeln('$nombre=$valor');
  }

  salida.writeAsStringSync(contenido.toString());
}

String _ruta(List<String> args, String prefijo) => args
    .singleWhere((arg) => arg.startsWith(prefijo))
    .substring(prefijo.length);

bool _esClavePrivilegiada(String valor) {
  final clave = valor.replaceAll(RegExp(r'''^["']|["']$'''), '');
  if (clave.startsWith('sb_secret_') || clave.startsWith('sbp_')) return true;

  final partes = clave.split('.');
  if (partes.length != 3) return false;
  try {
    final jwt = jsonDecode(utf8.decode(base64Url.decode(
      base64Url.normalize(partes[1]),
    )));
    return jwt is Map && jwt['role'] == 'service_role';
  } on FormatException {
    return false;
  }
}
