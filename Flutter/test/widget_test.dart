import 'package:flutter/material.dart';
import 'package:dorada_motors/main.dart';
import 'package:dorada_motors/screens/register_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dorada_motors/models/producto.dart';
import 'package:dorada_motors/theme/app_theme.dart';
import 'package:dorada_motors/widgets/product_card.dart';
import 'package:dorada_motors/screens/main_shell.dart';

void main() {
  testWidgets('Muestra la pantalla de acceso de Dorada Motors', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const DoradaMotorsApp());
    await tester.pumpAndSettle();

    expect(find.text('Bienvenido'), findsOneWidget);
    expect(find.text('INICIAR SESIÓN'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.text('Continuar como invitado'), findsOneWidget);
  });

  testWidgets('El formulario Flutter valida nombre, correo y contraseña',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: RegisterScreen(onRegistered: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Únete a Dorada Motors'), findsOneWidget);
    await tester.ensureVisible(find.text('Crear mi cuenta'));
    await tester.tap(find.text('Crear mi cuenta'));
    await tester.pumpAndSettle();

    expect(find.text('Ingresa tus nombres.'), findsOneWidget);
    expect(find.text('Ingresa tus apellidos.'), findsOneWidget);
    expect(find.text('Ingresa un correo válido.'), findsOneWidget);
    expect(find.text('Mínimo 8 caracteres.'), findsOneWidget);
  });

  testWidgets('Se puede configurar el servidor PHP antes de iniciar sesión', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const DoradaMotorsApp());
    await tester.pumpAndSettle();

    // La pantalla de acceso del comprador ya no muestra opciones técnicas.
    expect(find.text('Configurar conexión con PHP'), findsNothing);
    await tester.ensureVisible(find.text('Continuar como invitado'));
    await tester.tap(find.text('Continuar como invitado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();

    final enlace = find.text('Ajustes de conexión');
    await tester.ensureVisible(enlace);
    await tester.tap(enlace);
    await tester.pumpAndSettle();

    expect(find.text('Configuración de conexión'), findsOneWidget);
    await tester.enterText(
        find.byType(TextFormField).last, 'http://192.168.1.10/login.php');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Escribe la dirección de la carpeta dorada_api, no una página PHP.'), findsOneWidget);
  });

  testWidgets('Los botones Favoritos y Perfil de invitado llevan al inicio de sesión',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var abrirLogin = false;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MainShell(
        isGuest: true,
        onLoginRequested: () => abrirLogin = true,
        onLogout: () {},
        onProfileUpdated: () {},
      ),
    ));
    await tester.pump(const Duration(milliseconds: 850));
    await tester.tap(find.text('Favoritos'));
    await tester.pump(const Duration(milliseconds: 850));
    expect(find.text('Guarda tus favoritos'), findsOneWidget);
    await tester.tap(find.text('Iniciar sesión / Registrarme').last);
    expect(abrirLogin, isTrue);

    abrirLogin = false;
    await tester.tap(find.text('Perfil'));
    await tester.pump(const Duration(milliseconds: 850));
    expect(find.text('Tu cuenta Dorada Motors'), findsOneWidget);
    // El administrador se abre desde Perfil, no desde el login público.
    await tester.ensureVisible(find.text('Acceso del personal'));
    await tester.tap(find.text('Acceso del personal'));
    await tester.pumpAndSettle();
    expect(find.text('Administración en este celular'), findsOneWidget);
    expect(find.text('Administración del servidor'), findsOneWidget);
    // La hoja modal no tiene botón de retroceso: tocar fuera la cierra.
    await tester.tapAt(const Offset(10, 30));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Iniciar sesión / Registrarme').last);
    await tester.tap(find.text('Iniciar sesión / Registrarme').last);
    expect(abrirLogin, isTrue);
  });

  testWidgets('El botón de carrito muestra el estado vacío con acción de volver',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MainShell(
        isGuest: true,
        onLoginRequested: () {},
        onLogout: () {},
        onProfileUpdated: () {},
      ),
    ));
    await tester.pump(const Duration(milliseconds: 850));
    await tester.tap(find.text('Productos'));
    await tester.pump(const Duration(milliseconds: 850));
    final botonCarrito = find.byKey(const ValueKey('catalog_cart_button'));
    expect(botonCarrito, findsOneWidget);
    await tester.tap(botonCarrito);
    // Primer frame monta la ruta; el segundo termina el desplazamiento.
    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Mi carrito'), findsOneWidget);
    expect(find.text('Tu carrito está vacío'), findsOneWidget);
    final cerrar = find.byIcon(Icons.close_rounded).last;
    await tester.tap(cerrar);
    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Mi carrito'), findsNothing);
  });

  testWidgets('Las tarjetas de repuestos caben en un celular estrecho',
      (tester) async {
    const producto = Producto(
      id: 101,
      nombre: 'Kit de transmisión reforzado para motocicleta y motokar',
      descripcion: 'Repuesto original',
      marca: 'REPUESTOS DORADA MOTORS',
      categoria: 'Transmisión',
      tipoVehiculo: 'Motocicleta y motokar',
      compatibilidad: '125cc, 150cc y 200cc',
      precio: 150,
      precioOferta: 125,
      stock: 6,
      imagen: 'assets/imagenes/01_kit_transmision_dtiex.png',
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 146,
            height: 340,
            child: ProductCard(
              product: producto,
              favorite: false,
              onTap: () {},
              onFavorite: () {},
              onAddCart: () {},
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Kit de transmisión'), findsOneWidget);
    expect(find.text('S/ 125.00'), findsOneWidget);
  });

  testWidgets('La portada y navegación se adaptan a 320 píxeles',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MainShell(
        isGuest: true,
        onLoginRequested: () {},
        onLogout: () {},
        onProfileUpdated: () {},
      ),
    ));
    await tester.pump(const Duration(milliseconds: 850));
    expect(tester.takeException(), isNull);
    expect(find.text('DORADA MOTORS'), findsOneWidget);
    expect(find.text('Ver catálogo'), findsOneWidget);

    // Revisar también la pantalla real de catálogo a tamaño de teléfono.
    await tester.tap(find.text('Productos'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Solo disponibles'), findsOneWidget);
    expect(find.text('Orden: Relevancia'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Solo disponibles'));
    await tester.pump();
    expect(find.text('Limpiar filtros'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Comprobar TODAS las pestañas en un teléfono de solo 320 px:
    // botones legibles, acciones táctiles y ausencia de RenderFlex overflow.
    await tester.tap(find.text('Favoritos'));
    await tester.pump(const Duration(milliseconds: 850));
    expect(find.text('Guarda tus favoritos'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Perfil'));
    await tester.pump(const Duration(milliseconds: 850));
    expect(find.text('Tu cuenta Dorada Motors'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Inicio'));
    await tester.pump(const Duration(milliseconds: 850));
    expect(find.text('DORADA MOTORS'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
