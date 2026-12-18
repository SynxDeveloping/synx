import 'dart:io';

import 'store_backend.dart';

/// Dane w plikach JSON w prywatnym folderze aplikacji.
class IoStoreBackend implements StoreBackend {
  IoStoreBackend(this.dir);
  final Directory dir;

  File _file(String name) => File('${dir.path}${Platform.pathSeparator}$name.json');

  @override
  Future<Map<String, String>> readAll() async {
    final out = <String, String>{};
    if (!await dir.exists()) await dir.create(recursive: true);
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      final name = entity.uri.pathSegments.last.replaceAll('.json', '');
      try {
        out[name] = await entity.readAsString();
      } catch (_) {}
    }
    return out;
  }

  /// Atomowo: plik tymczasowy + zamiana.
  @override
  Future<void> write(String name, String data) async {
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = _file(name);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> deleteAll() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
