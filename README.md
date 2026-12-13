# Save Garage en Android (Termux) — sin PC, sin root

Instalador y lanzador para ejecutar **Save Garage** (editor de partidas de GTA VI, de NotHGM) directamente en un móvil Android, pensado para un **Samsung Galaxy S21 5G** y sin ningún ordenador.

> ⚠️ **No oficial.** Save Garage no soporta Android; este repo solo empaqueta el motor oficial (Python) para que corra en Termux con los ajustes para móvil que el propio proyecto ya contempla.
> Es posible que el **emparejamiento** con la PS5 no funcione, porque Android no permite abrir los puertos 1004–1006 sin root. Abajo tienes qué probar.

## Instalación (una vez)

1. Instala **Termux desde F-Droid**: <https://f-droid.org/packages/com.termux/>
   (no uses la versión de Play Store: está congelada y rompe los repositorios).
2. Abre Termux y ejecuta:

```bash
pkg install -y git
termux-setup-storage          # acepta el permiso; servirá luego para tus archivos
git clone https://github.com/francyw22/savegarage-android.git
bash savegarage-android/install-savegarage-termux.sh
```

El instalador:
- actualiza los paquetes de Termux;
- instala `python`, `python-cryptography` y `python-psutil` (ya compilados para aarch64: **no compila nada**);
- descarga el código oficial de Save Garage (rama `main` de `NotHGM/save-garage`) con reintentos y reanudación;
- deja el lanzador en `~/start-savegarage`.

## Arrancar

```bash
~/start-savegarage
```

```
==============================================================
 Save Garage en el movil
   interfaz .......... http://127.0.0.1:7283  (ábrela en Chrome)
   PS5 control ....... TCP 10004
   PS5 datos ......... TCP 10005
   PS5 busqueda ...... UDP 1006 (o 10006 con anuncio activo)
   datos y copias .... ~/.local/share/SaveGarage
==============================================================
Save Garage running: http://127.0.0.1:7283
```

Abre **Chrome en el móvil** en `http://127.0.0.1:7283` y deja Termux abierto (mejor: *Ajustes → Aplicaciones → Termux → Batería → Sin restricciones*, y en Termux el menú lateral → **Acquire wakelock**).

## Flujo con la PS5

1. **Find my PS5** (si no aparece, escribe su IP: PS5 → *Ajustes → Red → Estado de la conexión*).
2. **Sign in to GarlicSaves**: te da un código; ábrelo en Chrome del propio móvil y apruébalo.
3. **Start pairing** → en la PS5: *Ajustes → Sistema → Software del sistema → Transferencia de datos → Save Garage Pairing*.
4. **Download save** → pulsa el botón de encendido de la PS5 ~1 segundo (solo en este paso).
5. Edita lo que quieras y **Save edits to this save**.
6. Borra el save de GTA VI en la PS5 → **Send save to PS5**.

Reglas que casi todos olvidan: guardado **manual** (no Autosave), cargar desde **Cargar partida** (no *Continuar*), **auto-sync de PS Plus desactivado**, y en la transferencia marcar **solo Datos de usuario**.


## Bug de Python 3.14 en Termux (ya parcheado)

Termux instala **Python 3.14**. Al formatear un error, Python 3.14 pregunta por el color con `file.fileno()`, y el modo "sin procesos" del motor da a cada herramienta un stdout/stderr **en memoria** que no tenía `fileno()`. Resultado: cualquier herramienta de la PS5 (buscar, emparejar, descargar) moría con

```
AttributeError: '_Capture' object has no attribute 'fileno'
Error code: tool_failed
```

El lanzador lo arregla **en cada arranque**, sin tocar el repo oficial más allá de eso: añade a `_Capture` los métodos que el traceback necesita (`fileno()`, `isatty()`, `encoding`, `closed`), hace que `_Stream.fileno()` no propague el fallo, desactiva el color de los tracebacks en los procesos hijos (`sitecustomize` propio + `PYTHON_COLORS=0`) y guarda el original como `engine/inproc.py.orig`.

