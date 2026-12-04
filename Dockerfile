FROM php:8.5-fpm-alpine3.24

# Optional Alpine mirror root, including the /alpine path.
ARG ALPINE_MIRROR=https://dl-cdn.alpinelinux.org/alpine
# entrypoint.sh and dependencies
RUN set -ex; \
    sed -i "s|https://dl-cdn.alpinelinux.org/alpine|${ALPINE_MIRROR%/}|g" /etc/apk/repositories; \
    addgroup -g 101 -S nginx && \
    adduser  -S -D -H -u 101 -h /var/cache/nginx -s /sbin/nologin -G nginx nginx && \
    addgroup -S www && \
    adduser -S -D -H -s /sbin/nologin -G www www && \
    \
    apk update && apk upgrade &&\
    apk add --no-cache \
        bash \
        rsync \
        supervisor \
        imagemagick \
        imagemagick-pdf \
        imagemagick-jpeg \
        imagemagick-raw \
        imagemagick-tiff \
        imagemagick-heic \
        imagemagick-webp \
        imagemagick-svg \
        ffmpeg \
        tzdata \
        unzip \
        p7zip \
        nginx \
        coreutils \
        openjdk25-jre-headless \
        poppler-utils \
        # forward request and error logs to docker log collector
        && ln -sf /dev/stdout /var/log/nginx/access.log \
        && ln -sf /dev/stderr /var/log/nginx/error.log \
        && chown -R www:www /var/lib/nginx \
        && mkdir -p /run/nginx \
        && mkdir -p /var/log/supervisor && \
	cp /usr/share/zoneinfo/Asia/Shanghai /etc/localtime && \
	echo "Asia/Shanghai" > /etc/timezone

ADD conf/supervisord.conf /etc/supervisord.conf

# Copy our nginx config
RUN rm -Rf /etc/nginx/nginx.conf
ADD conf/nginx.conf /etc/nginx/nginx.conf
COPY conf/kodbox-site.conf /etc/nginx/

# nginx site conf
RUN mkdir -p /etc/nginx/sites-available/; \
    mkdir -p /etc/nginx/sites-enabled/; \
    mkdir -p /etc/nginx/ssl/; \
    mkdir /var/www/html/; \
    mkdir -p /docker-entrypoint-hooks.d/pre-installation \
             /docker-entrypoint-hooks.d/post-installation \
             /docker-entrypoint-hooks.d/pre-upgrade \
             /docker-entrypoint-hooks.d/post-upgrade \
             /docker-entrypoint-hooks.d/before-starting; \
    chown -R nginx:root /var/www; \
    chmod -R g=u /var/www

ADD conf/private-ssl.conf /etc/nginx/sites-available/private-ssl.conf
  
# install the PHP extensions we need
RUN set -ex; \
    \
    apk add --no-cache --virtual .build-deps \
        $PHPIZE_DEPS \
        autoconf \
        freetype-dev \
        icu-dev \
        libevent-dev \
        libjpeg-turbo-dev \
        libmcrypt-dev \
        libpng-dev \
        libmemcached-dev \
        libxml2-dev \
        libzip-dev \
        openldap-dev \
        pcre-dev \
        libwebp-dev \
        bzip2-dev \
        gettext-dev \
        curl-dev \
        imagemagick-dev \
    ; \
    \
    docker-php-ext-configure ftp --with-ftp-ssl; \
    docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp; \
    docker-php-ext-configure intl; \
    docker-php-ext-configure ldap; \
    docker-php-ext-install -j "$(nproc)" \
        bcmath \
        exif \
        ftp \
        gd \
        intl \
        ldap \
        pcntl \
        pdo_mysql \
        mysqli \
        zip \
        bz2 \
        gettext \
#        sockets \
    ; \
    \
# pecl will claim success even if one install fails, so we need to perform each install separately
    pecl install imagick-3.8.1; \
    pecl install memcached-3.4.0 \
        --configureoptions 'enable-memcached-igbinary="yes"'; \
    pecl install redis-6.3.0 \
        --configureoptions 'enable-redis-igbinary="yes" enable-redis-zstd="yes" enable-redis-lz4="yes"'; \
    # pecl install mcrypt-1.0.5; \
    # pecl install swoole-5.1.1; \
    \
    docker-php-ext-enable \
        imagick \
        memcached \
        redis \
        # mcrypt \
        # swoole \
    ; \
    rm -r /tmp/pear; \
    \
    runDeps="$( \
        scanelf --needed --nobanner --format '%n#p' --recursive /usr/local/lib/php/extensions \
            | tr ',' '\n' \
            | sort -u \
            | awk 'system("[ -e /usr/local/lib/" $1 " ]") == 0 { next } { print "so:" $1 }' \
    )"; \
    apk add --no-network --virtual .kodbox-phpext-rundeps $runDeps; \
    apk del --no-network .build-deps

# tweak php-fpm config
ENV php_vars=/usr/local/etc/php/conf.d/docker-vars.ini
RUN { \
        echo 'opcache.enable=1'; \
        echo 'opcache.interned_strings_buffer=32'; \
        echo 'opcache.max_accelerated_files=10000'; \
        echo 'opcache.memory_consumption=128'; \
        echo 'opcache.save_comments=1'; \
        echo 'opcache.revalidate_freq=60'; \
        echo 'opcache.jit=1255'; \
        echo 'opcache.jit_buffer_size=128M'; \
    } > "${PHP_INI_DIR}/conf.d/opcache-recommended.ini"; \
    \
    echo "cgi.fix_pathinfo=0" > ${php_vars} &&\
    echo "upload_max_filesize = 512M"  >> ${php_vars} &&\
    echo "post_max_size = 512M"  >> ${php_vars} &&\
    echo "memory_limit = 512M"  >> ${php_vars} && \
    echo "max_execution_time = 3600"  >> ${php_vars} && \
    echo "max_input_time = 3600"  >> ${php_vars}

COPY conf/php-fpm.conf /usr/local/etc/php-fpm.d/www.conf
COPY conf/php-security.ini /usr/local/etc/php/conf.d/zz-security.ini
COPY conf/configure-imaginary.php /usr/local/bin/configure-imaginary.php
RUN printf '%s\n' 'include=/usr/local/etc/php-fpm.d/www.conf' > /usr/local/etc/php-fpm.conf \
    && php-fpm -t && nginx -t

VOLUME /var/www/html

RUN set -ex; \
    curl -fsSL -o kodbox.zip \
		"https://api.box.kodcloud.com/?app/version&download=server.link"; \
    unzip kodbox.zip -d /usr/src/kodbox/; \
    curl -fsSL -o update.zip \
		"https://api.box.kodcloud.com/?app/version&download=server.linkUpdate"; \
    mv update.zip /usr/src/kodbox/; \
    sed -i "s/MyISAM/InnoDB/g" /usr/src/kodbox/app/controller/install/data/mysql.sql; \
    rm kodbox.zip

COPY entrypoint.sh /

EXPOSE 80 443

ENTRYPOINT ["/entrypoint.sh"]
CMD ["supervisord","-n","-c","/etc/supervisord.conf"]
