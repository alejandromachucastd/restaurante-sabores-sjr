# Sabores

Menú público del restaurante Sabores (San Juan del Río) en Angular 20.

## El menú público es informativo

`/menu` es la carta digital del restaurante: platillos, precios, ingredientes y
disponibilidad. **No tiene carrito, checkout ni ninguna forma de que el cliente
registre un pedido desde el navegador.**

- El QR impreso de cada mesa abre `/menu?mesa=N`. El número se muestra solo como
  etiqueta de contexto ("Mesa 4"): no habilita pedidos, no consulta el estado de
  la mesa y no existe input manual ni escaneo de fotos.
- Quien llega sin QR ve el mismo menú, sin etiqueta de mesa.
- Las dudas se canalizan por WhatsApp desde el detalle del platillo y desde la
  comida corrida.

## La comanda la toma el mesero

La operación vive en el panel privado (`../Sabores-Panel`). El salón tiene **21
mesas** y el flujo es:

1. El mesero abre la mesa en `/panel/mesas` (queda registrado quién la abrió).
2. Captura la comanda (platillos, cantidades y nota para cocina) y la envía.
3. Cocina la ve en `/panel/cocina` con **mesa, mesero, platillos y minutos
   transcurridos**, y la mueve a *En preparación*.
4. Al marcarla **Lista y avisar**, el mesero recibe un banner con sonido en su
   pantalla (en cualquier sección del panel) y la entrega en la mesa.
5. Al cerrar, el panel cobra las comandas pendientes y libera la mesa.
6. El administrador da de alta al personal (mesero, cocina o caja) desde
   `/panel/usuarios`; la Edge Function `admin-users` crea la cuenta en Supabase
   Auth y su perfil con el rol elegido.

El panel comparte el proyecto de Supabase, así que un cambio de precio o
disponibilidad se refleja al instante en la carta pública.

`SupabaseService` solo expone lectura de la carta (`menuData$`): el sitio público
no captura pedidos, toda la operación vive en el panel privado.

## Development server

To start a local development server, run:

```bash
ng serve
```

Once the server is running, open your browser and navigate to `http://localhost:4200/`. The application will automatically reload whenever you modify any of the source files.

## Code scaffolding

Angular CLI includes powerful code scaffolding tools. To generate a new component, run:

```bash
ng generate component component-name
```

For a complete list of available schematics (such as `components`, `directives`, or `pipes`), run:

```bash
ng generate --help
```

## Building

To build the project run:

```bash
ng build
```

This will compile your project and store the build artifacts in the `dist/` directory. By default, the production build optimizes your application for performance and speed.

## Running unit tests

To execute unit tests with the [Karma](https://karma-runner.github.io) test runner, use the following command:

```bash
ng test
```

## Running end-to-end tests

For end-to-end (e2e) testing, run:

```bash
ng e2e
```

Angular CLI does not come with an end-to-end testing framework by default. You can choose one that suits your needs.

## Additional Resources

For more information on using the Angular CLI, including detailed command references, visit the [Angular CLI Overview and Command Reference](https://angular.dev/tools/cli) page.

<!-- prueba de auto-deploy 1791248020 -->
