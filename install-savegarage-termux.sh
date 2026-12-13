#!/data/data/com.termux/files/usr/bin/bash
# ============================================================================
#  Save Garage en Android (Termux) - instalador de un solo paso, sin root
#  Version de referencia: Save Garage 1.60.1 (motor del repo oficial NotHGM/save-garage)
#  Uso:  bash install-savegarage-termux.sh
#  Luego:  ~/start-savegarage
# ============================================================================
set -u

SRC="$HOME/save-garage"
LAUNCHER="$HOME/start-savegarage"
TARBALL_URL1="https://codeload.github.com/NotHGM/save-garage/tar.gz/refs/heads/main"
TARBALL_URL2="https://github.com/NotHGM/save-garage/archive/refs/heads/main.tar.gz"

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*"; exit 1; }

# --- 0. comprobaciones ------------------------------------------------------
case "${PREFIX:-}" in
  *com.termux*) : ;;
  *) die "Esto hay que ejecutarlo dentro de Termux (F-Droid o GitHub), no en otro terminal." ;;
esac
[ "$(uname -m)" = "aarch64" ] || warn "Arquitectura $(uname -m): el S21 es aarch64; si falla, este es el motivo."

# Si Python y las dos librerias ya estan, no se toca nada de paquetes: es el paso que puede quedarse esperando
# una pregunta de dpkg que no se ve.
if python -c "import cryptography, psutil" >/dev/null 2>&1; then
  say "2/5 Python y librerias ya estan instalados: no toco los paquetes de Termux"
else
  say "2/5 Instalando Python y las dos librerias que necesita el motor (puede tardar varios minutos)"
  echo "    (se muestra todo lo que hagan los paquetes; si pregunta algo, pulsa Enter)"
  # DEBIAN_FRONTEND y --force-confold: que dpkg no se quede esperando una respuesta invisible.
  export DEBIAN_FRONTEND=noninteractive
  DPKG_OPTS="-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
  yes | pkg update -y $DPKG_OPTS || warn "pkg update dio aviso; sigo."
  yes | pkg upgrade -y $DPKG_OPTS || warn "pkg upgrade dio aviso; sigo."
  yes | pkg install -y $DPKG_OPTS python python-cryptography python-psutil curl tar || true
  python - <<'EOF' || die "Faltan modulos de Python. Prueba a mano: pkg install -y python-cryptography python-psutil"
import sys
try:
    import cryptography, psutil
except Exception as e:
    print("  falta:", e); sys.exit(1)
print("  cryptography", cryptography.__version__, "/ psutil", psutil.__version__, "OK")
EOF
fi

# --- 1. codigo -------------------------------------------------------------
fetch() {   # fetch <url> <destino>
  curl -fL --retry 5 --retry-delay 2 --retry-all-errors --connect-timeout 20 -C - -o "$2" "$1"
}

if [ -f "$SRC/engine/main.py" ]; then
  say "3/5 Ya hay una copia del codigo en $SRC (no la toco)"
else
  say "3/5 Descargando Save Garage (~43 MB, solo la primera vez)"
  TMP="$HOME/.cache/sg-download.tar.gz"
  mkdir -p "$HOME/.cache"
  rm -f "$TMP"
  fetch "$TARBALL_URL1" "$TMP" || fetch "$TARBALL_URL2" "$TMP" \
    || die "No pude descargar. Comprueba la conexion y vuelve a ejecutar el script."
  [ "$(wc -c <"$TMP")" -gt 5000000 ] || die "La descarga parece incompleta. Borra $TMP y reintenta."

  EX="$HOME/.cache/sg-extract"
  rm -rf "$EX"; mkdir -p "$EX"
  tar xzf "$TMP" -C "$EX" || die "El archivo descargado no se pudo descomprimir."
  TOP="$(find "$EX" -maxdepth 1 -mindepth 1 -type d | head -n1)"
  [ -n "$TOP" ] || die "El archivo no tenia el contenido esperado."
  [ -f "$TOP/engine/main.py" ] || die "Falta engine/main.py en la descarga."
  rm -rf "$SRC"; mv "$TOP" "$SRC"
  rm -rf "$EX" "$TMP"
fi

# --- 2. lanzador -----------------------------------------------------------
say "4/5 Instalando el lanzador en $LAUNCHER (envoltorio del repo)"
# ~/start-savegarage es un envoltorio: ejecuta SIEMPRE el launch.py del repo, para que "git pull" actualice el arranque.
cat >"$LAUNCHER" <<'WRAPEOF'
#!/data/data/com.termux/files/usr/bin/bash
# Save Garage en Android: arranca el lanzador del repo (asi "git pull" en ~/savegarage-android basta para actualizar).
REPO="$HOME/savegarage-android"
LAUNCH="$REPO/launch.py"
[ -f "$LAUNCH" ] || LAUNCH="$HOME/.cache/sg-launch.py"
if [ ! -f "$LAUNCH" ]; then
  echo "[x] No encuentro el lanzador. Vuelve a clonar el repo:"
  echo "    git clone https://github.com/francyw22/savegarage-android.git"
  echo "    y ejecuta su install-savegarage-termux.sh"
  exit 1