Si alguna vez actualizas el código a mano y el parche no se aplica, el lanzador lo dice en la línea `parches Termux .... parcheado | ya estaba | no encontrado`.


## Ya instalado antes: actualizar el lanzador

`~/start-savegarage` es un **envoltorio** que ejecuta el `launch.py` del repo, así que `git pull` basta para recibir
cambios. Si instalaste una versión anterior (el lanzador era una copia), actualízalo una vez:

```bash
cd ~/savegarage-android && git pull
bash install-savegarage-termux.sh     # reescribe ~/start-savegarage como envoltorio
~/start-savegarage
```

Señal de que sigues con el lanzador viejo: al arrancar **no** aparece la línea `parches Termux .... parcheado|ya estaba`
o vuelve el error `'_Capture' object has no attribute 'fileno'`.


### El instalador se queda en blanco / colgado

Casi siempre es `pkg upgrade` esperando una pregunta de dpkg que no se ve. La versión actual del instalador ya no
toca los paquetes si Python, `cryptography` y `psutil` están, y usa `DEBIAN_FRONTEND=noninteractive` +
`--force-confold` cuando sí los instala. Si te pasó con una versión anterior, o el instalador no arranca, haz a mano
lo único que necesitas para actualizar el lanzador:

```bash
cat > ~/start-savegarage <<'EOF'
#!/data/data/com.termux/files/usr/bin/bash
REPO="$HOME/savegarage-android"
LAUNCH="$REPO/launch.py"
[ -f "$LAUNCH" ] || LAUNCH="$HOME/.cache/sg-launch.py"
if [ ! -f "$LAUNCH" ]; then
  echo "[x] No encuentro el lanzador. Clona el repo: git clone https://github.com/francyw22/savegarage-android.git"
  exit 1
fi
exec python "$LAUNCH" "$@"
EOF
chmod +x ~/start-savegarage
```

Y si un `pkg` se queda colgado, sal con `Ctrl+C`, arregla dpkg y sigue:

```bash
termux-change-repo        # elige un mirror cercano si las descargas fallan
dpkg --configure -a
pkg install -y python python-cryptography python-psutil
```

## Resultado de la prueba real (S21 5G, sin root, dic. 2026)

Probado de punta a punta: **instalación, editor, GarlicSaves y descubrimiento funcionan**. El **emparejamiento, no**.

- La PS5 **sí ve** "Save Garage Pairing" (llega el anuncio por UDP y la consola lo lista), pero al elegirlo la
  consola intenta conectar al puerto de control **1004** y no al alternativo (10004): el log de Save Garage muestra
  `no search from the PS5 reached this computer` y **nunca** `PS5 connected`.
- En Termux, `bind()` da **Permission denied** en TCP 1004, TCP 1005 y UDP 1006: Android reserva los puertos < 1024
  y ninguna app sin root puede escuchar ahí. El fallo es del kernel, no del router ni del firewall.
- Consecuencia: **el emparejamiento no se puede completar en Android sin root**. Sin emparejamiento no hay descarga
  ni devolución de partidas (la vía `SAVEGARAGE_PSN_ACCOUNT_ID` solo permite descargar, no devolver).

Alternativas que sí funcionan: un ordenador (Windows/macOS/Linux x86-64) en la misma red, aunque sea prestado, solo
para emparejar y transferir; root en el móvil (en Samsung implica desbloquear el bootloader y disparar Knox); o
esperar a una app oficial de Android.

## Confirmado por un tercero

GarlicTransfer (la app de la que GarlicSaves es el servicio de cifrado) publicó su **APK oficial de Android** el
13/12/2026 (v0.4.27) y su README dice, sobre la versión Android:

> *Upload on Android needs root for the low port bindings (TCP 1004/1005, UDP 1006) — the app says so and can lower the
> port floor via sysctl through libsu.*

