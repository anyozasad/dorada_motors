# Alojamiento gratuito para la presentación académica

No contratar servicios de pago. El plan gratuito de Alwaysdata está destinado a uso personal/no comercial; para una presentación académica puede alojar PHP y MariaDB, sujeto a sus límites y condiciones.

1. Crear y verificar la cuenta **Free** en https://www.alwaysdata.com/en/offers/ (sin seleccionar Plus).
2. En el panel crear una base MariaDB vacía para Dorada Motors y un usuario con permisos sobre ella. Configurar un sitio PHP 8.3 o posterior, con raíz HOME/www y HTTPS.
3. Desde el SSH de esa cuenta clonar este repositorio autorizado y ejecutar `bash deploy/instalar-gratis.sh`. Introducir las credenciales exclusivamente en la sesión SSH. La instalación no sobrescribe una base ni archivos existentes.
4. Confirmar que la ruta HTTPS `/dorada_api/conexion_estado.php` responde con estado true y las tablas verificadas. El dashboard está en `/dorada_api/admin_login.php`. El administrador usa la cuenta creada de forma privada, no una clave embebida en Flutter.
5. En GitHub Actions ejecutar Flutter CI con la URL HTTPS real que termina en `/dorada_api`. El flujo verifica el servidor y crea Dorada-Motors-APK-Conectado solo si responde la API. Sin URL solo genera una compilación de pruebas locales.
6. Si se dispone de datos reales de XAMPP, migrarlos mediante una copia de seguridad autorizada antes de utilizar la nueva instalación para operaciones reales. No mezclar con datos de otros proyectos.

Esta alternativa no activa el plan de pago de Render. El alojamiento gratuito no implica disponibilidad garantizada para una tienda comercial.
