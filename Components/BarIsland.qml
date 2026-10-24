import QtQuick
import QtQuick.Layouts

// BarIsland — grupo de widgets de la barra al estilo HyDE (waybar con módulos agrupados).
// shape: "pill" = todas las esquinas con Theme.radius; "leaf" = esquinas opuestas
// (arriba-izquierda y abajo-derecha) con Theme.radiusLarge y las otras casi rectas.
// Un tema cuadrado (rounding 0) deja todas las esquinas en 0. Se oculta si no tiene hijos visibles.
Rectangle {
    id: root

    property string shape: "pill"
    property int padding: Theme.spacingSmall
    // Leaf: radius of the two nearly square corners (never above Theme.radius).
    property int leafMinorRadius: 2
    default property alias content: row.data

    readonly property int _major: shape === "leaf" ? Theme.radiusLarge : Theme.radius
    readonly property int _minor: shape === "leaf" ? Math.min(root.leafMinorRadius, Theme.radius) : Theme.radius

    visible: row.visibleChildren.length > 0
    implicitWidth: row.implicitWidth + 2 * root.padding
    implicitHeight: 30
    color: Theme.cardBg
    border.width: 1
    border.color: Theme.borderSubtle

    topLeftRadius:     root._major
    bottomRightRadius: root._major
    topRightRadius:    root._minor
    bottomLeftRadius:  root._minor

    // RowLayout centra verticalmente widgets de distinta altura (24-28 px).
    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: Theme.spacingSmall
    }
}
