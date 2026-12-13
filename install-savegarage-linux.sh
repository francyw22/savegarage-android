#!/usr/bin/env bash
# ============================================================================
#  Save Garage en un Linux pequeno (Raspberry Pi / Armbian / Debian / Ubuntu, ARM o x86)
#  Objetivo: emparejar y transferir con la PS5 desde un cacharro de la red, y editar
#  desde el movil en http://IP:7283. Sin root en el movil, sin jailbreak en la PS5.
#
#  Uso:   bash install-savegarage-linux.sh
#  Luego: http://IP-DEL-CACHARRO:7283  (desde el movil, misma Wi-Fi)
#
#  Opciones por variable de entorno:
#    SG_USER=pi        usuario con el que corre el servicio (por defecto, quien lo instala)
#    SG_PORT=7283      puerto de la interfaz
#    SG_SETCAP=1       dar permiso de puertos bajos a python (por defecto 1)
#    SG_SERVICE=1      crear servicio systemd para que arranque solo (por defecto 1)
# ============================================================================
set -euo pipefail

SRC="${SG_SRC:-$HOME/save-garage}"
RUN_USER="${SG_USER:-$(id -un)}"
PORT="${SG_PORT:-7283}"
DO_SETCAP="${SG_SETCAP:-1}"
DO_SERVICE="${SG_SERVICE:-1}"
TARBALL="https://codeload.github.com/NotHGM/save-garage/tar.gz/refs/heads/main"

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*"; exit 1; }

command -v apt-get >/dev/null || die "Este script es para Debian/Ubuntu/Raspberry Pi OS/Armbian (apt)."
ARCH="$(uname -m)"; say "Arquitectura: $ARCH  ·  interfaz en el puerto $PORT"

# --- 1. paquetes -----------------------------------------------------------
say "1/5 Instalando Python y sus dos librerias (cryptography, psutil)"
sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends \
  python3 python3-cryptography python3-psutil curl ca-certificates tar >/dev/null
python3 - <<'EOF' || die "Faltan modulos de Python (cryptography/psutil)."
import sys
try:
    import cryptography, psutil
except Exception as e:
    print("  falta:", e); sys.exit(1)
print("  cryptography", cryptography.__version__, "/ psutil", psutil.__version__, "OK")
EOF

# --- 2. codigo -------------------------------------------------------------
if [ -f "$SRC/engine/main.py" ]; then
  say "2/5 Ya hay codigo en $SRC (no lo toco)"
else
  say "2/5 Descargando Save Garage (~43 MB)"
  TMP="$(mktemp -d)"
  curl -fL --retry 5 --retry-delay 2 -o "$TMP/sg.tgz" "$TARBALL" || die "No pude descargar el codigo."
  tar xzf "$TMP/sg.tgz" -C "$TMP"
  TOP="$(find "$TMP" -maxdepth 1 -mindepth 1 -type d | head -n1)"
  [ -f "$TOP/engine/main.py" ] || die "La descarga no tiene engine/main.py"
  rm -rf "$SRC"; mv "$TOP" "$SRC"; rm -rf "$TMP"
fi
mkdir -p "$HOME/.local/share/SaveGarage"

# --- 3. puertos bajos sin ser root ----------------------------------------
# La PS5 conecta a TCP 1004/1005 y busca en UDP 1006: por debajo de 1024 solo root puede escuchar.
# setcap se lo permite a este binario de Python (y a sus hijos) sin dar root a nada mas.
if [ "$DO_SETCAP" = "1" ]; then
  say "3/5 Permiso para los puertos 1004-1006 (setcap, sin ejecutar como root)"
  PY="$(readlink -f "$(command -v python3)")"
  if sudo setcap 'cap_net_bind_service=+ep' "$PY" 2>/dev/null; then
    getcap "$PY" 2>/dev/null || true
  else
    warn "No se pudo aplicar setcap. Alternativa: lanzar el servicio con sudo (SG_SETCAP=0 y arrancar a mano con sudo)."
  fi
else
  warn "setcap desactivado: para los puertos bajos hay que lanzar Save Garage con sudo."
fi

# --- 4. servicio (arranque automatico) ------------------------------------
if [ "$DO_SERVICE" = "1" ] && command -v systemctl >/dev/null && [ -d /run/systemd/system ]; then
  say "4/5 Creando servicio systemd (arranca solo, se reinicia si falla)"
  sudo tee /etc/systemd/system/savegarage.service >/dev/null <<EOF
[Unit]
Description=Save Garage (editor de partidas de GTA VI)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$RUN_USER
WorkingDirectory=$SRC
Environment=SAVEGARAGE_DATA=$HOME/.local/share/SaveGarage
Environment=SAVEGARAGE_HOST=0.0.0.0
Environment=SAVEGARAGE_PORT=$PORT
Environment=PYTHONUNBUFFERED=1
ExecStart=/usr/bin/env python3 $SRC/engine/main.py --no-browser
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  sudo systemctl daemon-reload
  sudo systemctl enable --now savegarage.service
  sleep 3
  systemctl --no-pager --lines=8 status savegarage.service || true
else
  warn "Sin systemd: arranca a mano con:  python3 $SRC/engine/main.py --open --host 0.0.0.0 --port $PORT"
fi

# --- 5. resumen ------------------------------------------------------------
IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[ -n "${IP:-}" ] || IP="<IP-del-cacharro>"
say "5/5 Listo"
cat <<EOF

  En el MOVIL, abre:   http://$IP:$PORT
  Datos y copias:      $HOME/.local/share/SaveGarage
  Codigo:              $SRC

  En el editor:        1) Find my PS5   2) Sign in to GarlicSaves   3) Start pairing
                      4) Download save (pulsa el boton de encendido de la PS5 ~1 s)
                      5) edita   6) Send save to PS5 (borra antes el save en la consola)

  Comandos utiles:
    sudo systemctl status savegarage      # estado
    sudo systemctl restart savegarage     # reiniciar
    sudo journalctl -u savegarage -f      # ver el log en vivo

  Firewall (si lo tienes activo):
    sudo ufw allow $PORT/tcp && sudo ufw allow 1004:1005/tcp && sudo ufw allow 1006/udp
EOF
