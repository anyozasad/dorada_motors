<?php
// Opcional: configuración privada del hosting compartido. El archivo se
// guarda fuera del directorio web (HOME/www/dorada_api -> HOME).
// Nunca se publica ni se incluye en Git. Docker y XAMPP conservan sus env vars.
$archivoPrivado = dirname(__DIR__, 2) . '/.dorada-motors-config.php';
if (is_file($archivoPrivado)) {
    $valoresPrivados = require $archivoPrivado;
    if (is_array($valoresPrivados)) {
        foreach (['DB_HOST','DB_PORT','DB_NAME','DB_USER','DB_PASS','DORADA_PRODUCTION'] as $nombreVariable) {
            if (isset($valoresPrivados[$nombreVariable])) {
                putenv($nombreVariable . '=' . (string)$valoresPrivados[$nombreVariable]);
            }
        }
    }
}
unset($archivoPrivado, $valoresPrivados, $nombreVariable);
