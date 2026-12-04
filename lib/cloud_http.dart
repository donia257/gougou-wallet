import 'dart:io';

import 'package:flutter/services.dart';

const cloudEndpoint = 'https://60.205.223.162';

Future<HttpClient> createCloudHttpClient() async {
  final asset = await rootBundle.load('assets/brand/sync-ca.pem');
  final trust = SecurityContext(withTrustedRoots: false)
    ..setTrustedCertificatesBytes(
      asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
    );
  return HttpClient(context: trust)
    ..connectionTimeout = const Duration(seconds: 10);
}
