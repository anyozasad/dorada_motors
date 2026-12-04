# Dorada Motors · Servidor público para el APK

El repositorio incluye un `Dockerfile` que publica **solo PHP/dorada_api**
mediante PHP 8.3 + Apache, con extensiones `mysqli` y `pdo_mysql`.
No publica la carpeta Flutter ni pruebas internas. Las reglas de
`.htaccess` protegen archivos SQL, registros y directorios.

## Configuración mínima del servicio web

- Desplegar el repositorio `anyozasad/dorada_motors` usando el `Dockerfile` de la raíz.
- Adjuntar un servidor MySQL accesible desde ese contenedor y una base persistente.
- Variables de entorno del servicio PHP: `DB_HOST`, `DB_PORT`, `DB_USER`,
  `DB_PASS`, `DB_NAME=dorada_motors`.
- Opcional: `APP_ORIGINS` con los dominios autorizados del sitio Flutter Web;
  no usar `*` para la API con sesiones.
- Asignar un dominio público HTTPS. La dirección del APK será
  `https://dominio-publico/dorada_api`.
- Comprobar `https://dominio-publico/dorada_api/conexion_estado.php`:
  debe devolver `estado: true`, `api: dorada_motors` y al menos 18 tablas.
- Crear la cuenta administrativa en `/dorada_api/admin_login.php` por primera vez;
  usar después esas mismas credenciales en el login principal del APK.

## Persistencia y seguridad

**No se ha desplegado ni contratado alojamiento automáticamente.**
La instancia no estará disponible sin la configuración y puesta en marcha
del servicio y de MySQL. El sistema debe usar HTTPS para credenciales.
Los contenedores pueden reiniciarse: configurar almacenamiento persistente
para `/var/www/html/dorada_api/uploads/productos`, porque los archivos
cargados se perderían si se usa solamente el almacenamiento temporal.
No compartir contraseñas del servidor ni exponer los puertos MySQL públicamente.

El dashboard local del celular guarda en SQLite incluso con la laptop apagada.
El botón de respaldo envía una **copia comercial** a MySQL cuando el servidor está
disponible, visible en el panel PHP, sección `Datos del celular`.
Este respaldo **no fusiona automáticamente** el stock, los pedidos
ni los identificadores locales con las tablas operativas de MySQL.
