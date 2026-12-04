import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui.dart';
import 'update_service.dart';

class UpdatePage extends StatefulWidget {
  const UpdatePage({super.key, this.service});
  final UpdateService? service;

  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  late final service = widget.service ?? UpdateService();
  UpdateRelease? release;
  File? package;
  bool checking = false, installing = false, permissionRequired = false;
  int? downloaded;
  String? status;
  bool get busy => checking || installing;

  String _error(Object error, String fallback) => switch (error) {
    HttpException() => error.message,
    FormatException() => error.message,
    PlatformException() => error.message ?? fallback,
    _ => fallback,
  };

  Future<void> check() async {
    if (busy) return;
    setState(() {
      checking = true;
      status = null;
      release = null;
      package = null;
      permissionRequired = false;
    });
    try {
      final latest = await service.latest();
      if (!mounted) return;
      setState(() {
        release = latest;
        status = latest.isNewerThan(appBuild)
            ? '发现新版本 ${latest.tag}'
            : '当前已是最新版本';
      });
    } catch (error) {
      if (mounted) setState(() => status = _error(error, '暂时无法检查更新，请重试'));
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> install(UpdateRelease target) async {
    if (busy) return;
    setState(() {
      installing = true;
      permissionRequired = false;
      downloaded = package == null ? 0 : null;
    });
    try {
      final file =
          package ??
          await service.download(
            target,
            onProgress: (count) {
              if (mounted &&
                  downloaded != null &&
                  count * 100 ~/ target.size !=
                      downloaded! * 100 ~/ target.size) {
                setState(() => downloaded = count);
              }
            },
          );
      if (!mounted) return;
      setState(() {
        package = file;
        downloaded = null;
        status = '正在校验安装包';
      });
      final result = await service.installer.install(file, target);
      if (!mounted) return;
      setState(() {
        permissionRequired = result == UpdateInstallResult.permissionRequired;
        status = permissionRequired
            ? '请在系统设置中允许汪汪钱包安装应用，返回后再点「安装更新」。'
            : '请在 Android 安装界面确认更新。';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          package = null;
          status = _error(error, '暂时无法下载或安装，请重试');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          installing = false;
          downloaded = null;
        });
      }
    }
  }

  Future<void> openSettings() async {
    try {
      await service.installer.openSettings();
    } catch (error) {
      if (mounted) showMessage(context, _error(error, '无法打开安装授权设置'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = release;
    final progress = downloaded;
    return Scaffold(
      appBar: AppBar(title: const Text('检查更新')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset(
                'assets/brand/wangwang-wallet-logo.png',
                width: 96,
                height: 96,
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            '汪汪钱包',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '当前版本 v$appVersion · 构建 $appBuild',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 25),
          FilledButton.icon(
            onPressed: busy ? null : check,
            icon: const Icon(Icons.system_update_alt_rounded),
            label: Text(checking ? '正在连接更新服务器…' : '检查更新'),
          ),
          if (busy)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: LinearProgressIndicator(
                value: progress == null || target == null
                    ? null
                    : progress / target.size,
                semanticsLabel: progress == null ? '正在处理更新' : '正在下载更新包',
              ),
            ),
          if (status != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  status!,
                  style: const TextStyle(
                    color: forest,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          if (target != null && target.isNewerThan(appBuild)) ...[
            if (target.notes.isNotEmpty)
              panel(
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(target.notes),
                ),
              ),
            const SizedBox(height: 14),
            Text(
              '安装包 ${(target.size / (1024 * 1024)).toStringAsFixed(1)} MiB',
              style: const TextStyle(color: muted, fontSize: 12),
            ),
            if (progress != null)
              Text(
                '已下载 ${progress * 100 ~/ target.size}%',
                style: const TextStyle(color: muted),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: busy ? null : () => install(target),
              child: Text(package == null ? '下载并安装' : '安装更新'),
            ),
            if (permissionRequired)
              TextButton(onPressed: openSettings, child: const Text('前往系统设置')),
          ],
        ],
      ),
    );
  }
}
