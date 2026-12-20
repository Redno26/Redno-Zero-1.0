#!/usr/bin/env bash
# Construye la ISO de Redno Zero OS.
# Debe ejecutarse como root dentro de Debian bookworm (el workflow ya lo hace en un contenedor).
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")" && pwd)"
# Usar un directorio dentro de $RAIZ evita el cuello de botella de OverlayFS en Docker
BUILD="${BUILD_DIR:-$RAIZ/.tmp-build}"

# Garantiza que los montajes y archivos temporales se limpien incluso si el script falla
limpiar() {
  if [ -d "$BUILD" ]; then
    umount -lf "$BUILD/chroot/proc" "$BUILD/chroot/sys" "$BUILD/chroot/dev/pts" "$BUILD/chroot/dev" 2>/dev/null || true
    rm -rf "$BUILD"
  fi
}
trap limpiar EXIT

# --- ORDEN-INICIO ---
# Ordena el repo automáticamente: cada archivo conocido se mueve a su carpeta correcta,
# aunque lo hayas subido en otro lugar, con " (1)" en el nombre o con ".txt" al final.
destino() {
  case "$1" in
    *.list.chroot) echo "$RAIZ/config/package-lists/$1" ;;
    *.hook.chroot) echo "$RAIZ/config/hooks/live/$1" ;;
    redno-hub|redno-ajustes|redno-welcome|redno-instalador) echo "$RAIZ/config/includes.chroot/usr/local/bin/$1" ;;
    generar-marca.py) echo "$RAIZ/tools/$1" ;;
    banner.jpg|logo-1x1.jpg|fondo.jpg|configuracion.png|hub.png) echo "$RAIZ/branding/$1" ;;
  esac
}

ordenar_repo() {
  echo ">> Ordenando archivos del repo..."
  mkdir -p "$RAIZ/config/package-lists" "$RAIZ/config/hooks/live" \
           "$RAIZ/config/includes.chroot/usr/local/bin" "$RAIZ/tools" "$RAIZ/branding"
  local movidos=0 f b n d
  while IFS= read -r -d '' f; do
    b="$(basename "$f")"
    n="$(printf '%s' "$b" | sed -E 's/ ?\([0-9]+\)//g')"
    case "$n" in
      *.chroot.txt|*.sh.txt|*.py.txt|*.jpg.txt|*.jpeg.txt|redno-*.txt) n="${n%.txt}" ;;
    esac
    case "$n" in
      redno-hub.py|redno-ajustes.py|redno-welcome.py) n="${n%.py}" ;;
      banner.jpeg|logo-1x1.jpeg|fondo.jpeg) n="${n%.jpeg}.jpg" ;;
    esac
    d="$(destino "$n")"
    [ -n "$d" ] || continue
    [ "$f" = "$d" ] && continue
    if [ -e "$d" ]; then
      echo "   duplicado ignorado: ${f#$RAIZ/} (ya existe ${d#$RAIZ/})"
      rm -f "$f"
    else
      mv "$f" "$d"
      echo "   MOVIDO: ${f#$RAIZ/}  ->  ${d#$RAIZ/}"
      movidos=$((movidos + 1))
    fi
  done < <(find "$RAIZ" \( -path "$RAIZ/.git" -o -path "$RAIZ/.github" -o -path "$RAIZ/salida" \
                          -o -path "$RAIZ/.tmp-build" -o -path "$RAIZ/config/includes.chroot" \) -prune \
                -o -type f -print0)
  # Archivos .chroot sueltos en hooks/live que no son hooks (live-build los ejecutaría y fallaría)
  for f in "$RAIZ"/config/hooks/live/*.chroot; do
    [ -f "$f" ] || continue
    case "$f" in *.hook.chroot) ;; *)
      mkdir -p "$RAIZ/.sin-uso"; mv "$f" "$RAIZ/.sin-uso/"
      echo "   APARTADO (no es un hook): ${f#$RAIZ/}" ;;
    esac
  done
  echo "   $movidos archivo(s) movido(s)."
  # Aviso de lo que falte
  local falta=0 x
  for x in 0050-esenciales 0100-steam 0200-flatpak 0250-sin-debian 0300-redno 0400-desktop 0500-plymouth \
           0600-sin-contrasena 0700-pulido 0800-dock-y-barra 0850-perfiles 0900-verificar; do
    [ -f "$RAIZ/config/hooks/live/$x.hook.chroot" ] || { echo "   FALTA hook: $x.hook.chroot"; falta=1; }
  done
  for x in redno perfil live-extra dock instalador office; do
    [ -f "$RAIZ/config/package-lists/$x.list.chroot" ] || { echo "   FALTA lista: $x.list.chroot"; falta=1; }
  done
  for x in redno-hub redno-ajustes redno-welcome redno-instalador; do
    [ -f "$RAIZ/config/includes.chroot/usr/local/bin/$x" ] || { echo "   FALTA programa: $x"; falta=1; }
  done
  for x in tools/generar-marca.py branding/banner.jpg branding/logo-1x1.jpg; do
    [ -f "$RAIZ/$x" ] || { echo "   FALTA: $x"; falta=1; }
  done
  [ "$falta" = 0 ] && echo "   Todo en su lugar." || echo "   !! Sube lo que falta (el build puede fallar o salir incompleto)."
}
ordenar_repo
# --- ORDEN-FIN ---

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  live-build debootstrap squashfs-tools xorriso isolinux syslinux-common \
  grub-pc-bin grub-efi-amd64-bin grub-efi-ia32-bin mtools dosfstools \
  python3 python3-pil python3-numpy fonts-dejavu-core ca-certificates gnupg curl

# Parche: live-build trae "Debian GNU/Linux" fijo en varios scripts
for f in /usr/lib/live/build/binary_*; do
  [ -f "$f" ] && sed -i 's/Debian GNU\/Linux/Redno Zero OS/g' "$f" || true
done

# Regenera la marca (por si cambiaste los logos en branding/)
python3 "$RAIZ/tools/generar-marca.py"

rm -rf "$BUILD" && mkdir -p "$BUILD"
cp -a "$RAIZ/config" "$BUILD/config"


# Asegura que live-boot y live-config estén presentes (necesarios porque --apt-recommends es false)
mkdir -p "$BUILD/config/package-lists"
cat << 'EOF' > "$BUILD/config/package-lists/live-base.list.chroot"
live-boot
live-config
live-config-systemd
EOF

# Lista unificada de paquetes (para que el hook 0050 los instale de forma explícita y no dependa
# solo de las listas de live-build).
mkdir -p "$BUILD/config/includes.chroot/root"
cat "$BUILD"/config/package-lists/*.list.chroot 2>/dev/null | tr -d '\r' | sed 's/#.*//; s/[[:space:]]//g' \
  | grep -v '^$' | sort -u > "$BUILD/config/includes.chroot/root/redno-paquetes.txt"
