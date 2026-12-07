import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'erp.dart';

/// Small, device-local lists. Each edit reads the latest list before writing.
class DeviceList<T> extends ChangeNotifier {
  DeviceList(this.key, this.decode, this.encode) {
    ready = _load();
  }

  static const _storage = FlutterSecureStorage();
  final String key;
  final T Function(Json) decode;
  final Json Function(T) encode;
  late final Future<void> ready;
  Future<void> _pending = Future.value();
  List<T> items = const [];
  bool loading = true;
  bool failed = false;
  bool _closed = false;

  Future<void> _load() async {
    try {
      final saved = await _storage.read(key: key);
      if (saved != null) {
        items = List.unmodifiable(rows(jsonDecode(saved)).map(decode));
      }
    } catch (_) {
      failed = true;
    } finally {
      loading = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> update(List<T> Function(List<T>) change) {
    final operation = _pending.then((_) async {
      await ready;
      if (failed) throw StateError('Could not read saved items.');
      final next = List<T>.unmodifiable(change(items));
      await _storage.write(
        key: key,
        value: jsonEncode(next.map(encode).toList()),
      );
      items = next;
      if (!_closed) notifyListeners();
    });
    _pending = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
