FROM php:8.4-fpm-bookworm AS base
RUN apt-get update && apt-get install -y --no-install-recommends git unzip libpq-dev libicu-dev libzip-dev libonig-dev libpng-dev libjpeg62-turbo-dev libjpeg-turbo-progs libfreetype6-dev libwebp-dev libimage-exiftool-perl poppler-utils util-linux tesseract-ocr tesseract-ocr-spa tesseract-ocr-eng \
 && docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp \
 && docker-php-ext-install -j"$(nproc)" pdo_pgsql pdo_mysql intl zip mbstring bcmath pcntl gd opcache \
 && rm -rf /var/lib/apt/lists/*
# Same extension set as the development image (docker/php/Dockerfile): queues on Redis need it.
RUN pecl install redis-6.3.0 && docker-php-ext-enable redis && php --ri redis >/dev/null
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
WORKDIR /var/www/html
RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"
COPY app/composer.json app/composer.lock ./
RUN composer install --no-dev --no-interaction --prefer-dist --no-progress --no-scripts --optimize-autoloader
COPY app/ ./
# Writable by the account the containers run as. Multisuite runs them as DEV_UID:DEV_GID, the
# owner of the NAS folders (make prod-build passes it); other deployments keep www-data.
ARG APP_UID=33
ARG APP_GID=33
RUN composer dump-autoload --no-dev --optimize --no-interaction \
 && test -f public/build/manifest.json \
 && mkdir -p storage/framework/cache storage/framework/sessions storage/framework/views storage/logs bootstrap/cache \
 && chown -R "$APP_UID:$APP_GID" storage bootstrap/cache
USER ${APP_UID}:${APP_GID}
CMD ["php-fpm"]
