# Control funcional de 11 etapas — Dorada Motors (Flutter + PHP + MySQL)

**Propósito:** revisar once bloques de avance del proyecto ya desarrollado, relacionando cada actividad con código, pruebas y evidencia que puede comprobar el profesor.

**Alcance y limitación:** no se ha localizado en el repositorio el cuadro/bitácora oficial del profesor con los enunciados de cada una de las once semanas. **Esta matriz es una organización técnica de verificación, no una transcripción ni una sustitución del cronograma original.** No es correcto indicar «11/11 aprobadas» sin cotejar la guía oficial ni instalar la versión final en el celular y en el equipo de evaluación.

**Significado de los estados:** «Código presente» = existe una ruta y función en el repositorio; «Automatizada parcial» = alguna ruta se ejercita en GitHub Actions; «Pendiente de campo» = debe verificarse en Android/XAMPP y registrarse evidencia. La lista de 150 funciones del panel PHP es una matriz adicional, no 150 pruebas individualmente aprobadas.

| Etapa | Actividades que deben revisarse | Evidencia técnica existente | Prueba y criterio de aceptación | Pendiente |
|---|---|---|---|---|
| **01. Alcance y estructura** | 1) Objetivo y actores; 2) necesidades de cliente y administrador; 3) requisitos funcionales/no funcionales; 4) carpetas Flutter/PHP; 5) arquitectura de comunicación | `README.md`, `Flutter/pubspec.yaml`, `PHP/dorada_api/conexion.php` | Verificador de rutas en CI; cotejar RF/RNF con la consigna original | **Cotejar los cuadros oficiales** |
| **02. Interfaces UI/UX** | 1) portada y login; 2) menú de cliente; 3) navegación dashboard; 4) formularios simples en español; 5) diseño responsivo y feedback | `Flutter/lib/screens/login_screen.dart`, `Flutter/lib/screens/admin_mobile_screen.dart`, `PHP/dorada_api/dashboard.php` | `Flutter/test/presentacion_mobile_widget_test.dart`; `PHP/tests/browser_e2e.py` | **Revisar en Samsung** tamaños, colores, mensajes y accesibilidad |
| **03. Accesos y perfiles** | 1) crear cliente; 2) login y logout; 3) permisos de administrador/vendedor/almacén; 4) sesiones y contraseñas; 5) usuario local versus usuario MySQL | `PHP/dorada_api/usuarios.php`, `login.php`, `cliente_auth.php`, `admin_movil.php`, `Flutter/lib/screens/register_screen.dart` | Integración PHP/MySQL, pruebas de sesión Flutter; verificar que cada rol solo ve lo autorizado | **Probar credenciales reales del entorno** |
| **04. Modelo y persistencia** | 1) entidades; 2) PK/FK; 3) relaciones; 4) restricciones y migraciones; 5) guardar/leer sin columnas faltantes | `PHP/dorada_api/dorada_motors.sql`, `PHP/dorada_api/conexion.php` | `PHP/tests/schema_legacy_smoke.php` y MySQL/MariaDB efímeros en CI | **Comprobar la BD concreta de XAMPP sin borrar registros** |
| **05. Catálogo e imágenes** | 1) CRUD productos; 2) categorías y marcas; 3) precios/ofertas; 4) stock y mínimos; 5) fotos de cada repuesto | `PHP/dorada_api/productos.php`, `Flutter/assets/imagenes/`, `PHP/dorada_api/assets/imagenes/` | `Flutter/test/product_image_url_test.dart`, integración administrativa y carga de imágenes | **Verificar fotos nuevas en APK y dashboard** |
| **06. Personas y proveedores** | 1) clientes; 2) direcciones; 3) proveedores; 4) personal y roles; 5) validaciones de correo/duplicados | `PHP/dorada_api/admin_movil_personas.php`, `usuarios.php`, `direcciones.php` | Integración PHP/MySQL de registro/edición y validaciones; registrar desde dashboard y comprobar tabla | **Probar cada formulario en el entorno de exposición** |
| **07. Ventas y pedidos** | 1) búsqueda/carrito; 2) favoritos; 3) entrega y pago escogido; 4) crear pedido y detalle; 5) transacción con descuento stock/Kardex y rollback | `PHP/dorada_api/carrito.php`, `pedidos.php`, `Flutter/lib/screens/local_customer_screen.dart` | `Flutter/test/checkout_validator_test.dart`, `PHP/tests/integration_smoke.py` | **Comparar pedido real y stock antes/después en MySQL** |
| **08. Pagos y comprobantes** | 1) registrar pago; 2) abonos; 3) evitar pagos duplicados; 4) saldo; 5) emitir y visualizar comprobante de demostración | `PHP/dorada_api/pagos.php`, `comprobante_print.php`, `cliente_comprobante.php` | Integración financiera MySQL y permisos de consulta | **Pago Yape/Plin manual; no hay emisión SUNAT** |
| **09. Dashboard y reportes** | 1) métricas; 2) gráficos; 3) compras/inventario; 4) reportes; 5) CSV y alertas de stock | `PHP/dorada_api/dashboard.php`, `admin_movil_finanzas.php`, `exportar_csv.php` | `PHP/tests/dashboard_revision_smoke.php`, Chrome E2E y APIs admin | **Comprobar desde el APK con usuario administrador remoto** |
| **10. Operación offline y sincronización** | 1) guardar en SQLite sin laptop; 2) cliente y admin local comparten la misma copia del teléfono; 3) conservar pedidos pendientes; 4) enviar pedidos a MySQL con clave idempotente; 5) gestionar errores, duplicados y conflictos | `Flutter/lib/services/offline_database.dart`, `admin_offline_repository.dart`, `local_customer_sync.dart` | `Flutter/test/admin_offline_independiente_test.dart`, `local_customer_sync_test.dart` | **Parcial:** clientes/pedidos pueden sincronizarse; productos, pagos y cambios del **administrador local** no se fusionan automáticamente. Requiere PHP/MySQL accesible |
| **11. Calidad, entrega y evidencias** | 1) prueba de botones; 2) análisis Flutter/PHP; 3) MySQL y MariaDB; 4) APK instalable y datos persistidos; 5) capturas/evidencia de cada criterio | `.github/workflows/quality-check.yml`, `.github/workflows/flutter.yml`, `PHP/tests/documentacion/MATRIZ_VALIDACION_FUNCIONAL_150.md` | Revisar **Actions** del commit de entrega; instalar en Android y ejecutar casos reales con XAMPP | **Pendiente:** prueba física del teléfono, BD personal, capturas de cada cuadro y firma/validación del profesor |

