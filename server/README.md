# 汪汪钱包同步服务

服务运行在 `https://60.205.223.162`，由 Ubuntu 的 `wangwang-sync.service` 管理。客户端仅对这个接口使用随 APK 提供的 CA 公钥。TLS 私钥位于服务器的 `/etc/wangwang-sync/tls-key.pem`，应用和 Python 环境位于 `/opt/wangwang-sync`。保存账本、账号与会话的 SQLite 数据库位于 `/var/lib/wangwang-sync/ledger.sqlite3`。

检查部署状态可运行 `systemctl status wangwang-sync` 或查询 `GET /v1/health`。OpenAPI 文档位于 `/docs`，机器可读接口位于 `/openapi.json`。命令行连接需信任 `assets/brand/sync-ca.pem` 并验证服务端 IP。

更新服务端时，将 `app.py`、`android_updates.py`、`publish_android_release.py` 和 `requirements.txt` 上传至 `/opt/wangwang-sync`，用该目录的 `venv/bin/pip` 安装依赖后执行 `systemctl restart wangwang-sync`。若替换 systemd 单元，先运行 `systemctl daemon-reload`。备份运行中的 SQLite 数据库时使用 SQLite 的在线备份接口，备份文件含账本和账号信息，应限制访问。

生产证书轮换时需保持客户端信任链。当前 CA 私钥未保留。切换 CA 时，先用新版 APK 发布新的信任证书，再安排服务端证书切换。

## 下发 Android 正式包

在本地完成静态检查、回归测试和 APK 的 ABI、应用标识、构建号、发布签名及 SHA-256 核对后，将已签名的 ARM64 APK 和 UTF-8 更新说明传到服务器的管理员暂存目录。由管理员创建并维护发布目录，服务用户只需读取权限。

```bash
install -d -m 0755 /opt/wangwang-sync/releases/android
cd /opt/wangwang-sync
venv/bin/python publish_android_release.py /root/release/gougou-wallet-v0.7.0-android-arm64.apk \
  --version 0.7.0 --build 17 --sha256 "$APK_SHA256" --notes-file /root/release/notes.txt
```

`APK_SHA256` 使用本地已核对的摘要。发布脚本校验摘要，先放置完整的 APK，再原子替换 `latest.json`。每次新发布都提高 Android 构建号并使用新版本号。包体按版本存放，后续发版时保留旧 APK 供已经拿到旧清单的客户端完成下载。初次部署路由时重启服务，之后发布 APK 无需重启。

部署后使用随 App 信任的 CA 核对 `GET /v1/health`、`GET /v1/updates/android/latest` 和 `GET /v1/updates/android/gougou-wallet-v0.7.0-android-arm64.apk`，并以实际下载文件复核大小和 SHA-256。清单不会缓存，版本 APK 可以缓存。更新接口允许未登录的 App 检查和下载。
