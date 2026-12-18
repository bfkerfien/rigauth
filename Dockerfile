FROM php:8.3-fpm-alpine
RUN apk add --no-cache bash git unzip icu-dev libzip-dev oniguruma-dev libxml2-dev curl-dev mariadb-client \
    && apk add --no-cache --virtual .redis-build-deps $PHPIZE_DEPS \
    && pecl install redis \
    && docker-php-ext-enable redis \
    && apk del .redis-build-deps \
    && docker-php-ext-install pdo_mysql bcmath intl opcache pcntl mbstring xml curl
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
WORKDIR /var/www/rigauth
COPY composer.json ./
RUN composer install --no-dev --no-interaction --prefer-dist --no-scripts --no-autoloader
COPY . .
RUN composer dump-autoload --optimize \
    && mkdir -p storage/framework/cache/data storage/framework/sessions storage/framework/views storage/logs storage/app/private storage/app/public bootstrap/cache \
    && chown -R www-data:www-data storage bootstrap/cache
USER www-data
CMD ["php-fpm"]
