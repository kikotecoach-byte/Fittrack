# Seguridad de Kikote Gym

## Qué estaba mal (antes de este cambio)

| Problema | Riesgo |
|---|---|
| Al abrir el enlace, la app descargaba **todos los datos** (nombres, teléfonos, códigos, pagos, lesiones, medidas, fotos, notas) **antes de iniciar sesión**. | Cualquiera con el enlace podía verlos desde el navegador. |
| La base de datos permitía leer y modificar todo a cualquiera (políticas `using (true)`). | Se podían borrar o cambiar datos sin entrar en la app. |
| El acceso de coach y de atleta se comprobaba solo en el navegador. | Se podía entrar como coach u otro atleta trucando el navegador. |
| Códigos de 4 dígitos visibles para todos. | Entrar con el nombre + código de otra persona. |

## Cómo queda

- **Coach**: entra con **email + contraseña** (usuario de Supabase). Lo que puede hacer lo decide el servidor (tabla `admins`).
- **Atleta**: entra con **su nombre + su código** (desde `docs/acceso-codigo.sql`; la primera vez su cuenta se activa sola). La seguridad depende del código: **6 caracteres** (botón 🎲 en la ficha) y sin repetir.
- **Sin iniciar sesión no se descarga nada.**
- Con el paso 2, la **base de datos solo da a cada uno lo suyo**:
  - Coach: todo.
  - Atleta: sus reservas, historial, pagos, medidas, fotos, entrenos y marcas. Ve los ejercicios, la programación, el horario y la comunidad.
  - El aforo de las clases y la comunidad llegan por funciones seguras: solo nombre de pila, color y foto de perfil de los demás.
  - Notas del gesto, valoraciones (leads) y los datos de otros atletas: **solo el coach**.
- «Me gusta» en la comunidad sin poder editar publicaciones ajenas.
- Activación con **límite de 5 intentos por hora**.
- Al cerrar sesión se borran los datos de la memoria del dispositivo.
- El coach puede **restablecer el acceso** de un atleta (si olvida la contraseña) y **enviarle las instrucciones por WhatsApp**.

## Pasos (en este orden)

### Paso 1 — sin cortar nada
1. Supabase → **Authentication → Sign In / Providers → Email**: activado y **«Confirm email» desactivado** → *Save*.
2. Supabase → **SQL Editor**: ejecuta `docs/seguridad-1.sql`.
3. Supabase → **Authentication → Users → Add user → Create new user**: tu email y una contraseña fuerte, con **Auto Confirm User** marcado.
4. SQL Editor: hazte coach (cambia el email):
   ```sql
   insert into public.admins(user_id) select id from auth.users where email = 'TU_EMAIL' on conflict do nothing;
   ```
5. Fusiona el PR y entra en la app → **Coach** → email + contraseña.
6. Envía a cada atleta su acceso (Clientes → atleta → **📲 Enviar acceso**) para que active su cuenta.

Mientras tanto sigue disponible «Acceso antiguo (temporal)» debajo del formulario.

### Paso 2 — cerrar la base de datos
Cuando entres bien como coach (el Inicio te avisa con «🔓 Falta el último paso de seguridad»):
1. SQL Editor: ejecuta `docs/seguridad-2.sql`.
2. Nada más: el «Acceso antiguo» desaparece solo en cuanto la base de datos está cerrada,
   y el aviso del Inicio también.

No hace falta esperar a que todos los atletas hayan activado su app: podrán activarla
después igual (Clientes → atleta → «📲 Enviar acceso»).

Al final de `seguridad-2.sql` hay una **vuelta atrás** por si algo fallara.

### Paso 3 — refuerzos (prueba de seguridad)
SQL Editor: ejecuta `docs/seguridad-3.sql` (se puede repetir):
- Cada atleta solo puede subir o cambiar **sus** fotos (antes uno con cuenta podía sobrescribir la foto de otro).
- Las reservas que no hace el coach las revisa el servidor: quedan pendientes de aprobación (si está activada), no pueden ser en el pasado ni pasar del aforo.
- Cierra de nuevo cualquier tabla que un SQL antiguo hubiera reabierto.

