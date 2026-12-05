<?php
declare(strict_types=1);

// Solo se ejecuta en el contenedor, fuera del directorio público.
if (PHP_SAPI !== 'cli' || getenv('DORADA_PRODUCTION') !== '1') {
    exit(1);
}
$apiDir = getenv('DORADA_API_DIR') ?: '/var/www/html/dorada_api';
require_once $apiDir . '/conexion.php';
require_once $apiDir . '/sistema_bootstrap.php';
try {
    $total = (int)$conexion->query("SELECT COUNT(*) AS total FROM usuario WHERE rol_sistema='Administrador'")->fetch_assoc()['total'];
    // Nunca modificar credenciales de una instalación ya configurada.
    if ($total === 0) {
        $correo = strtolower(trim((string)getenv('DORADA_ADMIN_EMAIL')));
        $clave = (string)getenv('DORADA_ADMIN_PASSWORD');
        if (!filter_var($correo, FILTER_VALIDATE_EMAIL) || strlen($clave) < 16) {
            throw new RuntimeException('Credenciales iniciales no seguras');
        }
        $hash = password_hash($clave, PASSWORD_DEFAULT);
        $stmt = $conexion->prepare("INSERT INTO usuario (nombres,apellidos,correo,contrasena,telefono,estado,rol_sistema) VALUES ('Administrador','',?,?,'','Activo','Administrador')");
        $stmt->bind_param('ss', $correo, $hash);
        $stmt->execute();
        $stmt->close();
    }
    echo 'DORADA_READY';
} catch (Throwable $e) {
    error_log('No se pudo preparar el acceso administrativo de producción');
    exit(1);
}
