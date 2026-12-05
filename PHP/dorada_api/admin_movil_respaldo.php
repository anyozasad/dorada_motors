<?php
/**
 * Respaldo privado del dashboard SQLite en MySQL.
 *
 * NO modifica tablas operativas de productos/ventas: IDs locales difieren de
 * los IDs MySQL. No almacenar contraseñas ni hashes de acceso local.
 * Acceso autenticado por token administrativo (solo Administrador).
 */
if ($metodo === 'POST' && $accion === 'respaldo_local_guardar' ||
    $metodo === 'GET' && ($_GET['vista'] ?? '') === 'respaldo_local') {
    if ($rol !== 'Administrador') {
        movilResponder(['estado'=>false,
            'mensaje'=>'Solo el administrador puede guardar respaldos'],
            403);
    }
    $conexion->query("CREATE TABLE IF NOT EXISTS respaldo_dashboard_local (
        id_admin INT NOT NULL,
        dispositivo CHAR(40) NOT NULL,
        datos LONGTEXT NOT NULL,
        resumen VARCHAR(300) NOT NULL DEFAULT '',
        checksum CHAR(64) NOT NULL,
        fecha_actualizacion DATETIME NOT NULL,
        PRIMARY KEY (id_admin, dispositivo),
        CONSTRAINT fk_respaldo_local_admin FOREIGN KEY (id_admin)
          REFERENCES usuario(id_usuario) ON DELETE CASCADE
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

    if ($metodo === 'GET') {
        $s = $conexion->prepare("SELECT dispositivo,checksum,
             resumen,fecha_actualizacion, OCTET_LENGTH(datos) AS bytes
             FROM respaldo_dashboard_local
             WHERE id_admin=? ORDER BY fecha_actualizacion DESC");
        $idAdmin = (int)$u['id_usuario'];
        $s->bind_param('i',$idAdmin);
        $s->execute();
        movilResponder(['estado'=>true,
            'items'=>$s->get_result()->fetch_all(MYSQLI_ASSOC)]);
    }

    $dispositivo = trim((string)($datos['dispositivo'] ?? ''));
    $respaldo = $datos['respaldo'] ?? null;
    if (!preg_match('/^[a-f0-9]{40}$/',$dispositivo) || !is_array($respaldo) ||
        ($respaldo['version'] ?? null) !== 1) {
        movilResponder(['estado'=>false,'mensaje'=>'Respaldo local inválido'],422);
    }
    foreach (['productos','clientes','pedidos','pagos',
              'inventario','categorias','marcas','proveedores'] as $tabla) {
        if (!isset($respaldo[$tabla]) || !is_array($respaldo[$tabla])) {
            movilResponder(['estado'=>false,
                'mensaje'=>'Respaldo incompleto: '.$tabla],422);
        }
    }
    // Nunca permitir transferir material de autenticación SQLite.
    foreach (['accesos_clientes','hash','salt','contrasena','token'] as $llave) {
        if (array_key_exists($llave,$respaldo)) {
            movilResponder(['estado'=>false,
                'mensaje'=>'El respaldo incluye información de acceso prohibida'],422);
        }
    }
    // Validar también claves anidadas. Un cliente manipulado podría
    // enviar hashes o contraseñas dentro de productos/clientes aunque
    // no existan entre las claves principales del respaldo.
    $nodos = 0;
    $inspeccionar = function ($valor, int $profundidad = 0) use (&$inspeccionar, &$nodos): void {
        if (++$nodos > 30000 || $profundidad > 20) {
            movilResponder(['estado'=>false,
                'mensaje'=>'El respaldo contiene demasiados registros'],413);
        }
        if (!is_array($valor)) return;
        foreach ($valor as $clave => $item) {
            if (is_string($clave) && preg_match(
                '/^(?:contrasena|contraseña|password|hash|salt|token|api_key|secret)$/iu',
                $clave
            )) {
                movilResponder(['estado'=>false,
                    'mensaje'=>'El respaldo incluye información de acceso prohibida'],422);
            }
            if (is_array($item)) $inspeccionar($item, $profundidad + 1);
        }
    };
    $inspeccionar($respaldo);

    $texto = json_encode($respaldo,
        JSON_UNESCAPED_UNICODE|JSON_UNESCAPED_SLASHES);
    if ($texto === false || strlen($texto) > 2 * 1024 * 1024) {
        movilResponder(['estado'=>false,
            'mensaje'=>'El respaldo supera el tamaño permitido de 2 MB'],413);
    }
    $checksum = hash('sha256', $texto);
    $resumen = sprintf('Productos: %d · Clientes: %d · Pedidos: %d',
        count($respaldo['productos']), count($respaldo['clientes']),
        count($respaldo['pedidos']));
    $idAdmin = (int)$u['id_usuario'];
    $s = $conexion->prepare("INSERT INTO respaldo_dashboard_local
       (id_admin, dispositivo,datos,resumen,checksum,fecha_actualizacion)
       VALUES (?,?,?,?,?,NOW())
       ON DUPLICATE KEY UPDATE
           datos=VALUES(datos),resumen=VALUES(resumen),
           checksum=VALUES(checksum),fecha_actualizacion=NOW()");
    $s->bind_param('issss',$idAdmin,$dispositivo,$texto,$resumen,$checksum);
    $s->execute();
    // Verificación de lectura después de guardar. No anunciar éxito
    // si MySQL no devuelve la misma suma de comprobación.
    $v = $conexion->prepare("SELECT checksum FROM respaldo_dashboard_local
         WHERE id_admin=? AND dispositivo=?");
    $v->bind_param('is',$idAdmin,$dispositivo);
    $v->execute();
    $confirmado = $v->get_result()->fetch_assoc();
    if (($confirmado['checksum'] ?? '') !== $checksum) {
        movilResponder(['estado'=>false,
            'mensaje'=>'MySQL no pudo verificar el respaldo'],500);
    }
    movilResponder(['estado'=>true,'mensaje'=>'Respaldo confirmado en MySQL',
        'checksum'=>$checksum,'bytes'=>strlen($texto)]);
}