echo ">> $(wc -l < "$BUILD/config/includes.chroot/root/redno-paquetes.txt") paquetes en las listas."

# La sesión live (autologin y sin contraseña) la configura el hook 0600-sin-contrasena.hook.chroot,
# solo cuando se arranca desde la ISO. Así el sistema instalado no hereda un autologin de "redno".

# Subir archivos por la web de GitHub pierde el permiso de ejecución: se restablece aquí
chmod +x "$BUILD"/config/hooks/live/* 2>/dev/null || true
chmod +x "$BUILD"/config/includes.chroot/usr/local/bin/* 2>/dev/null || true
cd "$BUILD"

lb config \
  --distribution bookworm \
  --architectures amd64 \
  --archive-areas "main contrib non-free non-free-firmware" \
  --binary-images iso-hybrid \
  --debian-installer none \
  --linux-flavours amd64 \
  --memtest none \
  --apt-recommends false \
  --security true --updates true \
  --chroot-squashfs-compression-type zstd \
  --iso-application "Redno Zero OS" \
  --iso-publisher "Redno" \
  --iso-volume "REDNO_ZERO" \
  --image-name "redno-zero-os" \
  --bootappend-live "boot=live components quiet splash username=redno hostname=redno-zero locales=es_PE.UTF-8 keyboard-layouts=latam timezone=America/Lima"

# Plantillas de arranque (ISOLINUX/GRUB): splash y textos con la marca de Redno
mkdir -p config/bootloaders
cp -a /usr/share/live/build/bootloaders/. config/bootloaders/
python3 "$RAIZ/tools/generar-marca.py" --bootloaders "$BUILD/config/bootloaders"

lb build 2>&1 | tee "$RAIZ/build.log"

# Comprobación: ¿quedó instalado todo lo que pedían las listas?
echo ">> Comprobando que se instalaron todos los paquetes..."
: > "$RAIZ/paquetes-faltantes.txt"
while read -r p; do
  dpkg-query --admindir="$BUILD/chroot/var/lib/dpkg" -W -f='${Status}' "$p" 2>/dev/null \
    | grep -q "install ok installed" || echo "$p" >> "$RAIZ/paquetes-faltantes.txt"
done < "$BUILD/config/includes.chroot/root/redno-paquetes.txt"
if [ -s "$RAIZ/paquetes-faltantes.txt" ]; then
  echo "!! Paquetes que NO quedaron instalados:"; cat "$RAIZ/paquetes-faltantes.txt"
else
  echo "OK: todos los paquetes de las listas quedaron instalados"
fi

# Revisión: que no quede "Debian" a la vista en arranque, sistema ni menús
echo ">> Buscando restos de Debian..."
{
  for f in "$BUILD"/binary/isolinux/*.cfg "$BUILD"/binary/boot/grub/*.cfg "$BUILD"/binary/.disk/info \
           "$BUILD"/chroot/usr/lib/os-release "$BUILD"/chroot/etc/issue "$BUILD"/chroot/etc/motd \
           "$BUILD"/chroot/etc/default/grub.d/*.cfg; do
    [ -f "$f" ] && grep -Hni "debian" "$f" | grep -vi "ID_LIKE" | sed 's/^/FUGA: /' || true
  done
  grep -il '^Name.*Debian' "$BUILD"/chroot/usr/share/applications/*.desktop 2>/dev/null | sed 's/^/FUGA (menú): /' || true
} | tee "$RAIZ/fugas-debian.txt"
[ -s "$RAIZ/fugas-debian.txt" ] && echo "!! Hay restos de Debian: mira fugas-debian.txt" || echo "OK: sin restos visibles de Debian"

mkdir -p "$RAIZ/salida"
mv -v "$BUILD"/*.iso "$RAIZ/salida/redno-zero-os-1.0-amd64.iso"
( cd "$RAIZ/salida" && sha256sum redno-zero-os-1.0-amd64.iso > redno-zero-os-1.0-amd64.iso.sha256 )

# Volver a $RAIZ y limpiar temporales antes de cerrar el contenedor
cd "$RAIZ"
limpiar

echo "Listo: $RAIZ/salida/redno-zero-os-1.0-amd64.iso"
