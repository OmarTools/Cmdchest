<p align="center">
  <img src="assets/cmdchest.png" alt="Cmdchest logo" width="160" height="160">
</p>

<h1 align="center">Cmdchest</h1>

<p align="center"><strong>Un clic. 297 herramientas de Windows. 12 idiomas.</strong><br>
Una caja de herramientas nativa de Windows que repara, limpia, protege y ajusta su PC: sin instalaciones, sin telemetría ni conjeturas.</p>

<p align="center">
  <a href="README.ar.md">العربية</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.zh.md">简体中文</a> ·
  <a href="README.hi.md">हिन्दी</a> ·
  <a href="README.pt.md">Português</a> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.ja.md">日本語</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6?style=flat-square">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-PowerShell%20%2B%20WPF-2B59E0?style=flat-square">
  <img alt="Tools" src="https://img.shields.io/badge/tools-297-16A394?style=flat-square">
  <img alt="Languages" src="https://img.shields.io/badge/languages-12-7B5CE0?style=flat-square">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-2A9D6B?style=flat-square">
</p>

<p align="center">
  <img src="assets/screenshot.png" alt="Ventana principal de Cmdchest: lista de categorías a la izquierda, tarjetas de herramientas en el centro y la consola de salida en vivo abajo" width="860">
</p>

---

## ¿Qué es Cmdchest?

Cmdchest es una única aplicación de escritorio de Windows que incluye **297 herramientas de mantenimiento cuidadosamente seleccionadas** en una ventana limpia y con capacidad de búsqueda. En lugar de buscar en las páginas del Panel de control, rutas de registro y comandos largos que se encuentran en foros aleatorios, elige una tarjeta, presiona **Ejecutar** y observa el resultado en vivo.

Cada herramienta está escrita como un comando real y transparente. Puede leerlo en la tarjeta, copiarlo o exportarlo como un archivo `.bat`. Nada está oculto.

## Por qué se destaca

- **297 herramientas en 18 categorías**: reparación, discos, red, limpieza, seguridad, eliminación, ajustes, aplicaciones, archivos, copias de seguridad, productividad, potencia y más.
- **Modelo de seguridad incorporado**: cada herramienta está etiquetada como Segura, Precaución o Riesgosa. Las herramientas riesgosas solicitan confirmación, muestran notas y, a menudo, proporcionan una herramienta para deshacer. Los puntos de restauración opcionales protegen antes de los cambios.
- **Manejo de administrador real**: Cmdchest solicita derechos de administrador cuando se inicia y vuelve a un modo claro de solo lectura con un botón de reinicio con un solo clic si lo rechaza.
- **Consola de salida en vivo**: las herramientas de larga duración transmiten su salida en tiempo real, con temporizador transcurrido, barra de progreso, botón de detener, copiar, borrar y exportar registros.
- **Favoritos y comandos personalizados**: fija las herramientas que usas, agrega tus propios comandos y exporta tus favoritos como un menú `.bat` portátil.
- **12 idiomas, soporte completo de derecha a izquierda**: inglés, árabe, español, francés, alemán, chino, hindi, portugués, ruso, japonés, indonesio y turco.
- **Cero dependencias, cero telemetría**: un pequeño ejecutable, sin conexión por diseño, nada llama a casa.
- **Ajustes de la comunidad, claramente marcados**: los ajustes opcionales de terceros están etiquetados con su fuente y se pueden ocultar por completo.

## Tour de funciones

