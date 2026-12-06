# iNK OS 27 como versión de KOReader

iNK deja de ser solo un plugin sobre KOReader: se entrega como una **distribución**
con su propia versión fija de KOReader.

- `BASE.txt`: versión de KOReader a la que está fijado iNK y qué se quita de la base.
- `overlay/`: archivos de KOReader reemplazados directamente (mismas rutas que en `koreader/`).
  - `frontend/ui/otamanager.lua`: desactiva la actualización propia de KOReader.
  - `frontend/ui/widget/button.lua`: botones en cápsula (antes, un parche en el plugin).
  - `frontend/ui/font.lua` + `fonts/Inter-*.otf`: toda la interfaz con la letra Inter.
  - `frontend/ui/size.lua`: esquinas redondeadas de ventanas (22) y botones (18).
  - `frontend/ui/widget/notification.lua`: avisos breves en cápsula.
  - `frontend/pluginloader.lua`: iNK se carga siempre; no es un plugin que se pueda apagar ni aparece en la lista de plugins.
  - `frontend/gettext.lua`: en pantalla el programa se llama "iNK" (no cambia rutas ni direcciones).
  - `resources/koreader.png`: la imagen de arranque y de reposo por defecto es el logo de iNK.
  El plugin detecta el archivo `INK_VERSION` y, si existe, deja de aplicar esos cambios por su cuenta.
- `build_ink.sh /ruta/a/koreader`: arma el zip (`koreader/` listo para copiar al Kindle).

Para subir de versión de KOReader: cambiar `BASE.txt`, comparar cada archivo del
overlay con el nuevo original, reaplicar, probar y publicar una versión nueva de iNK.
KOReader es AGPL-3.0: la distribución y su código fuente se publican bajo la misma licencia.
