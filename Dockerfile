# Backend Dorada Motors listo para alojamiento con PHP + Apache + MySQL.
# El teléfono usa https://dominio-publico/dorada_api, nunca localhost.
FROM php:8.3-apache

RUN docker-php-ext-install mysqli pdo_mysql \
    && a2enmod headers rewrite \
    && sed -i '/<Directory \/var\/www\/>/,/<\/Directory>/s/AllowOverride None/AllowOverride All/' /etc/apache2/apache2.conf

COPY PHP/dorada_api/ /var/www/html/dorada_api/

RUN mkdir -p /var/www/html/dorada_api/uploads/productos \
      /var/www/html/dorada_api/data \
    && chown -R www-data:www-data \
      /var/www/html/dorada_api/uploads /var/www/html/dorada_api/data \
    && printf '%s\n' '<?php header("Location: /dorada_api/index.php", true, 302); exit;' > /var/www/html/index.php

# Railway proporciona PORT en ejecución; Apache escucha ese puerto.
ENV PORT=8080
EXPOSE 8080
CMD ["sh", "-c", "sed -i \"s/Listen 80/Listen ${PORT:-8080}/\" /etc/apache2/ports.conf && sed -i \"s/:80>/:${PORT:-8080}>/\" /etc/apache2/sites-available/000-default.conf && exec apache2-foreground"]
