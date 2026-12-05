<?php
declare(strict_types=1);
// Se almacena fuera del área pública mediante data/.htaccess.
function guardarAuditoriaMovil(array $usuario,string $accion,array $datos): void {
    $referencias=[];
    foreach (['id_producto','id_usuario','id_pedido','id_pago','id_compra','id_proveedor','id_direccion','id_solicitud','id_categoria','id_marca'] as $k) {
        if (isset($datos[$k]) && is_scalar($datos[$k])) $referencias[$k]=substr((string)$datos[$k],0,40);
    }
    $registro=[
      'fecha'=>date('Y-m-d H:i:s'),'id_usuario'=>(int)$usuario['id_usuario'],
      'usuario'=>(string)$usuario['correo'],'rol'=>(string)$usuario['rol_sistema'],
      'modulo'=>'Aplicación móvil','accion'=>$accion,'detalle'=>json_encode($referencias),
    ];
    $dir=__DIR__.'/data';
    if (!is_dir($dir)) @mkdir($dir,0775,true);
    if (@file_put_contents($dir.'/auditoria.jsonl',json_encode($registro,JSON_UNESCAPED_UNICODE|JSON_UNESCAPED_SLASHES).PHP_EOL,FILE_APPEND|LOCK_EX)===false) {
        error_log('No se pudo registrar auditoría móvil Dorada Motors');
    }
}
function leerAuditoriaComercial(): array {
    $archivo=__DIR__.'/data/auditoria.jsonl';
    $f=@fopen($archivo,'rb');
    if (!$f) return [];
    $registros=[];
    try {
        if (!flock($f,LOCK_SH)) return [];
        $info=fstat($f);
        $inicio=max(0,(int)($info['size']??0)-512*1024);
        if ($inicio>0) { fseek($f,$inicio); fgets($f); }
        while (($linea=fgets($f))!==false) {
            $fila=json_decode($linea,true);
            if (!is_array($fila)) continue;
            $registros[]=[
                'fecha'=>(string)($fila['fecha']??''),
                'actor'=>(string)($fila['usuario']??'').' · '.(string)($fila['rol']??''),
                'accion'=>(string)($fila['accion']??''),
                'referencias'=>(string)($fila['detalle']??''),
            ];
        }
    } finally { fclose($f); }
    return array_slice(array_reverse($registros),0,500);
}