## Bloques que no es correcto marcar como terminados

1. **Sincronización integral**: al guardar registros en el administrador SQLite no llegan automáticamente a MySQL. El cliente tiene envío de pedidos con comprobación de servidor, pero la integración de productos, clientes administrativos, inventario y pagos entre ambas bases sigue pendiente.
2. **Servidor remoto**: XAMPP local no funciona con la laptop apagada. Para compartir la base MySQL sin depender de la computadora hay que desplegar la API PHP y MySQL en un servidor estable accesible por internet.
3. **Facturación electrónica**: los comprobantes actuales son de demostración, no boletas electrónicas autorizadas por SUNAT.
4. **Evidencia de la entrega**: GitHub Actions no reemplaza una escritura en **la MySQL concreta** del estudiante ni una ejecución presencial del APK.
5. **Los 150 criterios administrativos**: deben verificarse individualmente, con evidencia, en `MATRIZ_VALIDACION_FUNCIONAL_150.md`.

## Procedimiento de aceptación por cada cuadro

Registrar para cada requisito: **acción → resultado esperado → resultado observado → tabla/ID afectado → captura → aprobado/reprobado**. En un registro de cliente, producto, pedido o pago, **la interfaz no debe decir «guardado en MySQL»** hasta recibir confirmación de la API. En modo SQLite debe identificar expresamente que la información permanece en el dispositivo o está pendiente de enviar.

## Comprobación automatizada

GitHub Actions ejecuta `PHP/tests/verificar_etapas_11.py` como comprobación **estructural** de los once bloques, además de las pruebas de Flutter y del backend PHP/MySQL. El verificador no marca tareas académicas como aprobadas ni modifica datos reales.

> Para verificar literalmente «cada cuadro» de la bitácora del curso, hace falta cotejar esta matriz contra el **documento oficial con las once semanas**, que no aparece en el repositorio actual.
