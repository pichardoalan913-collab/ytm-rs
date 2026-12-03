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

  static String liberados(int bytes) => 'Se liberaron ${(bytes / (1024 * 1024)).round()} MB';
}
