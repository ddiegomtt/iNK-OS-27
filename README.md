<p align="center">
  <img src="docs/logo.png" width="140" alt="Logo de iNK 27">
</p>

<h1 align="center">iNK OS 27</h1>

<p align="center">
  Una interfaz estilo <b>iOS 27 · Liquid Glass</b> para <a href="https://github.com/koreader/koreader">KOReader</a>, pensada para pantallas e-ink en escala de grises.<br>
  Hecha para el <b>Kindle Paperwhite de 12.ª generación</b> (7", 1264 × 1680).
</p>

> **Estado:** en pruebas. Se ha revisado en simulación, todavía no en un Kindle real. Úsala con cuidado y mantén una copia de tu carpeta `koreader`.

## ¿Para qué sirve?

KOReader es un lector potente pero su interfaz es técnica. **iNK OS 27** es un plugin que la reemplaza por una más clara y cómoda, sin cambiar lo que KOReader ya hace: tus libros, ajustes y plugins siguen funcionando igual.

## Qué incluye

- **Inicio** con biblioteca, colecciones, pestañas, reloj, Wi-Fi y anillo de batería (con rayo al cargar).
- **Biblioteca de apps**: tus plugins de KOReader como apps con su icono.
- **Centro de control**: brillo, luz cálida, Wi-Fi, reposo y más, en tarjetas de cristal.
- **Ajustes** reorganizados en páginas al estilo iOS, con ventanas, selectores y avisos propios.
- **Lector** con barras y menús rediseñados (solo lo que KOReader ya hace).
- **Cómics y manga**: elige si los `.cbz` se abren con [Meguru](https://github.com/Craftwork2720/meguru.koplugin) o con el lector de KOReader.
- **Modo noche** que respeta portadas, mangas e iconos.
- **Actualización desde el Kindle** con aviso, verificación y copia de respaldo.

## Instalar

1. Descarga `iNK_vX.Y.Z.zip` desde [Releases](../../releases).
2. Copia la carpeta `ink.koplugin` a `koreader/plugins/` en tu Kindle.
3. Reinicia KOReader. Los pasos detallados, en español y para principiantes, están en `INSTRUCTIVO.txt`.

## Actualizar desde el Kindle

Ajustes > General > "Buscar actualización de iNK OS 27". Pregunta antes de instalar y guarda la versión anterior en `ink.koplugin.respaldo`.

## Publicar una versión (para quien mantiene el repo)

El Kindle lee la última *Release*. El tag debe ser `v` + el número de `version` de `ink.koplugin/_meta.lua`, y debe adjuntarse `iNK_vX.Y.Z.zip` con la carpeta `ink.koplugin` dentro.

## Créditos e inspiración

- El diseño se inspira en el lenguaje visual de **iOS 27 y Liquid Glass de Apple**. Este proyecto es independiente: no está afiliado ni respaldado por Apple, y no usa sus iconos ni sus logos.
- Funciona sobre [KOReader](https://github.com/koreader/koreader) (AGPL-3.0).
- Meguru es de su autor, Craftwork2720 (AGPL-3.0); iNK solo se integra con él y no incluye su código.
