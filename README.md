# CS Nails · Cristina Silva

Página de citas y catálogo de CS Nails (Jáuregui, Allende, N.L).
Se publica en Vercel: https://cs-nails.vercel.app

## Archivos
- `index.html` — toda la página: agenda semanal, catálogo por servicio, apartar cita y panel de Cristina.
- `lib/supabase.js` — librería de Supabase (2.119.2), guardada aquí para que abra sin señal.
- `supabase/tablas.sql` — tablas, permisos y funciones de la base de datos.
- `cat/` — fotos iniciales del catálogo.
- `sw.js`, `manifest.webmanifest`, `icon-*.png` — permiten instalarla como app.

## Cómo funciona
- Los horarios y el catálogo viven en Supabase: todas las clientas ven lo mismo.
- La clienta aparta un horario: queda **pendiente** al instante (función `pedir_cita`), máximo 2 pendientes por número.
- La clienta puede agregar la cita a su calendario (`/api/cita` genera el .ics con aviso un día antes y 2 horas antes).
- Cristina entra tocando el logo 5 veces (o con `#cristina`) con su correo y contraseña, y confirma o rechaza en la pestaña **Citas**.
- Solo las cuentas en la tabla `admins` pueden cambiar algo.

## Más funciones
- **Mis citas**: la clienta ve, cancela o cambia sus citas desde el mismo teléfono (código guardado en el teléfono; `mis_citas`, `cancelar_cita`).
- **Lista de espera** (`unirse_espera`): Cristina la ve en Citas y avisa por WhatsApp cuando se libera un lugar.
- **Avisos**: función `aviso` de Supabase (supabase/functions/aviso) manda notificaciones al teléfono de Cristina; se activan en Citas → "Activar avisos". En iPhone, solo con la app instalada.
- **Ajustes**: promoción, reglas "Antes de tu cita", reseñas de clientas y código QR.
- **Resumen** del mes: citas confirmadas, clientas, servicios y días.
- SQL de estas funciones: `supabase/mejoras.sql`.
