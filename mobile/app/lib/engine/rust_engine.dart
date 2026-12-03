import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'dto.dart';
import 'music_engine.dart';

typedef _ReplyNative = Void Function(Int64 id, Pointer<Utf8> json);
typedef _CallNative = Void Function(Int64 id, Pointer<Utf8> request, Pointer<NativeFunction<_ReplyNative>> reply);
typedef _Call = void Function(int id, Pointer<Utf8> request, Pointer<NativeFunction<_ReplyNative>> reply);
typedef _FreeNative = Void Function(Pointer<Utf8> json);
typedef _Free = void Function(Pointer<Utf8> json);

/// El motor de Rust, por `ytm_call` (ver `mobile/core/src/ffi.rs`): cada pedido va en
/// JSON y la respuesta vuelve por un callback que Rust llama desde su hilo.
class RustEngine implements MusicEngine {
  RustEngine._(DynamicLibrary lib)
      : _call = lib.lookupFunction<_CallNative, _Call>('ytm_call'),
        _free = lib.lookupFunction<_FreeNative, _Free>('ytm_free') {
    _reply = NativeCallable<_ReplyNative>.listener(_onReply);
  }

  /// Abre la biblioteca del motor: en el iPhone, dentro de su framework; en Windows,
  /// junto al .exe.
  factory RustEngine.open() => RustEngine._(
        DynamicLibrary.open(Platform.isIOS ? 'ytm_mobile_core.framework/ytm_mobile_core' : 'ytm_mobile_core.dll'),
      );

  final _Call _call;
  final _Free _free;
  late final NativeCallable<_ReplyNative> _reply;
  final _pending = <int, Completer<Object?>>{};
  var _next = 0;

  void _onReply(int id, Pointer<Utf8> json) {
    final text = json.toDartString();
    _free(json);
    final done = _pending.remove(id);
    if (done == null) {
      return;
    }
    final body = jsonDecode(text) as Map<String, Object?>;
    if (body.containsKey('err')) {
      done.completeError(EngineException(body['err'] as String));
    } else {
      done.complete(body['ok']);
    }
  }

  Future<Object?> _request(String method, [Map<String, Object?> args = const {}]) {
    final id = _next++;
    final done = Completer<Object?>();
    _pending[id] = done;
    final request = jsonEncode({'method': method, 'args': args}).toNativeUtf8();
    try {
      // Rust copia el pedido antes de volver.
      _call(id, request, _reply.nativeFunction);
    } finally {
      malloc.free(request);
    }
    return done.future;
  }

  Future<Map<String, Object?>> _object(String method, [Map<String, Object?> args = const {}]) async =>
      await _request(method, args) as Map<String, Object?>;

  Future<List<T>> _items<T>(String method, Map<String, Object?> args, T Function(Map<String, Object?>) item) async =>
      [for (final e in await _request(method, args) as List<Object?>) item(e as Map<String, Object?>)];

  @override
  Future<void> initEngine({
    required String dataDir,
    required String cacheDir,
    required int cacheLimitMb,
    List<VaultEntryDto> vault = const [],
    String? hl,
    String? gl,
  }) =>
      _request('init', {
        'data_dir': dataDir,
        'cache_dir': cacheDir,
        'cache_limit_mb': cacheLimitMb,
        'vault': [
          for (final e in vault) {'key': e.key, 'value': base64Encode(e.value)},
        ],
        'hl': hl,
        'gl': gl,
      });

  @override
  Future<SearchDto> search(String query) async => SearchDto.fromJson(await _object('search', {'query': query}));

  @override
  Future<List<ShelfDto>> home() => _items('home', const {}, ShelfDto.fromJson);

  @override
  Future<CollectionDto> album(String id) async => CollectionDto.fromJson(await _object('album', {'id': id}));

  @override
  Future<CollectionDto> playlist(String id) async => CollectionDto.fromJson(await _object('playlist', {'id': id}));

  @override
  Future<ArtistDto> artist(String id) async => ArtistDto.fromJson(await _object('artist', {'id': id}));

  @override
  Future<List<TrackDto>> radio(String videoId) => _items('radio', {'video_id': videoId}, TrackDto.fromJson);

  @override
  Future<LibraryDto> library() async => LibraryDto.fromJson(await _object('library'));

  @override
  Future<List<TrackDto>> likedSongs() => _items('liked_songs', const {}, TrackDto.fromJson);

  @override
  Future<void> setLike(String videoId, {required bool like}) => _request('set_like', {'video_id': videoId, 'like': like});

  @override
  Future<PreparedDto> prepareAudio(String videoId, {List<String> keep = const []}) async =>
      PreparedDto.fromJson(await _object('prepare_audio', {'video_id': videoId, 'keep': keep}));

  @override
  Future<LyricsDto?> lyrics(TrackDto track) async {
    final found = await _request('lyrics', {'track': track.toJson()});
    return found == null ? null : LyricsDto.fromJson(found as Map<String, Object?>);
  }

  @override
  Future<AccountDto> signInWithCookie(String cookie) async =>
      AccountDto.fromJson(await _object('sign_in_with_cookie', {'cookie': cookie}));

  @override
  Future<AccountDto?> account() async {
    final found = await _request('account');
    return found == null ? null : AccountDto.fromJson(found as Map<String, Object?>);
  }

  @override
  Future<void> signOut() => _request('sign_out');

  @override
  Future<bool> takeSignedOut() async => await _request('take_signed_out') as bool;

  @override
  Future<List<VaultChangeDto>> takeVaultChanges() => _items('take_vault_changes', const {}, (j) {
        final value = j['value'] as String?;
        return VaultChangeDto(key: j['key'] as String, value: value == null ? null : base64Decode(value));
      });

  @override
  Future<int> clearCache() async => (await _request('clear_cache') as num).toInt();

  @override
  Future<DownloadOutcome> downloadTrack(TrackDto track, {String? list}) async =>
      DownloadOutcome.fromJson(await _object('download_track', {'track': track.toJson(), 'list': list}));

  @override
  Future<void> saveList(CollectionDto collection, {required bool album}) =>
      _request('save_list', {'collection': collection.toJson(), 'kind': album ? 'album' : 'playlist'});

  @override
  Future<DownloadsDto> downloads() async => DownloadsDto.fromJson(await _object('downloads'));

  @override
  Future<CollectionDto?> downloadedList(String id) async {
    final found = await _request('downloaded_list', {'id': id});
    return found == null ? null : CollectionDto.fromJson(found as Map<String, Object?>);
  }

  @override
  Future<List<String>> downloadedIds() async => [for (final id in await _request('downloaded_ids') as List<Object?>) id as String];

  @override
  Future<int> deleteDownload(String videoId) async => (await _request('delete_download', {'id': videoId}) as num).toInt();

  @override
  Future<int> deleteDownloadedList(String id) async =>
      (await _request('delete_downloaded_list', {'id': id}) as num).toInt();

  @override
  Future<int> deleteAllDownloads() async => (await _request('delete_all_downloads') as num).toInt();

  @override
  Future<int?> freeBytes() async => (await _request('free_bytes') as num?)?.toInt();
}
