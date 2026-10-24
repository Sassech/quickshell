// qmllint disable uncreatable-type
import QtQuick
import Quickshell.Services.Pipewire
import "../Components"

// VolumeOsd — OSD de volumen. Hereda OsdBase (ciclo de vida + layout) y bindea su contenido: icono por mute/umbrales, label Mudo/%, barra
// sobre max=150 (admite boost >100%) con marcador de 100%. Todo nativo PipeWire, sin procesos.
OsdBase {
    id: root

    cardWidth:       292
    max:             150
    labelWidth:      46
    showHundredTick: true

    // Contenido parametrizado (reactivo al estado del sink)
    value:      _volumePct
    icon:       IconHelpers.volIcon(root._volumePct / 100, root._muted)
    label:      root._muted ? "Mudo" : root._volumePct + "%"
    barColor:   root._muted ? Theme.muted2 : Theme.accent
    iconColor:  root._muted ? Theme.muted2 : Theme.accent
    labelColor: root._muted ? Theme.muted2 : Theme.text

    readonly property var sink: Pipewire.defaultAudioSink
    property int    _volumePct: 0
    property bool   _muted: false

    // Bind the sink node — REQUIRED for .audio.volume/.muted to be valid
    PwObjectTracker {
        objects: [root.sink]
    }

    Connections {
        target: root.sink?.audio ?? null
        function onVolumesChanged() {
            const v = root.sink?.audio?.volume
            if (v !== undefined && v !== null && !isNaN(v)) root._volumePct = Math.round(v * 100)
        }
        function onMutedChanged() {
            const m = root.sink?.audio?.muted
            if (m !== undefined && m !== null) root._muted = m
        }
    }

    // Refresh on sink switch (node may not be bound yet)
    Connections {
        target: Pipewire
        function onDefaultAudioSinkChanged() {
            const v = root.sink?.audio?.volume
            if (v !== undefined && v !== null && !isNaN(v)) {
                root._volumePct = Math.round(v * 100)
            }
        }
    }

    function show() {
        // Lectura nativa síncrona antes de mostrar (sin procesos).
        const v = root.sink?.audio?.volume
        if (v !== undefined && v !== null && !isNaN(v)) root._volumePct = Math.round(v * 100)
        const m = root.sink?.audio?.muted
        if (m !== undefined && m !== null) root._muted = m
        root.showCard()
    }
}
