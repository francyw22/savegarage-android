#!/usr/bin/env python3
# Save Garage en Android / Termux - lanzador
# Arranca el motor de Save Garage con los ajustes que el propio proyecto usa para moviles:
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
import time

HOME = pathlib.Path(os.path.expanduser("~"))
SRC = pathlib.Path(os.environ.get("SG_SRC", HOME / "save-garage"))
DATA = pathlib.Path(os.environ.get("SAVEGARAGE_DATA", HOME / ".local" / "share" / "SaveGarage"))
UI_PORT = int(os.environ.get("SG_PORT", "7283"))
CTRL = os.environ.get("SG_CTRL", "10004")
DATAP = os.environ.get("SG_DATA", "10005")


def udp_free(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.bind(("", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


def tcp_free(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        s.bind(("", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


def main():
    if not (SRC / "engine" / "main.py").is_file():
        sys.exit("No encuentro el código en %s. Ejecuta antes install-savegarage-termux.sh" % SRC)

    # Descubrimiento: la PS5 busca en UDP 1006. Si Android nos deja abrirlo, lo usamos (mejor caso);
    # si no, usamos uno alto y Save Garage se anuncia a la consola en vez de esperar su búsqueda.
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
    })
    if disc == 1006:
        env.pop("SAVEGARAGE_DT_ANNOUNCE", None)
    else:
        env["SAVEGARAGE_DT_ANNOUNCE"] = "1"

    DATA.mkdir(parents=True, exist_ok=True)

    print("=" * 62)
    print(" Save Garage en el movil")
    print("   interfaz .......... http://127.0.0.1:%d  (ábrela en Chrome)" % UI_PORT)
    print("   PS5 control ....... TCP %s" % CTRL)
    print("   PS5 datos ......... TCP %s" % DATAP)
    print("   PS5 busqueda ...... UDP %s%s" % (disc, "" if disc == 1006 else " (anuncio activo)"))
    print("   datos y copias .... %s" % DATA)
    print(" Ctrl+C para parar. Mantén Termux abierto mientras lo usas.")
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
