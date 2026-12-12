# Quickshell Desktop Shell

Shell de escritorio para Hyprland escrita en QML con [Quickshell](https://quickshell.org) 0.3.2.

## Capturas de Interfaz

### Barra Superior (Top Bar)

![Top Bar](assets/topBar.png)

**Componentes:**

- [Barra Izquierda](assets/topBarLeft.png) - Widget de estado (CPU, RAM, Disco, Red, Bluetooth)
- [Centro](assets/topBarCenter.png) - Reloj, fecha y música
- [Derecha](assets/topBarRight.png) - Notificaciones y controles rápidos

### Modales del Sistema

![CPU](assets/cpuModal.png)
![RAM](assets/ramModal.png)
![Disco](assets/diskModal.png)
![GPU](assets/gpuModal.png)
![Ventilador](assets/fanModal.png)
![Batería](assets/batteryModal.png)

### Widgets de Estado

![Audio](assets/audio.png)
![Bluetooth](assets/bluethoot.png)
![WiFi](assets/wifiModal.png)
![Clima](assets/clima.png)
![Calendario](assets/calendar.png)
![Portapapeles](assets/clipBoard.png)
![Idioma](assets/languaje.png)

![Notificación de Música](assets/musicNotification.png)

## Características Principales

- **Widgets de estado en tiempo real**: CPU, RAM, Disco, GPU, Red, Bluetooth, Audio
- **Modales informativos**: Detalles del sistema, monitorización en vivo
- **Notificaciones**: Música, WiFi, sistema, clima
- **Avisos de batería**: baja (20%, cada 5% menos), crítica (5%, suspende a los 2 min si sigue descargando), desenchufar (80%) y carga completa (`scripts/battery-notify.sh`)
- **Presets de animación de Hyprland**: Default, Popin Soft (end4), macOS, Fast y Disabled, elegibles en Centro de Control → Animations o con `scripts/animations.sh set <id>`; la elección se guarda en `config/animation-preset` y `~/.config/hypr/config/animations.lua` la carga al iniciar
- **Modo juego/batería**: tarjeta "Game mode" en el Centro de Control (o `scripts/gamemode.sh toggle`) que quita gaps, rounding, sombras, blur y animaciones, y al apagarlo restaura los valores anteriores y el preset de animación
- **Luz nocturna**: tocar el icono del slider de brillo en el Centro de Control (o `scripts/nightlight.sh toggle`) calienta la pantalla con hyprsunset; la elección se guarda en `config/nightlight` y se restaura al iniciar Quickshell. La tarjeta *Night light* abre un panel para encenderla y regular la temperatura (2500–6000 K, presets Warm/Medium/Soft); el valor se guarda en `config/nightlight-temperature` (por defecto 4000 K) y se aplica en vivo (`scripts/nightlight.sh temperature [K]`)
- **Mezclador por app**: Centro de Control → Audio → *Aplicaciones* lista cada app que reproduce audio (nombre, lo que suena e ícono) con su volumen y mute, nativo vía PipeWire (sin pavucontrol); respeta el tope de 100%/150% del boost. El chip de salida de cada app abre la lista de sinks: elegir uno la fija ahí de forma persistente (ícono de pin), elegir la *Predeterminada* la vuelve a seguir al default. Cambiar la salida default ya no mueve las apps fijadas
- **Salida por app (CLI)**: `scripts/audio-route.sh` lista los sinks y las apps activas y permite mandar cada app a un altavoz, audífonos o HDMI. `move <app> <sink>` rutea en caliente; `pin <app> <sink>` además lo deja persistente usando el estado nativo de WirePlumber (`node.stream.restore-target`), así la app nace siempre en ese sink; `pins` lista los ruteos guardados y `unpin <app>` los borra sin tocar volumen ni mute. No se escribe ningún `.conf` con nombres de dispositivo: si el sink guardado no existe, la app cae al default. Selecciona por nombre (`speaker`, `usb`, `hdmi`), nunca por índice: los índices de `pactl` y `wpctl` no coinciden
- **Portapapeles**: Historial con cliphist
- **Alt-tab**: selector de ventanas en orden de uso reciente con vista previa en vivo, construido con `Hyprland.toplevels` y `DesktopEntries` (sin procesos externos)
- **Red y Bluetooth nativos**: WiFi (conectar con o sin contraseña), Ethernet y Bluetooth vía las APIs `Networking` y `Bluetooth` de Quickshell; IP, gateway y DNS con una sola llamada a `nmcli` (y `resolvectl` si DNS lo gestiona systemd-resolved)
- **Clima**: Integración con Open-Meteo API
- **Calendario**: Vista de fecha
- **Interfaz en español**
- **Temas**: Catppuccin Mocha por defecto, temas HyDE y paleta generada con matugen a partir del fondo

## Estructura de Proyecto

```
quickshell/
├── shell.qml           # Punto de entrada principal
├── Components/         # Elementos UI reutilizables (Theme.qml, TopBar.qml, SysData.qml, OverlaysManager.qml)
├── Widgets/            # Componentes de la barra de estado
├── Modals/             # Ventanas superpuestas (ControlCenter.qml, WindowSwitcher.qml, SpotlightModal.qml…)
│   ├── cc/             # Controladores y paneles del Centro de Control
│   └── overlays/       # OverlayWindow y overlays (clima, reloj, energía, música, stats)
├── hypr/animations/    # Presets de animación de Hyprland (Lua)
├── scripts/            # Scripts backend (Bash/Python); hw-discovery.sh descubre el hardware al arrancar
│   └── qs-helper/      # Binario Go: spotlight, portapapeles, wallpapers, clima
├── config/             # Archivos de configuración JSON
├── packages.sh         # Instalador de dependencias (Fedora/dnf)
└── assets/             # Imágenes y capturas de UI
```

## Instalación

Ver `install.sh` para instrucciones completas (`bash install.sh --list-groups` muestra los grupos de paquetes opcionales).

`qs-helper` no se compila en la instalación: `scripts/qs-helper-install.sh` descarga `qs-helper-linux-amd64` del
release más reciente de GitHub y verifica su SHA-256. Los releases se publican con el workflow
`qs-helper release` (`gh workflow run qs-helper-release.yml -f version=vX.Y.Z`). Para desarrollo local:
`cd scripts/qs-helper && go build -o qs-helper .`

En una instalación nueva el tema por defecto es **Catppuccin Mocha** con uno de sus wallpapers elegido al azar
(`scripts/theme-default.sh`; requiere red para descargar el tema, si no queda matugen). El fondo, GTK, iconos y
kitty se aplican en el primer arranque de Hyprland. Un tema ya elegido nunca se reemplaza. La paleta
(`Components/Theme.qml`) y el estado de tema/fondo en `config/` son de cada máquina y no se versionan.

## Dependencias

La lista completa está en `packages.sh` (Fedora/dnf). Lo principal:

- **Servicios usados por API nativa de Quickshell**: Hyprland (IPC), PipeWire + WirePlumber, NetworkManager, BlueZ, UPower, power-profiles-daemon o tuned-ppd.
- **Herramientas externas**: hypridle, hyprsunset, cliphist + wl-clipboard, cava, brightnessctl, grim + slurp, matugen, mpDris2 (MPRIS), jq, curl y `pactl` (puertos, tarjetas y ruteo de audio que la API de PipeWire no expone).
- **Opcionales**: `nvidia-smi` (métricas de GPU NVIDIA), systemd-resolved (`resolvectl`, DNS en el panel WiFi).

Las métricas de sistema (CPU, RAM, disco, red, ventilador, GPU AMD/Intel) se leen de forma nativa con
`FileView` sobre `/proc` y `/sys`; ya no dependen de `dgop` ni de un backend Python.

## Desarrollo

Las herramientas QML vienen en `qt6-qtdeclarative-devel` y en Fedora **no están en el `PATH`**:

| Herramienta | Ruta | Uso |
|---|---|---|
| `qmllint` | `/usr/lib64/qt6/bin/qmllint` | `bash scripts/qmllint.sh <archivos.qml>` (agrega el import path de `qs:`; no llamar a `qmllint` directo) |
| `qmltestrunner` | `/usr/lib64/qt6/bin/qmltestrunner` | `bash scripts/tests/qml.test.sh` (corre todos los `scripts/tests/tst_*.qml`, con `QT_QPA_PLATFORM=offscreen`) |

Ambos wrappers aceptan otra ruta con `QMLLINT=…` / `QMLTESTRUNNER=…`. La lógica que se quiere testear con
`qmltestrunner` va en librerías JS sin tipos de Quickshell (p. ej. `Components/audio-devices.js`), porque
los módulos de Quickshell no cargan fuera del runtime. Los tests de scripts son `bash scripts/tests/<nombre>.test.sh`.

Para probar un controller real contra el sistema, un test puede levantar una config de Quickshell descartable
(`qs -p <dir>`) que importe `file://<repo>/Modals/cc`; así lo hace `scripts/tests/audio-mixer.test.sh` con
PipeWire (se saltea si no hay sesión de audio). En esas configs usar `console.warn`: `console.log` no sale en el log.
