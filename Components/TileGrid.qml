import QtQuick
import QtQuick.Controls

// TileGrid — grilla de QuadTile con columnas fijas: la celda reparte el ancho y cada QuadTile pone su
// propio aire (inset). Al moverse con el teclado el scroll sigue al elemento actual.
GridView {
    id: grid

    property int columns: 3
    property real tileRatio: 0.43           // alto / ancho de la celda

    cellWidth: Math.floor(width / columns)
    cellHeight: Math.round(cellWidth * tileRatio)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    keyNavigationWraps: true
    // No highlight item, but the view still scrolls to keep the current item in sight.
    highlightFollowsCurrentItem: true
    highlightMoveDuration: 120

    ScrollBar.vertical: ScrollBar {
        policy: ScrollBar.AsNeeded
        contentItem: Rectangle {
            implicitWidth: 4; radius: 2; color: Theme.surface3
        }
    }
}
