import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:daily_ledger/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

final apkBytes = utf8.encode('example signed APK bytes');
final manifest = <String, dynamic>{
  'version': '0.7.1',
  'build': 18,
  'abi': 'arm64-v8a',
  'size': apkBytes.length,
  'sha256': sha256.convert(apkBytes).toString(),
  'notes': '版本说明',
};

void main() {
  test('update ordering follows the Android build number', () {
    final release = UpdateRelease.fromJson(manifest);
    expect(release.isNewerThan(17), isTrue);
    expect(release.isNewerThan(18), isFalse);
    expect(release.isNewerThan(19), isFalse);
    expect(release.filename, 'gougou-wallet-v0.7.1-android-arm64.apk');
  });

  test('rejects invalid ARM64 release information', () {
    for (final invalid in <String, dynamic>{
      'version': '../latest',
      'build': 0,
      'abi': 'x86_64',
      'size': 256 * 1024 * 1024 + 1,
      'sha256': 'invalid',
      'notes': 123,
    }.entries) {
      expect(
        () => UpdateRelease.fromJson({...manifest, invalid.key: invalid.value}),
        throwsFormatException,
        reason: invalid.key,
      );
    }
  });

  late HttpServer server;
  late Directory cache;
  late UpdateService service;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    cache = await Directory.systemTemp.createTemp('wallet-update-test-');
    service = UpdateService(
      clientFactory: () async => RoutedClient(server.port),
      installer: TestInstaller(cache),
    );
  });

  tearDown(() async {
    await server.close(force: true);
    await cache.delete(recursive: true);
  });

  test(
    'checks the configured server and downloads a verified package',
    () async {
      final requests = <String>[];
      server.listen((request) async {
        requests.add(request.uri.path);
        if (request.uri.path.endsWith('/latest')) {
          request.response.write(jsonEncode(manifest));
        } else {
          request.response.contentLength = apkBytes.length;
          request.response.add(apkBytes);
        }
        await request.response.close();
      });
      final release = await service.latest();
      expect(release.notes, '版本说明');
      final progress = <int>[];
      final result = await service.download(release, onProgress: progress.add);
      expect(await result.readAsBytes(), apkBytes);
      expect(result.uri.pathSegments.last, 'update.apk');
      expect(progress.last, apkBytes.length);
      expect(requests, [
        '/60.205.223.162/v1/updates/android/latest',
        '/60.205.223.162/v1/updates/android/${release.filename}',
      ]);
    },
  );

  test(
    'a redirect never fetches a version or an APK from a new route',
    () async {
      final requests = <String>[];
      server.listen((request) async {
        requests.add(request.uri.path);
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(HttpHeaders.locationHeader, '/unexpected');
        await request.response.close();
      });
      await expectLater(service.latest(), throwsA(isA<HttpException>()));
      await expectLater(
        service.download(UpdateRelease.fromJson(manifest)),
        throwsA(isA<HttpException>()),
      );
      expect(requests.length, 2);
      expect(await cache.list().isEmpty, isTrue);
    },
  );

  test('rejects and removes corrupted or incomplete downloads', () async {
    var payload = List<int>.filled(apkBytes.length, 0);
    server.listen((request) async {
      request.response.headers.chunkedTransferEncoding = true;
      request.response.add(payload);
      await request.response.close();
    });
    final release = UpdateRelease.fromJson(manifest);
    await expectLater(service.download(release), throwsFormatException);
    payload = apkBytes.sublist(1);
    await expectLater(service.download(release), throwsFormatException);
    expect(await cache.list().isEmpty, isTrue);
  });
}

class TestInstaller extends UpdateInstaller {
  const TestInstaller(this.cache);
  final Directory cache;

  @override
  Future<Directory> stagingDirectory() async => cache;
}

class RoutedClient implements HttpClient {
  RoutedClient(this.port);
  final int port;
  final HttpClient delegate = HttpClient();

  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      delegate.getUrl(Uri.http('127.0.0.1:$port', '/${url.host}${url.path}'));

  @override
  void close({bool force = false}) => delegate.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
