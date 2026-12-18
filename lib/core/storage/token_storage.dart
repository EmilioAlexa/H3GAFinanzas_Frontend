import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class TokenStorage {
  const TokenStorage(this._storage);

  final FlutterSecureStorage _storage;
  static const _tokenKey = 'access_token';

  Future<String?> readToken() => _storage.read(key: _tokenKey);
  Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);
  Future<String?> readLocalValue(String key) => _storage.read(key: key);
  Future<void> writeLocalValue(String key, String value) =>
      _storage.write(key: key, value: value);
  Future<void> clear() => _storage.delete(key: _tokenKey);
}
