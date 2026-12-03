<?php
declare(strict_types=1);

/**
 * Prueba aislada de la primera cuenta administrativa.
 * Simula una base que ya tiene personal Vendedor/Almacen pero ningún
 * Administrador. No usar contra la base real de la tienda.
 */
$nombreBase = getenv('DB_NAME') ?: '';
if ($nombreBase !== 'dorada_bootstrap_ci_test') {
    throw new RuntimeException(
        'Esta prueba solo puede ejecutarse en dorada_bootstrap_ci_test'
    );
}
$_SERVER['REQUEST_METHOD'] = 'GET';
require_once __DIR__ . '/../dorada_api/conexion.php';

// Solo la base efímera de pruebas: nunca borrar ni alterar clientes reales.
$conexion->query("DELETE FROM usuario WHERE correo LIKE 'smoke-%@bootstrap.invalid'");
$roles = ['Vendedor', 'Almacen'];
foreach ($roles as $i => $rol) {
    $correo = 'smoke-' . $i . '@bootstrap.invalid';
    $hash = password_hash('SoloPrueba_2026', PASSWORD_DEFAULT);
    $stmt = $conexion->prepare(
        "INSERT INTO usuario (nombres,apellidos,correo,contrasena,telefono,estado,rol_sistema)
         VALUES ('Personal','CI',?,?, '', 'Activo',?)"
    );
    $stmt->bind_param('sss', $correo, $hash, $rol);
    $stmt->execute();
}
ob_start();
require __DIR__ . '/../dorada_api/admin_login.php';
$htmlInicial = ob_get_clean();

if (!str_contains($htmlInicial, 'name="crear_admin_inicial"') ||
    !str_contains($htmlInicial, 'Crear administrador y entrar') ||
    str_contains($htmlInicial, 'name="iniciar_admin"')) {
    throw new RuntimeException('El formulario inicial se bloqueó cuando ya había personal');
}

$correo = 'smoke-admin@bootstrap.invalid';
$hash = password_hash('SoloPrueba_2026', PASSWORD_DEFAULT);
$rol = 'Administrador';
$stmt = $conexion->prepare(
    "INSERT INTO usuario (nombres,apellidos,correo,contrasena,telefono,estado,rol_sistema)
     VALUES ('Admin','CI',?,?, '', 'Activo',?)"
);
$stmt->bind_param('sss', $correo, $hash, $rol);
$stmt->execute();

ob_start();
include __DIR__ . '/../dorada_api/admin_login.php';
$htmlLogin = ob_get_clean();
if (!str_contains($htmlLogin, 'name="iniciar_admin"') ||
    str_contains($htmlLogin, 'name="crear_admin_inicial"')) {
    throw new RuntimeException('El formulario de ingreso no aparece tras crear al administrador');
}
echo "OK: personal ya registrado no bloquea crear el primer administrador; ";
echo "tras crearlo aparece el ingreso normal.\n";
