# 安全部署说明

## 已落实

- 两种 Dockerfile 共用 PHP 函数禁用列表，FPM 清理继承环境。CLI 初始化仍能读取安装环境。
- Nginx HTTP、HTTPS 模板和当前 Compose 挂载配置禁止直接访问 `/config`、`/data`，包括其中的 PHP 文件。HTTPS 模板仅启用 TLS 1.2/1.3。
- Compose 使用本地构建镜像，所有服务启用 `no-new-privileges`；数据库和 Redis 置于内部网络。
- 数据库 root 密码从 Compose 移到本地 `compose/secrets/mysql_root_password` 文件；迁移未修改数据库内密码。文件需自行备份，禁止提交。
- 构建上下文只允许 Dockerfile、entrypoint 和 conf，排除站点数据、数据库和凭据。
- `KODBOX_AUTO_UPDATE=0` 保留已有站点，避免重建镜像时入口自动覆盖现有代码。站点升级需独立安排。

## 部署

先备份数据库和站点。普通架构在仓库根目录执行：

```sh
docker compose -f compose/docker-compose.yml build app
docker compose -f compose/docker-compose.yml up -d
docker compose -f compose/docker-compose.yml exec app php-fpm -t
docker compose -f compose/docker-compose.yml exec app nginx -t
```

LoongArch64 使用 `compose/docker-compose.loong64.yml`；新环境先创建权限受限的 `compose/secrets/mysql_root_password`，并填写数据库凭据。不要将普通架构和 LoongArch64 两套 Compose 同时启动在同一数据目录上。

重建服务会短暂中断访问。数据库和 Redis 的网络变化需要一起应用，不能只重建 app。

## 仍需部署方处理

1. 轮换数据库 root 和应用账户密码。修改已有 MariaDB 的账户密码，并同步 `compose/db.env` 和站点数据库配置；只改 secret 文件不会改变已初始化数据库的密码。`compose/db.env` 已在 Git 索引中，新增 ignore 不会清除其历史记录，发布前需停止跟踪并处理历史泄露。
2. 配置域名、可信 TLS 证书及 HTTPS 入口。当前默认仍监听 HTTP；HTTPS 模板更新不代表证书和 HTTPS 已启用。反向代理场景应限制后端端口仅供代理访问。
3. 将经验证的基础镜像固定到 digest；Kodbox 下载地址目前返回可变版本，应改用固定版本制品并核验受信 SHA-256。尚未提供可信摘要，因此未填写占位摘要或宣称已锁定。
4. 定期备份数据库、站点和 secret，并验证恢复。

## 兼容性

### Imaginary 与 fileThumb 自动配置

普通架构 Compose 已增加 `imaginary`，不发布宿主机端口，app 通过前端网络访问 `http://imaginary:9000`。启动参数为 `-enable-url-source -concurrency 10 -max-allowed-resolution 500`，资源上限为 8 GiB 内存和 4 CPU。当前所给镜像是 `linux/amd64`，Compose 显式指定该平台；ARM 主机需要模拟运行。LoongArch64 Compose 未添加此镜像，需要先提供可运行的 LoongArch64 镜像。

app 设置 `KODBOX_IMAGINARY_URL` 后，入口在初始化结束、FPM 启动前，以站点用户执行 `/usr/local/bin/configure-imaginary.php`。脚本加载站点配置、合并数据库默认项并初始化缓存及锁，通过 `Model('Plugin')->getConfig/setConfig/changeStatus` 保留其他配置并启用 fileThumb，不改插件源码或直接写数据库。

脚本调用插件原有 `KodImaginary::status()` 检查 `/health`，成功后写入 `coverType=imgnry`、`imgnryOpen=1`、`imgnryStatus=1`、`imgnryHost=http://imaginary:9000`、`imgnryConc=10`，清空该无鉴权服务的 API/URL 签名密钥。每次启动重新应用这些受 Compose 管理的配置；移除环境变量即可停止自动管理。健康检查失败会保留已有插件配置并使 app 启动失败，由重启策略重试。首次使用网页安装的站点，安装完成后需重启 app。

变更部署需重新构建 app 镜像并重建 app 容器。已在当前运行环境验证健康检查、配置读回、重复执行及通过插件 `createThumb` 将 32×16 PNG 转为 16×8 JPEG；容器资源限制读回为 8589934592 字节和 4000000000 NanoCPU。

`putenv`、`exec` 和 `shell_exec` 已允许使用。本地 LibreOffice 转换、FFmpeg 视频处理和 RAR/7z 等特殊格式处理仍取决于所需工具是否安装及具体调用方式；`proc_open`、`popen`、`system` 等函数仍被禁用。Imagick 可通过 `putenv` 设置环境变量，临时目录需可写且空间充足。

当前入口需要设置文件属主并切换用户，因此未强制非 root 启动、全量移除 capabilities 或将整个根文件系统设为只读。这些措施需要先重构初始化与可写目录。
