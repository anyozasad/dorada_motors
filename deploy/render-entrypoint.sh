#!/bin/sh
set -eu
: "${DB_HOST:?Falta DB_HOST}"
: "${DB_USER:?Falta DB_USER}"
: "${DB_PASS:?Falta DB_PASS}"
: "${DB_NAME:?Falta DB_NAME}"
: "${DORADA_ADMIN_PASSWORD:?Falta la clave inicial del administrador}"
root=/var/www/html/dorada_api
mkdir -p /var/dorada/uploads/productos /var/dorada/data /var/dorada/sessions
# Preservar los archivos escritos durante la operación del sistema.
for carpeta in uploads data; do
  if [ -d "$root/$carpeta" ] && [ ! -L "$root/$carpeta" ]; then
    cp -an "$root/$carpeta/." "/var/dorada/$carpeta/"
    rm -rf "$root/$carpeta"
    ln -s "/var/dorada/$carpeta" "$root/$carpeta"
  elif [ ! -e "$root/$carpeta" ]; then
    ln -s "/var/dorada/$carpeta" "$root/$carpeta"
  fi
done
# Mantener siempre protegidos los datos de auditoría y configuración.
printf 'Require all denied\n' > /var/dorada/data/.htaccess
printf 'Options -Indexes\n<FilesMatch "(?i)\\.(php[0-9]?|phtml|phar|cgi|pl)$">\nRequire all denied\n</FilesMatch>\n' > /var/dorada/uploads/.htaccess
chown -R www-data:www-data /var/dorada/uploads /var/dorada/data /var/dorada/sessions
chmod 0700 /var/dorada/sessions
# Esperar a MySQL antes de iniciar PHP público. Evita una instalación incompleta.
intento=0
until php -r 'mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT); try { $db = new mysqli(getenv("DB_HOST"),getenv("DB_USER"),getenv("DB_PASS"),getenv("DB_NAME"),(int)(getenv("DB_PORT") ?: 3306)); $db->close(); } catch (Throwable $e) { exit(1); }'; do
  intento=$((intento+1))
  [ "$intento" -lt 90 ] || { echo "MySQL no disponible"; exit 1; }
  sleep 3
done
resultado=$(php /opt/dorada/bootstrap-render.php)
[ "$resultado" = "DORADA_READY" ] || { echo "No se completó la preparación de Dorada Motors"; exit 1; }
sed -i "s/Listen 80/Listen ${PORT:-10000}/" /etc/apache2/ports.conf
sed -i "s/:80>/:${PORT:-10000}>/" /etc/apache2/sites-available/000-default.conf
exec apache2-foreground