| Categoría | lo que te da |
| --- | --- |
| Soluciones rápidas | Los problemas más comunes de Windows, a un clic de distancia |
| reparación de ventanas | DISM, SFC, puntos de restauración, impresoras, audio, configuración de arranque |
| Discos y almacenamiento | Estado de la unidad, análisis de errores, TRIM/defrag, análisis de espacio |
| Red e internet | DNS, Winsock, restablecimiento de proxy, ping, ruta de rastreo, contraseñas de Wi-Fi |
| Limpieza y velocidad | Archivos temporales, aplicaciones de inicio, acaparadores de memoria/CPU, planes de energía |
| Seguridad y privacidad | Defender, firewall, BitLocker, puertos, cuentas, bloqueo de hosts |
| Debloat y privacidad | Eliminar aplicaciones preinstaladas, desactivar telemetría, anuncios, Recall, Copilot |
| Ajustes de Windows | Explorador, barra de tareas, ajustes de rendimiento, cada uno con deshacer |
| Información y estado del sistema | Resumen de hardware, informes de batería/energía, registros de confiabilidad |
| Aplicaciones (winget) | Actualiza, busca, instala y exporta tu lista de aplicaciones |
| Archivos y carpetas | Ordenar, archivar, deduplicar, cambiar nombres en masa, comprimir, realizar copias de seguridad programadas |
| Herramientas y configuración de Windows | Accesos directos directos a cada consola de administración y página de configuración |
| Productividad y potencia | Notas, temporizadores, iniciador del espacio de trabajo, apagado, suspensión, bloqueo |

## empezar

1. Descargue **`Cmdchest.exe`** desde este repositorio.
2. Haga doble clic en él y acepte el mensaje del administrador.
3. Busque una herramienta, presione **Ejecutar** y lea el resultado en vivo.

Windows SmartScreen puede advertir sobre un nuevo ejecutable sin firmar. Elija **Más información → Ejecutar de todos modos**.

¿Prefieres el guión? Ejecute `Launch_Cmdchest.bat` o:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\Cmdchest.ps1
```

## como esta construido

```
Cmdchest.exe (C# launcher, embedded icon + version info)
   └─ extracts payload once to %LOCALAPPDATA%\Cmdchest\app
        ├─ Cmdchest.ps1        PowerShell + WPF application (UI, catalog, runner)
        ├─ locales/*.json      Translation packs (10 machine-assisted locales)
        ├─ cmdchest.ico        Application icon
        └─ cmdchest-transparent.png
```

- **UI:** WPF con un diseño XAML personalizado, catálogo basado en tarjetas, barra lateral oscura, sistema de color de riesgo, cambio RTL.
- **Motor:** PowerShell 5.1 — `System.Diagnostics.Process` con colas de salida asíncronas, transmisión en vivo, parada del árbol de procesos.
- **Localización:** Inglés y árabe integrados; otros idiomas son paquetes JSON basados ​​en datos cargados en tiempo de ejecución, con respaldo por cadena al inglés.
- **Catálogo:** un asistente compacto específico de dominio registra cada herramienta con nombre, descripción, comando, modo de ejecución, riesgo, tiempo, notas, indicaciones y deshacer.
- **Exportar:** las herramientas se pueden emitir como archivos `.bat` independientes (incluido el ajuste `-EncodedCommand` de PowerShell para scripts largos).
- **Activos:** logotipo procesado en una marca transparente en la aplicación y una `.ico` de varios tamaños.

### Construir desde la fuente

```powershell
# 1. Rebuild the executable (uses the .NET Framework C# compiler)
python build\build_exe.py

# 2. Optional: regenerate locale packs
$env:CMDOUT_STRINGS="$PWD\build\strings.json"
powershell -NoProfile -ExecutionPolicy Bypass -File Cmdchest.ps1 -NoElevate -DumpStrings
python build\translate.py
```

## Para reclutadores y gerentes de contratación

Cmdchest es una muestra compacta de ingeniería de productos de principio a fin:

- **Pensamiento sistémico**: orquestación de procesos, elevación, respaldo de UAC, terminación segura del árbol de procesos, manejo de stdout/stderr.
- **Mentalidad de seguridad**: niveles de riesgo explícitos, puertas de confirmación, puntos de restauración, rutas de deshacer, sin llamadas de red ni telemetría, comandos transparentes.
- **Creación de productos y UX**: 297 herramientas organizadas en 18 categorías, consola en vivo, búsqueda, favoritos, comandos personalizados, leyenda de riesgos accesible.
- **Internacionalización**: 12 idiomas, incluido el diseño RTL, paquetes de configuración regional basados ​​en datos y elegante respaldo.
- **Embalaje y entrega**: un iniciador nativo que incorpora la carga útil y el icono, los extrae según demanda y se envía como un solo ejecutable.

## Licencia

MIT: consulte [LICENSE](LICENSE).
