import 'dart:async';
import 'dart:convert';

import 'package:expensetracker/backup/errors.dart';
import 'package:http/http.dart' as http;

/// What the server says about a backup, without its contents.
class BackupMeta {
  BackupMeta.fromJson(Map json)
      : rev = json['rev'] as int,
        id = json['id'] as String,
        count = json['count'] as int,
        createdAt = DateTime.fromMillisecondsSinceEpoch(json['createdAt'] as int);

  final int rev;
  final String id;
  final int count;
  final DateTime createdAt;
}

class BackupApi {
  BackupApi(this._client, this._base);
  final http.Client _client;
  final String _base;

  Future<Map> _send(String method, String path,
      {String? token, Object? body}) async {
    final request = http.Request(method, Uri.parse('$_base$path'));
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) request.body = jsonEncode(body);
    final int status;
    final Object? json;
    try {
      final response = await http.Response.fromStream(await _client.send(request))
          .timeout(const Duration(seconds: 45));
      status = response.statusCode;
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // Not our server: a Wi-Fi login page, or an outage page.
      throw BackupError.server;
    } catch (_) {
      throw BackupError.offline;
    }
    if (status == 200 && json is Map) return json;
    throw switch (status) {
      401 => BackupError.signedOut,
      409 => BackupError.conflict,
      413 => BackupError.tooLarge,
      _ => BackupError.server,
    };
  }

  Future<({String token, BackupMeta? latest})> signIn(String idToken) async {
    final j = await _send('POST', '/v1/session', body: {'idToken': idToken});
    final latest = j['latest'] as Map?;
    return (
      token: j['token'] as String,
      latest: latest == null ? null : BackupMeta.fromJson(latest),
    );
  }

  Future<void> signOut(String token) =>
      _send('DELETE', '/v1/session', token: token);

  Future<void> deleteAccount(String token) =>
      _send('DELETE', '/v1/account', token: token);

  /// Newest first.
  Future<List<BackupMeta>> list(String token) async => [
        for (final b in (await _send('GET', '/v1/backups', token: token))['backups'] as List)
          BackupMeta.fromJson(b as Map)
      ];

  Future<String> download(String token, int rev) async =>
      (await _send('GET', '/v1/backups/$rev', token: token))['data'] as String;

  Future<BackupMeta> upload(String token, Map<String, Object> body) async =>
      BackupMeta.fromJson(await _send('POST', '/v1/backups', token: token, body: body));
}
