# 安全部署说明

## 已落实

- 两种镜像共用 PHP-FPM 配置。FPM 只监听 `root:www`、权限为 `0660` 的 Unix Socket。Nginx 工作进程使用 `www`，PHP 工作进程使用站点账户 `nginx`，无法连接该套接字。FPM 清理继承环境，限制执行扩展名为 `.php`，并关闭本地 sendmail 传输。
- Nginx HTTP、HTTPS 和 Compose 模板共用站点安全规则，屏蔽 `/config`、`/data` 及其子路径，隐藏路径仅允许 ACME challenge。向 PHP 转发请求时移除 `X-Forwarded-Host`、`X-Forwarded-Server` 和 `Forwarded`。Nginx 检查脚本存在后，将 WebDAV 等路由使用的 `PATH_INFO` 显式传给 PHP，PHP 使用 `cgi.fix_pathinfo=0`。
- 两套 Compose 根据本地 Dockerfile 构建镜像，应用默认只发布到 `127.0.0.1:8000`。所有服务启用 `no-new-privileges`，数据库和 Redis 置于内部网络。
- 数据库 root 密码从 Compose 移到本地 `compose/secrets/mysql_root_password` 文件；迁移未修改数据库内密码。文件需自行备份，禁止提交。
- 构建上下文只允许 Dockerfile、entrypoint 和 conf，排除站点数据、数据库和凭据。
- `KODBOX_AUTO_UPDATE=0` 保留已有站点。允许升级时，入口以站点用户读取持久化站点的版本文件；新镜像中的应用版本需与实际运行站点分别核对。

## 部署

先备份数据库和站点。新环境从 `compose/db.env.example`、`compose/redis.env.example` 分别复制出 `compose/db.env` 和 `compose/redis.env`，填写数据库和 Redis 凭据，并创建权限受限的 `compose/secrets/mysql_root_password`。已有部署继续使用当前文件（按需补充 `compose/redis.env`）。普通架构在仓库根目录执行以下命令。

```sh
docker compose -f compose/docker-compose.yml up -d --build
docker compose -f compose/docker-compose.yml exec app php-fpm -t
docker compose -f compose/docker-compose.yml exec app nginx -t
```

LoongArch64 使用 `compose/docker-compose.loong64.yml`，两套 Compose 分别使用各自的数据目录。

重建服务会短暂中断访问。自定义 Nginx 配置应使用 `user www www;`，并在每个 KodBox 的 `server` 中加载 `/etc/nginx/kodbox-site.conf`。公开静态文件和站点目录应授予该工作账户读取或遍历权限。

### 宿主机反向代理

在公网域名对应的 HTTPS `server` 中，将请求转发到默认的回环地址。示例使用固定的站点域名，并覆盖由代理提供的客户端地址和协议。

```nginx
location / {
    proxy_pass http://127.0.0.1:8000;
    proxy_set_header Host pan.example.com;
    proxy_set_header X-Forwarded-Host "";
    proxy_set_header X-Forwarded-Server "";
    proxy_set_header Forwarded "";
    proxy_set_header X-Forwarded-For $remote_addr;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Protocol "";
}
```

将 `pan.example.com` 替换为该站点的实际域名。需要改变宿主机绑定时，在 `compose/.env` 设置 `KODBOX_BIND_IP` 和 `KODBOX_HTTP_PORT`，并同步调整代理的上游地址。

### Redis 认证

在权限为 `0600` 的 `compose/redis.env` 中设置 `REDIS_PASSWORD=实际密码`。Redis 启动时用它设置 `requirepass`，KodBox 首次自动安装也会读取同一密码。密码为空时，Redis 允许免密连接。

已有站点需在重建服务前，将同一密码写入 `config/setting_user.php` 中的 `$config['cache']['redis']['auth']`。重建 Redis 和应用后，验证站点登录和缓存。

## 仍需部署方处理

1. 轮换报告涉及的凭据。先修改已有 MariaDB 的 root 和应用账户密码，再同步 Compose secret、`compose/db.env` 和站点数据库配置。检查 Git 历史、异常账号、登录安全设置和已下载资料涉及的账号。
2. 在可信宿主机代理上应用域名和 TLS 配置。本次构建拉取的 KodBox 1.71.04 在缺少 CLI 校验能力时会拒绝请求，源码仍保留 HTTP 回调及对代理主机头的读取。现有站点需核对 KodSSO 的应用修复版本，再用干净制品单独升级持久化站点并验证。保留事件取证记录。
3. 固定经验证的基础镜像 digest，使用固定版本的 KodBox 制品并校验受信 SHA-256。当前构建使用可变的应用下载地址。
4. 定期备份数据库、站点和凭据，并验证恢复。

## 兼容性

### Imaginary 与 fileThumb 自动配置

普通架构 Compose 已增加 `imaginary`，不发布宿主机端口，app 通过前端网络访问 `http://imaginary:9000`。启动参数为 `-enable-url-source -concurrency 10 -max-allowed-resolution 500`，资源上限为 8 GiB 内存和 4 CPU。当前所给镜像是 `linux/amd64`，Compose 显式指定该平台；ARM 主机需要模拟运行。LoongArch64 Compose 未添加此镜像，需要先提供可运行的 LoongArch64 镜像。

app 设置 `KODBOX_IMAGINARY_URL` 后，入口在初始化结束、FPM 启动前，以站点用户执行 `/usr/local/bin/configure-imaginary.php`。脚本加载站点配置、合并数据库默认项并初始化缓存及锁，通过 `Model('Plugin')->getConfig/setConfig/changeStatus` 保留其他配置并启用 fileThumb，不改插件源码或直接写数据库。

脚本调用插件原有 `KodImaginary::status()` 检查 `/health`，成功后写入 `coverType=imgnry`、`imgnryOpen=1`、`imgnryStatus=1`、`imgnryHost=http://imaginary:9000`、`imgnryConc=10`，清空该无鉴权服务的 API/URL 签名密钥。每次启动重新应用这些受 Compose 管理的配置；移除环境变量即可停止自动管理。健康检查失败会保留已有插件配置并使 app 启动失败，由重启策略重试。首次使用网页安装的站点，安装完成后需重启 app。

变更部署需重新构建 app 镜像并重建 app 容器。已在当前运行环境验证健康检查、配置读回、重复执行及通过插件 `createThumb` 将 32×16 PNG 转为 16×8 JPEG；容器资源限制读回为 8589934592 字节和 4000000000 NanoCPU。

`putenv`、`exec` 和 `shell_exec` 用于本地工具集成，`proc_open`、`popen`、`system` 等函数受 PHP 禁用列表限制。站点需通过 SMTP 发送邮件。

当前入口需要设置文件属主并切换用户，因此未强制非 root 启动、全量移除 capabilities 或将整个根文件系统设为只读。这些措施需要先重构初始化与可写目录。
