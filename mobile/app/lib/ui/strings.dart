// Los textos de la app, en español.

abstract final class S {
  static const appName = 'ytm-rs';
  static const buscarHint = 'Buscar canciones';
  static const noDisponible = 'No disponible en iPhone';
  static const errorRed = 'Sin conexión';
  static const reintentar = 'Reintentar';

  static const inicio = 'Inicio';
  static const buscar = 'Buscar';
  static const biblioteca = 'Biblioteca';
  static const reproduciendo = 'Reproduciendo';
  static const letras = 'Letras';
  static const sinLetras = 'No hay letras para esta canción';
  static const cola = 'Cola';
  static const ajustes = 'Ajustes';

  static const iniciarSesion = 'Iniciar sesión con Google';
  static const cerrarSesion = 'Cerrar sesión';
  static const vaciarCache = 'Vaciar caché';
  static const iniciaSesionBiblioteca = 'Inicia sesión para ver tu biblioteca';
  static const sesionCerrada = 'Tu sesión se cerró. Inicia sesión otra vez.';
  static const noSePudoIniciar = 'No se pudo iniciar sesión. Inténtalo de nuevo.';

  static const meGusta = 'Me gusta';
  static const reproducir = 'Reproducir';
  static const aleatorio = 'Aleatorio';
  static const radio = 'Radio';

  static const canciones = 'Canciones';
  static const albumes = 'Álbumes';
  static const sencillos = 'Sencillos';
  static const artistas = 'Artistas';
  static const playlists = 'Playlists';
  static const sinResultados = 'Sin resultados';

  static const descargar = 'Descargar';
  static const descargado = 'Descargado';
  static const quitarDescarga = 'Quitar descarga';
  static const descargas = 'Descargas';
  static const cancionesDescargadas = 'Canciones descargadas';
  static const verDescargas = 'Ver descargas';
  static const borrarDescargas = 'Borrar todas las descargas';
  static const borrarDescargasPregunta = '¿Borrar todas las descargas? No se puede deshacer.';
  static const borrar = 'Borrar';
  static const cancelar = 'Cancelar';
  static const sinEspacio = 'No queda espacio en el iPhone para más descargas';
  static const sinConexionCancion = 'Sin conexión: esta canción no está descargada';

  static const sinDescargas = 'Todavía no hay descargas';
  static String descargando(int done, int total) => 'Descargando $done de $total';
  static String nCanciones(int n) => n == 1 ? '1 canción' : '$n canciones';

  static String liberados(int bytes) => 'Se liberaron ${(bytes / (1024 * 1024)).round()} MB';

  /// "1.2 GB" o "350 MB".
  static String tamano(int bytes) {
    const mb = 1024 * 1024;
    if (bytes >= 1024 * mb) {
      return '${(bytes / (1024 * mb)).toStringAsFixed(1)} GB';
    }
    return '${(bytes / mb).round()} MB';
  }

  static String ocupan(int bytes) => 'Descargas: ${tamano(bytes)}';
}