Es decir: **enviar** partidas desde Android sin root no es posible, igual en su app que aquí. Descargar sí (solo hace
conexiones salientes, sin emparejamiento: basta el Account ID decimal). Nuestro log lo confirma por el otro lado:
`no search from the PS5 reached this computer` y nunca `PS5 connected`.

## La opción barata sin PC: un mini-Linux en la misma red

Save Garage es Python puro: no necesita x86, así que corre en **ARM** (Raspberry Pi, caja con Armbian, mini-PC usado).
Con eso en tu red, el emparejamiento funciona (Linux permite los puertos bajos) y el móvil solo abre la interfaz.

En un Raspberry Pi OS / Debian (probado por requerimientos: solo necesita `cryptography` y `psutil`):

```bash
sudo apt update
sudo apt install -y python3 python3-cryptography python3-psutil curl git
git clone --depth 1 https://github.com/NotHGM/save-garage.git ~/save-garage
sudo setcap cap_net_bind_service=+ep "$(readlink -f "$(which python3)")"   # puertos 1004-1006 sin ser root
~/save-garage/engine/main.py --open --host "$(hostname -I | awk '{print $1}')"
```

Después, en el móvil: `http://IP-DEL-PI:7283` y a emparejar desde ahí (la transferencia ocurre en el Pi).
Alternativa a `setcap`: lanzarlo con `sudo`, y abrir los puertos en el firewall si lo hay.

## Problemas

| Síntoma | Qué hacer |
|---|---|
| El emparejamiento no aparece / CE-112025-1 | Red de casa (no invitados/hotel), sin VPN, *DNS privado* en automático, **aislamiento de clientes** desactivado en el router, y **MAC aleatoria** desactivada para esa Wi-Fi. Luego reintenta. |
| Forzar el modo anuncio | `SG_DISC=10006 ~/start-savegarage` |
| Otros puertos | `SG_CTRL=10004 SG_DATA=10005 SG_DISC=10006 ~/start-savegarage` |
| Chrome no carga nada | El motor aún arranca (mira Termux) o Android lo mató: batería sin restricciones + wakelock. |
| Falta `cryptography`/`psutil` | `pkg install -y python-cryptography python-psutil` |
| 3D lento o sin modelos | Normal en móvil (modo "Light", modelos desde savegarage.dev). El resto funciona. |

Emparejar sin emparejamiento: el código admite `SAVEGARAGE_PSN_ACCOUNT_ID` (experimental) para **descargar** sin pairing, pero no para devolver la partida.

## Actualizar / desinstalar

```bash
# actualizar el código de Save Garage (tus partidas no se tocan)
rm -rf ~/save-garage && bash ~/savegarage-android/install-savegarage-termux.sh
# actualizar este repo
cd ~/savegarage-android && git pull
# desinstalar todo
rm -rf ~/save-garage ~/start-savegarage ~/.local/share/SaveGarage ~/savegarage-android
```

## Por qué funciona aunque no haya app Android

`engine/app.py` documenta los ajustes para hosts móviles: `SAVEGARAGE_DATA`, `SAVEGARAGE_NETIFS`, `SAVEGARAGE_HTTP=python` (sin curl), `SAVEGARAGE_INPROC` (sin lanzar procesos) y los puertos `SAVEGARAGE_DT_*` (Android no escucha por debajo de 1024). `engine/inproc.py` menciona explícitamente que *«Save Garage for Android can use the same mode»*, y existen `engine/netifs.py` y `ui/android-shell.js` para una futura app con WebView. Falta solo el empaquetado; esto hace de ese empaquetado con el Python de Termux.

## Licencia y créditos

El lanzador de este repo es trivial y se publica bajo **GPL-3.0** (ver `LICENSE`), igual que Save Garage. Save Garage es © NotHGM y colaboradores; **no** está afiliado a Rockstar, Take-Two ni Sony. Descarga el editor solo desde `savegarage.dev` o su GitHub Releases.
