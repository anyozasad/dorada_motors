#!/usr/bin/env bash
# Instalación inicial para hosting PHP/MariaDB compartido (Alwaysdata Free).
# Ejecutar por SSH en la cuenta del alojamiento, nunca en un navegador.
set -euo pipefail
umask 077
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
target="$HOME/www/dorada_api"
private="$HOME/.dorada-motors-config.php"
if [[ -e "$target" || -e "$private" ]]; then
  echo "Ya existe una instalación o configuración. No se sobrescribirá ningún dato."
  exit 1
fi
read -rp "Servidor MariaDB (según el panel): " DB_HOST
read -rp "Nombre de la base previamente creada: " DB_NAME
read -rp "Usuario MariaDB con permisos en esa base: " DB_USER
read -rsp "Contraseña MariaDB: " DB_PASS
echo
read -rp "Correo del administrador: " DORADA_ADMIN_EMAIL
read -rsp "Contraseña nueva del administrador (mínimo 16 caracteres): " DORADA_ADMIN_PASSWORD
echo
if [[ ! "$DB_NAME" =~ ^[A-Za-z0-9_]{1,64}$ || -z "$DB_HOST" || -z "$DB_USER" || -z "$DB_PASS" || ${#DORADA_ADMIN_PASSWORD} -lt 16 ]]; then
  echo "Datos de configuración incompletos o inválidos."
  exit 1
fi
export DB_HOST DB_NAME DB_USER DB_PASS DORADA_ADMIN_EMAIL DORADA_ADMIN_PASSWORD
export DB_PORT=3306 DORADA_PRODUCTION=1
export DORADA_PRIVATE_PATH="$private"
export DORADA_API_DIR="$target"
# Verificación previa de las credenciales y de que la base es nueva.
php -r 'mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);
try {
  $db = new mysqli(getenv("DB_HOST"), getenv("DB_USER"), getenv("DB_PASS"), getenv("DB_NAME"), 3306);
  if ($db->query("SHOW TABLES")->num_rows !== 0) {
    fwrite(STDERR, "La base ya contiene tablas. Se requiere una migración explícita, no una instalación nueva.\n"); exit(1);
  }
  if (!filter_var(getenv("DORADA_ADMIN_EMAIL"), FILTER_VALIDATE_EMAIL)) exit(1);
} catch (Throwable $e) { fwrite(STDERR, "No se pudo verificar la base MariaDB.\n"); exit(1); }'
php -r '$cfg=[]; foreach (["DB_HOST","DB_PORT","DB_NAME","DB_USER","DB_PASS","DORADA_PRODUCTION"] as $k) $cfg[$k]=getenv($k);
$path=getenv("DORADA_PRIVATE_PATH"); $f=fopen($path,"x"); if (!$f) exit(1);
chmod($path,0600); fwrite($f,"<?php\nreturn ".var_export($cfg,true).";\n"); fclose($f);'
mkdir -p "$HOME/www" "$target"
cp -R "$repo_dir/PHP/dorada_api/." "$target/"
mkdir -p "$target/uploads/productos" "$target/data"
chmod -R u+rwX "$target"
find "$target" -type d -exec chmod 755 {} +
find "$target" -type f -exec chmod 644 {} +
printf 'Options -Indexes\n<FilesMatch "(?i)\\.(php[0-9]?|phtml|phar|cgi|pl)$">\nRequire all denied\n</FilesMatch>\n' > "$target/uploads/.htaccess"
chmod 644 "$target/uploads/.htaccess"
resultado=$(php "$repo_dir/deploy/bootstrap-render.php")
unset DB_PASS DORADA_ADMIN_PASSWORD
[[ "$resultado" == "DORADA_READY" ]] || { echo "No se completó la preparación. Revisar antes de publicar."; exit 1; }
echo "Dorada Motors preparado. Configura el sitio PHP con raíz HOME/www y HTTPS."
echo "Verifica /dorada_api/conexion_estado.php antes de compilar el APK conectado."
