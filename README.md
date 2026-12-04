# 可道云docker镜像

[![buildx](https://github.com/KodCloud-dev/docker/actions/workflows/image.yml/badge.svg)](https://github.com/KodCloud-dev/docker/actions/workflows/image.yml)

## 1. 快速启动

```bash
docker run -d -p 80:80 kodcloud/kodbox
```

## 2. 实现数据持久化——创建数据目录并在启动时挂载

```bash
mkdir /data
docker run -d -p 80:80 -v /data:/var/www/html kodcloud/kodbox
```

## 3. 以https方式启动

- 使用已有ssl证书
  - 证书格式必须是 `fullchain.pem`  `privkey.pem`
  
    ```bash
    docker run -d -p 443:443  -v "你的证书目录":/etc/nginx/ssl --name kodbox kodcloud/kodbox
    ```

## 4. [使用docker-compose同时部署数据库（推荐）](https://github.com/KodCloud-dev/docker)

```bash
git clone https://github.com/KodCloud-dev/docker.git kodbox
cd kodbox/compose
cp db.env.example db.env
cp redis.env.example redis.env
install -d -m 0700 secrets
```

在 `db.env` 中设置应用数据库密码，在 `redis.env` 中按需设置 Redis 密码，在 `secrets/mysql_root_password` 中保存 MariaDB root 密码，然后启动服务。已有部署继续使用当前凭据文件。

```bash
docker compose up -d --build
```

应用默认通过宿主机的 `http://127.0.0.1:8000` 访问。公网访问和 Redis 认证配置见 [安全部署说明](SECURITY.md)。

## 通过环境变量自动配置

kodbox容器支持通过环境变量自动配置。您可以在首次运行时预先配置安装页面上要求的所有内容。要启用自动配置，请通过以下环境变量设置数据库连接。

**MYSQL/MariaDB**:

- `MYSQL_DATABASE` 数据库名.
- `MYSQL_USER` 数据库用户.
- `MYSQL_PASSWORD` 数据库用户密码.
- `MYSQL_HOST` 数据库服务地址.
- `MYSQL_PORT` 数据库端口，默认3306

如果设置了任何值，则在首次运行时不会在安装页面中询问这些值。通过使用数据库类型的所有变量完成配置后，您可以通过设置管理员和密码（仅当您同时设置这两个值时才有效）来配置kodbox实例：

- `KODBOX_ADMIN_USER` 管理员用户名.
- `KODBOX_ADMIN_PASSWORD` 管理员密码.
- `RANDOM_ADMIN_PASSWORD` 值为·true·时生成随机密码，从日志查看.

**redis/memcached**:

- `REDIS_HOST` redis地址.
- `REDIS_PASSWORD` 在 `compose/redis.env` 中设置，用于 Redis 的 `requirepass` 和 KodBox 首次自动安装。

**uid/gid**:

- `PUID` 和 `PGID` 设置站点及 PHP-FPM 工作进程账户 `nginx` 的 UID 和 GID。Nginx 工作进程使用单独的 `www` 账户。

**站点自动更新**:

- `KODBOX_AUTO_UPDATE` 默认 `1`，镜像内 kodbox 版本较新时自动覆盖升级已有站点。
- 设置为 `0` 时，保留已有站点版本和文件，跳过镜像升级覆盖、升级赋权和 `pre-upgrade`/`post-upgrade` 钩子；`before-starting` 钩子仍执行。
- 首次部署（`/var/www/html` 为空，忽略初始化锁文件）仍正常初始化；已有子目录站点（例如 NFS 挂载到 `/var/www/html/kodbox`）也会保留，不要求根目录存在 `config/version.php`。此开关只控制容器启动时的镜像覆盖，不影响 kodbox 后台手动更新；PHP、Nginx 等运行环境仍随新镜像更新。
- `KODBOX_UPDATE=1` 也遵守此开关，不会强制覆盖已有站点。

在 Compose 的 `app` 服务中配置，重建容器后生效：

```yaml
environment:
  - KODBOX_AUTO_UPDATE=0
```

**PHP参数**

同时设置以下四项才会覆盖默认的 PHP-FPM 进程池配置。

- `FPM_MAX` php-fpm最大进程数, 默认50
- `FPM_START` php-fpm初始进程数, 默认10
- `FPM_MIN_SPARE` php-fpm最小空闲进程数, 默认10
- `FPM_MAX_SPARE` php-fpm最大空闲进程数, 默认30

## 其他设置

- [自定义容器IP](https://docs.kodcloud.com/setup/docker/#ip)
- [挂载NFS卷](https://docs.kodcloud.com/setup/docker/#nfs)
- [挂载SMB卷](https://docs.kodcloud.com/setup/docker/#cifssmb)

### PHP 安全更新与站点权限

主架构使用 Dockerfile 中的 `php:8.5-fpm-alpine3.24`。应用 PHP 安全更新需要重新构建镜像并重建应用容器。Compose 使用本仓库的 Dockerfile 构建应用镜像。

首次安装或镜像内的 kodbox 新版本覆盖站点后，入口脚本会在安装程序或升级后钩子运行前，
将 `/var/www/html`（包含持久化站点文件）的所有者修复为 `nginx:nginx`，
兼容 `PUID`/`PGID`，并确保所有者可读写文件、可进入目录。不会沿符号链接修改站点外的目标。
以非 root 用户运行时不更改所有者，挂载目录需要预先授予该用户所有权。

## 龙芯 LoongArch64 镜像

使用独立的 `Dockerfile.loong64`，基础镜像为
`lcr.loongnix.cn/library/php:8.4-alpine-fpm`。请在 LoongArch64 节点原生构建：

```bash
docker build -f Dockerfile.loong64 -t kodbox:loong64 .
docker run -d --name kodbox-loong64 -p 8080:80 \
  -v kodbox-loong64-data:/var/www/html kodbox:loong64
```

打开 `http://节点IP:8080` 完成安装。Compose 的 `app` 服务也可以使用
`image: kodbox:loong64`。

### 龙芯版 Docker Compose 示例

[`compose/docker-compose.loong64.yml`](compose/docker-compose.loong64.yml) 使用以下镜像：

- 可道云：从 `Dockerfile.loong64` 构建为 `kodbox-local:hardened-loong64`
- MariaDB：`lcr.loongnix.cn/library/mariadb:13.1.1`
- Redis：`lcr.loongnix.cn/library/redis:8.8.1-alpine`

启动前创建 `compose/secrets/mysql_root_password`，复制并配置 `compose/db.env`（`MYSQL_DATABASE`、`MYSQL_USER`、`MYSQL_PASSWORD`）和 `compose/redis.env`。在龙芯节点运行：

```bash
cd compose
docker compose -f docker-compose.loong64.yml up -d --build
```

默认从宿主机访问 `http://127.0.0.1:8000`，数据库和站点分别持久化到 `compose/db` 和
`compose/site`。应用容器的文件描述符软、硬限制均为 `51200`。

### 构建说明

直接使用基础镜像内的 PHP-FPM，搭配项目的 Nginx、Supervisor 和入口脚本，
支持现有环境变量与持久化目录。
安装 GD、Intl、LDAP、MySQL、Zip、Imagick、Memcached、Redis 等扩展；
Java 使用 OpenJDK 21 无界面运行时。关闭 PHP JIT。

默认使用 8 个编译任务，可通过 `--build-arg BUILD_JOBS=4` 降低构建资源占用。
如节点 Docker 桥接网络无法访问软件源，可在构建时加 `--network host`。
构建阶段的 Alpine 软件源默认使用阿里云镜像，最终镜像恢复基础镜像的软件源配置。可通过 `--build-arg ALPINE_MIRROR=https://dl-cdn.alpinelinux.org/alpine` 切换。
构建需要访问 Alpine 软件源、PECL 和可道云下载接口。
基础镜像标签及可道云下载内容会更新，需要固定版本时可通过
`--build-arg PHP_BASE=lcr.loongnix.cn/library/php@sha256:实际摘要` 固定基础镜像。
