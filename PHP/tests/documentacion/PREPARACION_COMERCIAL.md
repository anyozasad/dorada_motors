# Preparación comercial — Dorada Motors

La revisión mantiene las funciones del cliente y del administrador. Las operaciones
locales usan SQLite; PHP y MySQL siguen siendo una instalación diferente.

## Mejoras de esta revisión
- Bloqueo temporal tras cinco intentos administrativos incorrectos y cambio de contraseña desde Gestión.
- Historial de operaciones locales con actor/identificadores y campos comerciales permitidos,
  sin almacenar contraseñas, tokens o formularios completos. Últimos 10 000 eventos
  locales; consulta de los últimos 500. Es un registro operativo, no un sistema
  inmutable contra un dispositivo comprometido.
- Auditoría PHP disponible para el rol Administrador, incluida actividad de la API móvil
  autenticada. El archivo de auditoría está protegido por la configuración del servidor.
- Exportación de reportes e historial CSV desde el selector de archivos Android.
- Filtro de stock crítico y agotado; mantener cantidades y precios reales.
- Respaldo manual con AES-256-GCM y PBKDF2-HMAC-SHA256, sal y nonce aleatorios.
  Cifrado en Android antes de escribir a la ubicación elegida. No se exportan
  credenciales administrativas o tokens. Incluye huellas de acceso de clientes,
  registros de negocio y fotos locales existentes. Conservar la contraseña de copia
  por separado; no hay recuperación de una contraseña olvidada.
- Restaurar solo en una instalación nueva no modificada, autenticada como propietario.
  No se fusiona con la base activa. Carritos, favoritos y preferencias personales
  no se incluyen en la copia comercial. Los archivos CSV no están cifrados.
  No guardar ni enviar datos de clientes en ubicaciones públicas.

## Antes de comercializar
1. Probar actualización de APK sin pérdida de datos, exportar/recuperar copia en un
   segundo Android (incluidas fotografías y cuenta de cliente), giro de pantalla,
   cancelar selector, archivo dañado y contraseña incorrecta.
2. Obtener clave de firma de publicación bajo custodia del propietario. La firma
   de desarrollo usada hasta ahora no es una firma comercial estable. No desinstalar
   una instalación con datos antes de exportar una copia recuperable.
3. Decidir si se vende como instalación autónoma o servicio multi-dispositivo. Para
   lo segundo se necesita servidor HTTPS, usuario MySQL restringido, aislamiento de
   negocios y sincronización comprobada. No se han contratado servicios.
4. Sustituir catálogo de ejemplo por inventario real y verificar precios/stock.
5. Preparar privacidad, condiciones comerciales, soporte, licencia, mantenimiento
   y tratamiento de datos personales. No confundir comprobantes internos con los
   autorizados por SUNAT; integrar emisión fiscal si corresponde. Pagos digitales
   actuales se verifican manualmente; no hay cobros automáticos.
6. Validar en equipos físicos, revisar seguridad y rendimiento, y firmar aceptación
   con el propietario. Las pruebas automatizadas no sustituyen esos pasos.

## Control de caja de la instalación Android independiente

Caja abre con fondo, asigna cobros en efectivo confirmados durante la sesión, registra ingresos y gastos manuales y conserva cierres con diferencia. Los cobros sin caja abierta no se asignan retroactivamente. Finanzas distingue ventas brutas, cobros confirmados, devoluciones, gastos y compras; no afirma utilidad contable ni pagos a proveedores no registrados. Devoluciones completas solo de pedidos completados y pagados íntegramente, previa confirmación del reembolso real y recepción del producto en condiciones de venta. No se ejecuta una transferencia bancaria. El historial de pedidos y comprobantes internos se conserva. Para efectivo se exige caja abierta y saldo suficiente. Código de producto/barras admite digitación y búsqueda; no incluye lector por cámara. No se implementan todavía devoluciones parciales, productos averiados, cálculo de utilidad con costo histórico, sucursales, SUNAT o pasarela automática. Estas funciones nuevas de caja y devoluciones son exclusivas del SQLite independiente, no del PHP/MySQL.

La venta rápida de mostrador registra un pedido completado y el cobro confirmado en una misma operación, exige caja abierta para efectivo y valida el precio final. Se admite consumidor final sin credenciales. El código puede ingresarse manualmente o mediante lector externo que actúe como teclado; no equivale a escaneo por cámara. Garantías registra la solicitud y resolución administrativa asociada al pedido y producto, sin ejecutar cambios de inventario automáticos.

## Extensión de presentación

Lector por cámara con modelo Android incluido (requiere permiso y prueba física). Exportación de PDF paginado y XLSX con datos numéricos y cadenas seguras; el PDF resume con truncamiento visual de campos extensos, el CSV/XLSX mantiene el texto completo. Costos referenciales se registran por producto y se congelan en nuevas líneas de venta. El margen bruto se calcula sobre ventas completadas y reversiones, sin imputar costos desconocidos ni presentarlo como utilidad neta. No hay costeo contable automático de compras o historial anterior inventado.

Control de proveedores: compras nuevas generan saldo pendiente, se registran abonos confirmados por el responsable, con control de saldo; efectivo descuenta caja y se evita contabilizarlo dos veces. Compras antiguas requieren verificación de ausencia de abonos antes de activar su control. Se añadió consulta de clientes frecuentes y filtro de ofertas por precio promocional existente. No se implementó un programa de canje de puntos ni cupones. Nombre comercial y logotipo dentro de la tienda local son personalizables; no cambia el icono de instalación ni el logotipo inicial del APK. Sucursales reales, sincronización, integración tributaria y pagos externos requieren un alcance de servidor y credenciales de negocio.
