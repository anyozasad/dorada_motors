#!/usr/bin/env python3
"""Revisa 11 áreas del código Dorada Motors; NO certifica ejecución presencial.

Ejecutar en CI junto a Flutter tests e integración con MySQL y MariaDB.
No inventa requisitos de la bitácora oficial; solamente hace comprobaciones
reproducibles de rutas, dependencias y contratos que existen en este repositorio.
"""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]

ETAPAS = [
    ("01 · Estructura del proyecto", [
        "README.md", "Flutter/pubspec.yaml",
        "PHP/dorada_api/conexion.php",
    ]),
    ("02 · Interfaz móvil y administración", [
        "Flutter/lib/screens/login_screen.dart",
        "Flutter/lib/screens/admin_mobile_screen.dart",
        "PHP/dorada_api/dashboard.php",
    ]),
    ("03 · Registro, inicio de sesión y permisos", [
        "Flutter/lib/screens/register_screen.dart",
        "PHP/dorada_api/login.php",
        "PHP/dorada_api/cliente_auth.php",
        "PHP/dorada_api/admin_movil.php",
    ]),
    ("04 · Base MySQL y relaciones", [
        "PHP/dorada_api/dorada_motors.sql",
        "PHP/tests/schema_legacy_smoke.php",
    ]),
    ("05 · Productos, categorías, marcas e imágenes", [
        "PHP/dorada_api/productos.php",
        "Flutter/test/product_image_url_test.dart",
        "Flutter/assets/imagenes/01_kit_transmision_dtiex.png",
        "PHP/dorada_api/assets/imagenes/01_kit_transmision_dtiex.png",
    ]),
    ("06 · Clientes, direcciones y proveedores", [
        "PHP/dorada_api/usuarios.php",
        "PHP/dorada_api/direcciones.php",
        "PHP/dorada_api/admin_movil_personas.php",
    ]),
    ("07 · Carrito, pedidos y existencias", [
        "PHP/dorada_api/carrito.php",
        "PHP/dorada_api/pedidos.php",
        "Flutter/test/checkout_validator_test.dart",
    ]),
    ("08 · Pagos, comprobantes y reportes", [
        "PHP/dorada_api/pagos.php",
        "PHP/dorada_api/cliente_comprobante.php",
        "PHP/dorada_api/comprobante_print.php",
        "PHP/dorada_api/exportar_csv.php",
    ]),
    ("09 · Dashboard, compras e inventario", [
        "PHP/dorada_api/dashboard.php",
        "PHP/dorada_api/admin_movil_finanzas.php",
        "PHP/dorada_api/admin_movil_ventas.php",
        "PHP/tests/dashboard_revision_smoke.php",
    ]),
    ("10 · Offline SQLite y sincronización de pedidos", [
        "Flutter/lib/services/offline_database.dart",
        "Flutter/lib/services/admin_offline_repository.dart",
        "Flutter/lib/services/local_customer_sync.dart",
        "Flutter/test/local_customer_sync_test.dart",
        "Flutter/test/admin_offline_independiente_test.dart",
    ]),
    ("11 · Pruebas y compilación", [
        ".github/workflows/quality-check.yml",
        ".github/workflows/flutter.yml",
        "PHP/tests/integration_smoke.py",
        "PHP/tests/browser_e2e.py",
        "PHP/tests/documentacion/MATRIZ_VALIDACION_FUNCIONAL_150.md",
    ]),
]

# Además de la existencia, comprobar contratos mínimos que pueden romperse
# accidentalmente por una edición. Las pruebas funcionales se ejecutan aparte.
CONTRATOS = [
    ("PK/FK del esquema", "PHP/dorada_api/dorada_motors.sql", (
        "CREATE TABLE IF NOT EXISTS usuario",
        "CREATE TABLE IF NOT EXISTS producto",
        "CREATE TABLE IF NOT EXISTS pedido",
        "FOREIGN KEY",
    )),
    ("Pedidos MySQL con clave de operación", "PHP/dorada_api/pedidos.php", (
        "clave_operacion", "begin_transaction", "commit()",
    )),
    ("Sincronización SQLite sin pedido duplicado", 
     "Flutter/lib/services/local_customer_sync.dart", (
        "claveOperacion", "confirmados", "pendientes",
    )),
    ("Acceso administrativo autenticado", "PHP/dorada_api/admin_movil.php", (
        "movilUsuario", "movilExigir", "sesion_admin_movil",
    )),
]

def main() -> int:
    fallos = []
    for titulo, archivos in ETAPAS:
        faltan = [archivo for archivo in archivos if not (ROOT / archivo).is_file()]
        if faltan:
            fallos.extend(faltan)
            print(f"FALTA {titulo}: {', '.join(faltan)}")
        else:
            print(f"ESTRUCTURA PRESENTE: {titulo} ({len(archivos)} archivos)")
    for titulo, ruta, marcas in CONTRATOS:
        texto = (ROOT / ruta).read_text(encoding="utf-8")
        ausentes = [marca for marca in marcas if marca not in texto]
        if ausentes:
            fallos.append(ruta)
            print(f"FALTA CONTRATO {titulo}: {', '.join(ausentes)}")
        else:
            print(f"CONTRATO PRESENTE: {titulo}")

    borrado = ROOT / "ACTUALIZAR_DORADA_MOTORS.ps1"
    if borrado.exists():
        fallos.append(str(borrado))
        print("FALTA: retirar el antiguo actualizador PowerShell")
    workflow = (ROOT / ".github/workflows/quality-check.yml").read_text(
        encoding="utf-8")
    if "ACTUALIZAR_DORADA_MOTORS.ps1" in workflow:
        fallos.append("Referencia antigua en workflow")
        print("FALTA: limpiar referencia al script eliminado")

    print("\nNota: estructura presente NO significa 11 semanas aprobadas. "
          "Las operaciones reales necesitan Flutter tests, MySQL, navegador "
          "y pruebas presenciales del APK y del XAMPP del profesor.")
    return 1 if fallos else 0

if __name__ == "__main__":
    sys.exit(main())
