#!/bin/sh
# iNK OS 27 como versión de KOReader (no como capa).
# Toma una instalación de KOReader EXACTAMENTE de la versión fijada en BASE.txt,
# la limpia de datos de usuario y de plugins ajenos, aplica distro/overlay (archivos
# de KOReader reemplazados), integra el plugin iNK y arma el zip listo para copiar al Kindle.
#
# Uso:  sh distro/build_ink.sh /ruta/a/koreader [salida.zip]
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
BASE_DIR=${1:?"falta la carpeta koreader de la versión base"}
. "$HERE/BASE.txt"

[ -f "$BASE_DIR/git-rev" ] || { echo "No parece una carpeta koreader: falta git-rev"; exit 1; }
found=$(head -n1 "$BASE_DIR/git-rev" | tr -d '\r')
case "$found" in
  "$KOREADER_VERSION"*) ;;
  *) echo "Versión de KOReader distinta: tengo '$found', iNK está fijado a '$KOREADER_VERSION'."; exit 1;;
esac

INK_VERSION=$(sed -n 's/.*version *= *"\([^"]*\)".*/\1/p' "$REPO/ink.koplugin/_meta.lua" | head -n1)
OUT=${2:-"$REPO/iNK-OS-27_${INK_VERSION}_koreader-${KOREADER_VERSION}_kindlehf.zip"}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
DEST="$WORK/koreader"

echo "1/5 copiando base $KOREADER_VERSION"
mkdir -p "$DEST"
( cd "$BASE_DIR" && tar cf - . ) | ( cd "$DEST" && tar xf - )

echo "2/5 quitando datos de usuario, OTA y plugins ajenos"
for x in $REMOVE; do rm -rf "$DEST/$x"; done
for p in $THIRD_PARTY_PLUGINS; do rm -rf "$DEST/plugins/$p"; done
rm -rf "$DEST/patches" ; mkdir -p "$DEST/patches"

echo "3/5 aplicando archivos reemplazados (overlay)"
( cd "$HERE/overlay" && tar cf - . ) | ( cd "$DEST" && tar xf - )

echo "4/5 integrando iNK $INK_VERSION"
rm -rf "$DEST/plugins/ink.koplugin"
cp -r "$REPO/ink.koplugin" "$DEST/plugins/ink.koplugin"
printf 'iNK OS 27 %s sobre KOReader %s\n' "$INK_VERSION" "$KOREADER_VERSION" > "$DEST/INK_VERSION"
mkdir -p "$DEST/ota"   # vacío: sin actualizaciones propias de KOReader

echo "5/5 empaquetando $OUT"
( cd "$WORK" && zip -qr "$OUT" koreader )
echo "listo: $OUT"