En la app: los enlaces de fotos y vídeos solo abren direcciones `https://` (un enlace `javascript:` guardado por alguien ya no ejecuta nada).

### Paso 4 — barrido de diciembre de 2026
SQL Editor: ejecuta `docs/seguridad-4.sql` (se puede repetir). Al final sale una tabla de comprobación.
- **Fotos de progreso**: cada atleta solo puede ver (y listar) **las suyas**. Antes, un atleta con cuenta podía sacar la lista de las fotos de progreso de todos.
- **Foto de perfil**: el atleta puede subir y cambiar **la suya** (con el paso 3 el almacén no le dejaba).
- **Almacenes de fotos**: solo imágenes (nada de `svg` ni `html`) y como mucho 20 MB.
- **Comunidad**: el nombre de quien publica o comenta lo pone el servidor (nadie firma como otro) y se guarda **nombre + inicial**. Publicaciones de 5000 letras como mucho y fotos solo de vuestro almacén.
- Los SQL antiguos (`fotos-storage`, `fotos`, `horario-agenda`, `lista-espera`, `notas`, `rir-rm`, `valoraciones`) ya **no reabren nada** si se vuelven a ejecutar.

En la versión publicada (sin hacer nada):
- **Política de seguridad (CSP)**: el navegador solo ejecuta el código de la propia app; un código inyectado no se ejecuta.
- **Cabeceras de seguridad** (`vercel.json`): nadie puede meter la app dentro de otra web (engaños de «clic»), los archivos no se interpretan como otra cosa, y no se piden ubicación, micrófono ni pagos.
- **React, ReactDOM y Supabase** se sirven desde la propia web con la versión exacta (antes, Supabase venía de otra web en la última versión que hubiera). Las **letras** también: ya no se pide nada a Google al abrir la app.
- Ya no se publican `docs/` (SQL y estas notas) ni el código de los avisos (`supabase/`).

### Paso 5 — fotos de progreso privadas y códigos largos
SQL Editor: ejecuta `docs/fotos-privadas.sql` (se puede repetir). Al final sale una tabla de comprobación.
- **Fotos de progreso**: van a un almacén **privado** («progreso»). Ni con el enlace se ven: la app pide para cada foto un enlace que caduca a las pocas horas, y solo pueden pedirlo el coach y el propio atleta.
- Las fotos antiguas las **mueve sola la app del coach** al abrirla (sale «🔒 N fotos de progreso pasadas al almacén privado»). Si algo se corta, lo retoma la próxima vez; la fila 4 de la comprobación debe acabar en 0.
- Mientras no se ejecute el SQL, la app sigue subiendo las fotos como antes (no se rompe nada).

En la app (sin SQL):
- **Códigos de acceso cortos** (menos de 6 letras): en *Clientes* sale un aviso con «🎲 Cambiar los N». Pone a cada uno un código de 6 letras al azar (sin 0/O ni 1/I) y abre *WhatsApp masivo* en «🔑 Código nuevo» con el mensaje de cada uno ya escrito (`{codigo}`). Quien tiene la app abierta sigue dentro; el código nuevo solo le hace falta para volver a entrar. El aviso «avisados N/M» queda en *Clientes* hasta que se lo mandas a todos.

## Lo que queda por mejorar (opcional)
- Pon el repositorio de GitHub en **privado**. Su historial antiguo guarda datos del primer acceso de coach (anterior a Supabase): si reutilizas aquellas contraseñas en otro sitio o en tu cuenta de Supabase, cámbialas.
- Las fotos de la **comunidad** y las de **perfil** siguen en almacenes públicos (las ven todos los miembros; con el enlace directo, cualquiera). Las de progreso ya son privadas desde el paso 5.
- Las reglas del bono se comprueban en la app (el aforo y las reservas ya los revisa el servidor desde el paso 3).
- Los logros (XP) los apunta la app del propio atleta: alguien con conocimientos técnicos podría darse XP de más (solo a sí mismo).
