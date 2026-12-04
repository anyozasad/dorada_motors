<?php
declare(strict_types=1);

/**
 * Lectura de las copias de SQLite previamente verificadas por la API.
 * No importa ni sobrescribe pedidos, productos o existencias de MySQL.
 */
function dashboardLeerRespaldosLocales(mysqli $db, int $idAdmin): array {
    if ($idAdmin <= 0) return [];
    $existe = $db->query("SHOW TABLES LIKE 'respaldo_dashboard_local'");
    if (!$existe || $existe->num_rows === 0) return [];

    $s = $db->prepare(
        "SELECT dispositivo, datos, resumen, checksum, fecha_actualizacion
         FROM respaldo_dashboard_local
         WHERE id_admin=?
         ORDER BY fecha_actualizacion DESC LIMIT 20"
    );
    $s->bind_param('i', $idAdmin);
    $s->execute();
    $salida = [];
    foreach ($s->get_result()->fetch_all(MYSQLI_ASSOC) as $fila) {
        $json = (string)$fila['datos'];
        $valido = hash_equals((string)$fila['checksum'], hash('sha256', $json));
        $datos = $valido ? json_decode($json, true) : null;
        if (!is_array($datos) || ($datos['version'] ?? null) !== 1) {
            $valido = false;
        }
        $cuentas = [];
        foreach (['productos', 'clientes', 'pedidos', 'pagos', 'inventario',
                  'categorias', 'marcas', 'proveedores', 'compras'] as $tabla) {
            $cuentas[$tabla] = $valido && is_array($datos[$tabla] ?? null)
                ? count($datos[$tabla]) : 0;
        }
        $ultimos = [];
        if ($valido) {
            foreach (array_slice((array)($datos['pedidos'] ?? []), -5) as $pedido) {
                if (!is_array($pedido)) continue;
                $ultimos[] = [
                    'numero' => (int)($pedido['id_pedido'] ?? 0),
                    'estado' => substr((string)($pedido['estado_pedido'] ?? ''), 0, 35),
                    'total' => (float)($pedido['total'] ?? 0),
                ];
            }
        }
        $salida[] = [
            'dispositivo' => substr((string)$fila['dispositivo'], 0, 12),
            'fecha' => (string)$fila['fecha_actualizacion'],
            'verificado' => $valido,
            'conteos' => $cuentas,
            'ultimos' => array_reverse($ultimos),
            'resumen' => (string)$fila['resumen'],
            'checksum' => (string)$fila['checksum'],
        ];
    }
    return $salida;
}
