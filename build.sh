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

# Configura autologin en LightDM para entrar directo al escritorio sin pedir contraseña
mkdir -p "$BUILD/config/hooks/live"
cat << 'EOF' > "$BUILD/config/hooks/live/0999-autologin.hook.chroot"
#!/bin/sh
set -e
mkdir -p /etc/lightdm/lightdm.conf.d
cat << 'CONF' > /etc/lightdm/lightdm.conf.d/01-redno-autologin.conf
[Seat:*]
autologin-user=redno
autologin-user-timeout=0
CONF
EOF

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
