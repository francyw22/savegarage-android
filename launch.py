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
