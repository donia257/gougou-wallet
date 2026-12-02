import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'ledger.dart';

const cloudEndpoint = 'https://60.205.223.162';
const _maxResponseBytes = 17 * 1024 * 1024;

typedef CloudVersion = ({int revision, Ledger? ledger});

class CloudException implements Exception {
  const CloudException(this.status);
  final int status;
}

class CloudApi {
  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    String? token,
    int? knownRevision,
    Map<String, dynamic>? body,
  }) async {
    final asset = await rootBundle.load('assets/brand/sync-ca.pem');
    final trust = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(
        asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
      );
    final client = HttpClient(context: trust)
      ..connectionTimeout = const Duration(seconds: 10);
    Future<Map<String, dynamic>> send() async {
      final request = await client.openUrl(
        method,
        Uri.parse('$cloudEndpoint/v1/$path'),
      );
      request.followRedirects = false;
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (knownRevision != null) {
        request.headers.set(HttpHeaders.ifNoneMatchHeader, '"$knownRevision"');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final response = await request.close();
      if (knownRevision != null && response.statusCode == 304) return {};
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CloudException(response.statusCode);
      }
      if (response.statusCode == 204) return {};
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > _maxResponseBytes) {
          throw const CloudException(413);
        }
        bytes.add(chunk);
      }
      return jsonDecode(utf8.decode(bytes.takeBytes())) as Map<String, dynamic>;
    }

    try {
      return await send().timeout(const Duration(seconds: 25));
    } finally {
      client.close(force: true);
    }
  }

  Future<String> signIn(
    String username,
    String password, {
    required bool register,
  }) async {
    final result = await _request(
      'POST',
      register ? 'accounts' : 'sessions',
      body: {'username': username, 'password': password},
    );
    if (result['username'] != username) throw const FormatException('账号响应有误');
    return result['token'] as String;
  }

  Future<void> signOut(String token) async {
    await _request('DELETE', 'sessions/current', token: token);
  }

  Future<CloudVersion> read(String token, {CloudVersion? cached}) async {
    final result = await _request(
      'GET',
      'ledger',
      token: token,
      knownRevision: cached?.revision,
    );
    if (result.isEmpty && cached != null) return cached;
    final raw = result['ledger'];
    return (
      revision: result['revision'] as int,
      ledger: raw == null ? null : Ledger.decode(jsonEncode(raw)),
    );
  }

  Future<void> write(String token, CloudVersion remote, Ledger ledger) async {
    await _request(
      'PUT',
      'ledger',
      token: token,
      body: {'revision': remote.revision, 'ledger': ledger.toJson()},
    );
  }
}

class CloudSessionStore {
  static const _channel = MethodChannel('wangwang_wallet/cloud_session');

  Future<String?> read() async {
    try {
      return await _channel.invokeMethod<String>('read');
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> write(String? token) =>
      _channel.invokeMethod<void>('write', token);
}
