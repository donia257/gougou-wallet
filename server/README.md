# 汪汪钱包同步服务

服务运行在 `https://60.205.223.162`，由 Ubuntu 的 `wangwang-sync.service` 管理。客户端仅对这个接口使用随 APK 提供的 CA 公钥。TLS 私钥位于服务器的 `/etc/wangwang-sync/tls-key.pem`，应用和 Python 环境位于 `/opt/wangwang-sync`。保存账本、账号与会话的 SQLite 数据库位于 `/var/lib/wangwang-sync/ledger.sqlite3`。

检查部署状态可运行 `systemctl status wangwang-sync` 或查询 `GET /v1/health`。OpenAPI 文档位于 `/docs`，机器可读接口位于 `/openapi.json`。命令行连接需信任 `assets/brand/sync-ca.pem` 并验证服务端 IP。

更新服务端时，将 `app.py` 和 `requirements.txt` 上传至 `/opt/wangwang-sync`，用该目录的 `venv/bin/pip` 安装依赖后执行 `systemctl restart wangwang-sync`。若替换 systemd 单元，先运行 `systemctl daemon-reload`。备份运行中的 SQLite 数据库时使用 SQLite 的在线备份接口，备份文件含账本和账号信息，应限制访问。

生产证书轮换时需保持客户端信任链。当前 CA 私钥未保留。切换 CA 时，先用新版 APK 发布新的信任证书，再安排服务端证书切换。
