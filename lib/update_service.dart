import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import 'cloud_http.dart';

const _base = '$cloudEndpoint/v1/updates/android';
const _maxPackageBytes = 256 * 1024 * 1024;
const _maxManifestBytes = 64 * 1024;
const _manifestTimeout = Duration(seconds: 18);
const _streamTimeout = Duration(seconds: 35);
final _versionPattern = RegExp(
  r'^(0|[1-9][0-9]{0,5})(\.(0|[1-9][0-9]{0,5})){2}$',
);
final _shaPattern = RegExp(r'^[0-9a-f]{64}$');

class UpdateRelease {
  const UpdateRelease({
    required this.version,
    required this.build,
    required this.size,
    required this.sha256Hex,
    required this.notes,
  });

  final String version, sha256Hex, notes;
  final int build, size;
  String get tag => 'v$version';
  String get filename => 'gougou-wallet-v$version-android-arm64.apk';
  bool isNewerThan(int installedBuild) => build > installedBuild;

  factory UpdateRelease.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('服务器版本信息有误');
    }
    final version = value['version'];
    final build = value['build'];
    final size = value['size'];
    final digest = value['sha256'];
    final notes = value['notes'];
    if (version is! String ||
        _versionPattern.firstMatch(version)?.end != version.length ||
        build is! int ||
        build < 1 ||
        build > 2100000000 ||
        size is! int ||
        size < 1 ||
        size > _maxPackageBytes ||
        digest is! String ||
        digest.length != 64 ||
        !_shaPattern.hasMatch(digest) ||
        value['abi'] != 'arm64-v8a' ||
        notes is! String ||
        notes.length > 12000) {
      throw const FormatException('服务器版本信息有误');
    }
    return UpdateRelease(
      version: version,
      build: build,
      size: size,
      sha256Hex: digest,
      notes: notes,
    );
  }
}

enum UpdateInstallResult { opened, permissionRequired }

class UpdateInstaller {
  const UpdateInstaller();
  static const channel = MethodChannel('wangwang_wallet/android_update');

  Future<Directory> stagingDirectory() async {
    final folder = await channel.invokeMethod<String>('stagingDirectory');
    if (folder == null || folder.isEmpty) {
      throw const FileSystemException('更新缓存不可用');
    }
    return Directory(folder);
  }

  Future<UpdateInstallResult> install(File file, UpdateRelease release) async {
    final status = await channel.invokeMethod<String>('install', {
      'path': file.path,
      'version': release.version,
      'build': release.build,
      'sha256': release.sha256Hex,
    });
    return switch (status) {
      'opened' => UpdateInstallResult.opened,
      'permissionRequired' => UpdateInstallResult.permissionRequired,
      _ => throw const FormatException('无法启动系统安装器'),
    };
  }

  Future<void> openSettings() => channel.invokeMethod<void>('installSettings');
}

class UpdateService {
  UpdateService({
    Future<HttpClient> Function()? clientFactory,
    this.installer = const UpdateInstaller(),
  }) : _clientFactory = clientFactory ?? createCloudHttpClient;

  final Future<HttpClient> Function() _clientFactory;
  final UpdateInstaller installer;

  Future<T> _connect<T>(Future<T> Function(HttpClient) action) async {
    final client = await _clientFactory();
    try {
      return await action(client);
    } on TimeoutException {
      throw const HttpException('连接更新服务器超时，请重试');
    } on SocketException {
      throw const HttpException('无法连接更新服务器，请检查网络');
    } on HandshakeException {
      throw const HttpException('更新服务器证书校验失败');
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _get(HttpClient client, String resource) async {
    final request = await client
        .getUrl(Uri.parse('$_base/$resource'))
        .timeout(_manifestTimeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    return request.close().timeout(_manifestTimeout);
  }

  Future<UpdateRelease> latest() => _connect((client) async {
    final response = await _get(client, 'latest');
    if (response.statusCode == HttpStatus.notFound) {
      throw const HttpException('服务器暂未发布更新包');
    }
    if (response.statusCode != HttpStatus.ok) {
      throw const HttpException('更新服务器暂不可用，请稍后重试');
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(_streamTimeout)) {
      if (bytes.length + chunk.length > _maxManifestBytes) {
        throw const FormatException('服务器版本信息过大');
      }
      bytes.addAll(chunk);
    }
    return UpdateRelease.fromJson(jsonDecode(utf8.decode(bytes)));
  });

  Future<File> download(
    UpdateRelease release, {
    void Function(int)? onProgress,
  }) async {
    // Keep the download private until both its declared size and digest match.
    final cache = await installer.stagingDirectory();
    final folder = await cache.createTemp('release-');
    try {
      return await _connect((client) async {
        if (_versionPattern.firstMatch(release.version)?.end !=
            release.version.length) {
          throw const FormatException('服务器版本信息有误');
        }
        final response = await _get(client, release.filename);
        if (response.statusCode != HttpStatus.ok) {
          throw const HttpException('安装包暂不可用，请重新检查更新');
        }
        if (response.contentLength != -1 &&
            response.contentLength != release.size) {
          throw const FormatException('安装包大小校验失败');
        }
        final part = File(path.join(folder.path, 'update.apk.part'));
        final file = await part.open(mode: FileMode.writeOnly);
        final result = _DigestSink();
        final hash = sha256.startChunkedConversion(result);
        var received = 0;
        try {
          await for (final chunk in response.timeout(_streamTimeout)) {
            received += chunk.length;
            if (received > release.size || received > _maxPackageBytes) {
              throw const FormatException('安装包大小校验失败');
            }
            await file.writeFrom(chunk);
            hash.add(chunk);
            onProgress?.call(received);
          }
        } finally {
          await file.close();
          hash.close();
        }
        if (received != release.size ||
            result.value.toString() != release.sha256Hex) {
          throw const FormatException('安装包完整性校验失败，请重新下载');
        }
        return part.rename(path.join(folder.path, 'update.apk'));
      });
    } catch (_) {
      try {
        await folder.delete(recursive: true);
      } on FileSystemException {
        // Android may have already cleared the private cache.
      }
      rethrow;
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