fi
exec python "$LAUNCH" "$@"
WRAPEOF
chmod +x "$LAUNCHER"
chmod +x "$LAUNCHER" 2>/dev/null || true

# copia de respaldo del lanzador, por si se borra el repo (el envoltorio usa antes el del repo)
mkdir -p "$HOME/.cache"
cat >"$HOME/.cache/sg-launch.py" <<'LAUNCHEOF'
#!/usr/bin/env python3
# Save Garage en Android / Termux - lanzador
# Arranca el motor de Save Garage con los ajustes que el propio proyecto usa para moviles y con dos parches
# necesarios en Termux (Python 3.14):
#   SAVEGARAGE_DATA            -> carpeta de datos propia de la app
#   SAVEGARAGE_NETIFS=1        -> direcciones de red por getifaddrs (no hay ifconfig ni psutil de sistema)
#   SAVEGARAGE_HTTP=python     -> HTTP con Python en lugar de curl
#   SAVEGARAGE_INPROC=1        -> herramientas de la PS5 como hilos, sin lanzar subprocesos
#   SAVEGARAGE_DT_*            -> puertos de la transferencia con la PS5 (Android no deja <1024 sin root)
import http.client
import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import time

try:                                        # que el banner se vea al momento aunque la salida vaya a un archivo
    sys.stdout.reconfigure(line_buffering=True)
except (AttributeError, ValueError):
    pass

HOME = pathlib.Path(os.path.expanduser("~"))
SRC = pathlib.Path(os.environ.get("SG_SRC", HOME / "save-garage"))
DATA = pathlib.Path(os.environ.get("SAVEGARAGE_DATA", HOME / ".local" / "share" / "SaveGarage"))
UI_PORT = int(os.environ.get("SG_PORT", "7283"))
CTRL = os.environ.get("SG_CTRL", "10004")
DATAP = os.environ.get("SG_DATA", "10005")

# ---------------------------------------------------------------- parches de Termux (Python 3.14)
# 1) Python 3.14 formatea los tracebacks en color y para decidirlo llama a file.fileno(). El modo sin
#    procesos del motor (engine/inproc.py) da a cada herramienta un stdout/stderr en memoria (_Capture),
#    que no tiene fileno(): "AttributeError: '_Capture' object has no attribute 'fileno'" y la herramienta
#    falla con tool_failed (buscar emparejamiento, emparejar, descargar...). Se le anaden los metodos que
#    un archivo de texto tiene, y _Stream.fileno() deja de propagar el fallo.
CAPTURE_OLD = '''    def write(self, s):
        with self.lock:
            return self.buf.write(s)

    def flush(self):
        pass

    def getvalue(self):
        with self.lock:
            return self.buf.getvalue()
'''
CAPTURE_NEW = CAPTURE_OLD + '''
    def fileno(self):
        return -1                           # no es un archivo: lo pregunta el traceback de Python 3.14

    def isatty(self):
        return False

    @property
    def encoding(self):
        return 'utf-8'

    @property
    def errors(self):
        return 'replace'

    def close(self):
        pass

    @property
    def closed(self):
        return False
'''
STREAM_OLD = '''    def fileno(self):
        target = self._cur()
        return target.fileno()
'''
STREAM_NEW = '''    def fileno(self):
        target = self._cur()
        try:
            return target.fileno()
        except (AttributeError, OSError, ValueError):
            return -1                       # en memoria o ya cerrado: el traceback de Python 3.14 lo pregunta
'''

# 2) Red de seguridad: si algo mas pregunta por el color de un archivo que no lo es, que responda que no.
SITECUSTOMIZE = '''# Save Garage en Android: sin color en los tracebacks (Python 3.14 pregunta a file.fileno()).
try:
    import _colorize
    _colorize.can_colorize = lambda *a, **k: False
except Exception:
    pass
'''


def patch_sources(src):
    """Los dos parches en engine/inproc.py. Devuelve ('parcheado' | 'ya estaba' | 'no encontrado')."""
    path = src / "engine" / "inproc.py"
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return "no encontrado"
    if "no es un archivo: lo pregunta el traceback" in text:
        return "ya estaba"
    new = text
    if CAPTURE_OLD in new:
        new = new.replace(CAPTURE_OLD, CAPTURE_NEW, 1)
    if STREAM_OLD in new:
        new = new.replace(STREAM_OLD, STREAM_NEW, 1)
    if new == text:
        return "no encontrado"
    backup = path.with_suffix(".py.orig")
    try:
        if not backup.exists():
            backup.write_text(text, encoding="utf-8")
        path.write_text(new, encoding="utf-8")
        for stale in (path.parent / "__pycache__").glob("inproc.*.pyc"):
            stale.unlink(missing_ok=True)
    except OSError as e:
        print("[!] No pude parchear %s: %s" % (path, e))
        return "no encontrado"
    return "parcheado"


