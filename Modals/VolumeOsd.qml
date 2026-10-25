// qmllint disable uncreatable-type
import QtQuick
import Quickshell.Services.Pipewire
import "../Components"

// VolumeOsd — OSD de audio. Hereda OsdBase (ciclo de vida + layout) y bindea su contenido según `kind`:
//   sink   → volumen de salida (icono por mute/umbrales, label Mudo/%); con boost la barra llega a 150 con marcador de 100%
//   source → micrófono (icono mic / mic-off, label Mudo/%)
//   output → salida recién elegida (label = nombre del dispositivo)
// Todo nativo PipeWire, sin procesos.
OsdBase {
    id: root

    property string kind: "sink"
    readonly property bool _isSource: kind === "source"
    readonly property bool _boosted: !_isSource && AudioSettings.boost

    cardWidth:       kind === "output" ? 360 : 292
    max:             _boosted ? 150 : 100
    labelWidth:      kind === "output" ? 190 : 46
    showHundredTick: _boosted

    // Contenido parametrizado (reactivo al estado del nodo)
    value:      _volumePct
    icon:       _isSource ? (root._muted ? "󰍭" : "󰍬") : IconHelpers.volIcon(root._volumePct / 100, root._muted)
    label:      kind === "output" ? root._nodeName : (root._muted ? "Mudo" : root._volumePct + "%")
    barColor:   root._muted ? Theme.muted2 : Theme.accent
    iconColor:  root._muted ? Theme.muted2 : Theme.accent
    labelColor: root._muted ? Theme.muted2 : Theme.text

    readonly property var node: _isSource ? Pipewire.defaultAudioSource : Pipewire.defaultAudioSink
    property int    _volumePct: 0
    property bool   _muted: false
    property string _nodeName: ""

    // Bind the node — REQUIRED for .audio.volume/.muted to be valid
    PwObjectTracker {
        objects: [root.node]
    }

    Connections {
        target: root.node?.audio ?? null
        function onVolumesChanged() { root._read() }
        function onMutedChanged()   { root._read() }
    }

    // Refresh on default node switch (node may not be bound yet)
    Connections {
        target: Pipewire
        function onDefaultAudioSinkChanged()   { root._read() }
        function onDefaultAudioSourceChanged() { root._read() }
    }

    function _read() {
        const v = root.node?.audio?.volume
        if (v !== undefined && v !== null && !isNaN(v)) root._volumePct = Math.round(v * 100)
        const m = root.node?.audio?.muted
        if (m !== undefined && m !== null) root._muted = m
        root._nodeName = root.node?.nickname || root.node?.description || root.node?.name || ""
    }

    function show(kind) {
        root.kind = kind || "sink"
        // Lectura nativa síncrona antes de mostrar (sin procesos).
        root._read()
        root.showCard()
    }
}