def write_sitecustomize():
    """Un sitecustomize.py propio, en una carpeta temporal, para que el motor lo cargue al arrancar."""
    d = pathlib.Path(tempfile.gettempdir()) / "sg-android"
    try:
        d.mkdir(parents=True, exist_ok=True)
        (d / "sitecustomize.py").write_text(SITECUSTOMIZE, encoding="utf-8")
        return d
    except OSError:
        return None


# ---------------------------------------------------------------- red
def udp_free(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.bind(("", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


def main():
    if not (SRC / "engine" / "main.py").is_file():
        sys.exit("No encuentro el codigo en %s. Ejecuta antes install-savegarage-termux.sh" % SRC)

    state = patch_sources(SRC)

    # Descubrimiento: la PS5 busca en UDP 1006. Si Android nos deja abrirlo, lo usamos (mejor caso);
    # si no, usamos uno alto y Save Garage se anuncia a la consola en vez de esperar su busqueda.
    disc = int(os.environ.get("SG_DISC", "0"))
    if not disc:
        disc = 1006 if udp_free(1006) else 10006

    env = dict(os.environ)
    env.update({
        "SAVEGARAGE_DATA": str(DATA),
        "SAVEGARAGE_NETIFS": "1",
        "SAVEGARAGE_HTTP": "python",
        "SAVEGARAGE_INPROC": "1",
        "SAVEGARAGE_DT_PORT": CTRL,
        "SAVEGARAGE_DT_DATA_PORT": DATAP,
        "SAVEGARAGE_DT_DISCOVERY_PORT": str(disc),
        "SAVEGARAGE_PORT": str(UI_PORT),
        "SAVEGARAGE_HOST": "127.0.0.1",
        "SAVEGARAGE_NO_BROWSER": "1",
        "PYTHONUNBUFFERED": "1",
        "PYTHONDONTWRITEBYTECODE": "1",
        "NO_COLOR": "1",
        "PYTHON_COLORS": "0",
    })
    if disc == 1006:
        env.pop("SAVEGARAGE_DT_ANNOUNCE", None)
    else:
        env["SAVEGARAGE_DT_ANNOUNCE"] = "1"
    site = write_sitecustomize()
    if site:
        env["PYTHONPATH"] = str(site) + (os.pathsep + env["PYTHONPATH"] if env.get("PYTHONPATH") else "")

    DATA.mkdir(parents=True, exist_ok=True)

    print("=" * 62)
    print(" Save Garage en el movil")
    print("   interfaz .......... http://127.0.0.1:%d  (abrela en Chrome)" % UI_PORT)
    print("   PS5 control ....... TCP %s" % CTRL)
    print("   PS5 datos ......... TCP %s" % DATAP)
    print("   PS5 busqueda ...... UDP %s%s" % (disc, "" if disc == 1006 else " (anuncio activo)"))
    print("   datos y copias .... %s" % DATA)
    print("   parches Termux .... %s" % state)
    print(" Ctrl+C para parar. Manten Termux abierto mientras lo usas.")
    print("=" * 62)

    proc = subprocess.Popen([sys.executable, str(SRC / "engine" / "main.py"), "--no-browser"],
                            cwd=str(SRC), env=env)

    up = False
    for _ in range(90):
        if proc.poll() is not None:
            break
        try:
            c = http.client.HTTPConnection("127.0.0.1", UI_PORT, timeout=2)
            c.request("GET", "/")
            r = c.getresponse()
            r.read()
            c.close()
            if r.status == 200:
                up = True
                break
        except OSError:
            pass
        time.sleep(1)

    if up:
        print("\n[OK] El editor responde. Abre http://127.0.0.1:%d en Chrome (misma ventana de Termux abierta).\n"
              % UI_PORT)
    elif proc.poll() is None:
        print("\n[!] El motor sigue arrancando. Espera unos segundos y recarga Chrome; mira los mensajes de arriba.\n")

    try:
        return proc.wait()
    except KeyboardInterrupt:
        print("\nParando Save Garage...")
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
        return 0


if __name__ == "__main__":
    sys.exit(main())
LAUNCHEOF
python -c "import ast,sys;ast.parse(open(sys.argv[1]).read())" "$HOME/.cache/sg-launch.py" 2>/dev/null || rm -f "$HOME/.cache/sg-launch.py"

mkdir -p "$HOME/.local/share/SaveGarage"

# --- 3. listo --------------------------------------------------------------
say "5/5 Instalacion terminada"
cat <<EOF

  Arrancar:        ~/start-savegarage
  Interfaz:        http://127.0.0.1:7283   (abrela en Chrome)
  Datos y copias:  $HOME/.local/share/SaveGarage
  Codigo:          $SRC

  Antes de usarlo, en el movil:
   - Ajustes > Aplicaciones > Termux > Bateria: "Sin restricciones".
   - Dentro de Termux: desliza desde el borde izquierdo y pulsa "Acquire wakelock".
   - Movil y PS5 en el MISMO Wi-Fi de casa (no datos, no Wi-Fi de invitados, sin VPN).

  Si el emparejamiento no aparece en la PS5, mira el README (seccion Problemas).
EOF
