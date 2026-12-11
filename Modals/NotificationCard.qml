// qmllint disable uncreatable-type
pragma ComponentBehavior: Bound
import QtQuick
import "../Components"
import "../Components/notification-model.js" as NotifModel

// NotificationCard — tarjeta de notificación (sin ventana). La pila y los timers
// de pantalla viven en NotificationStack.qml; acá solo presentación + auto-cierre.
Rectangle {
    id: root

    // Datos de la notificación
    property string title: ""
    property string body: ""
    property string icon: ""
    property string appName: ""
    property string appIcon: ""
    property bool   urgent: false
    property int    count: 1
    property string timeLabel: ""       // "HH:mm" ya formateado (el rol del modelo no soporta epoch ms)
    property int    timeoutMs: 4000
    property int    renewal: 0          // cambia cuando un duplicado refresca el timer
    property double _deadline: 0        // autocierre normal (se corre al reanudar una pausa)
    property double _hardDeadline: 0    // tope duro absoluto (hover/duplicados no lo mueven)
    property double _pausedAt: 0
    readonly property bool isPaused: hoverHandler.hovered || root.expanded
        || root.replyOpen || root.actionsExpanded
    property real   slideFrom: 40       // offset de entrada/salida (según el borde)
    property var    actions: []         // NotificationAction[] (incluye "default")
    property var    notification: null  // Notification* para reply inline
    property bool   hasReply: false
    property string replyPlaceholder: ""
    property bool   resident: false

    // Estado local
    property bool expanded: false
    property bool actionsExpanded: false
    property bool replyOpen: false
    property bool closing: false
    property string _closeReason: ""

    signal closed(string reason)
    signal replyRequested()
    signal replyClosed()

    width: parent ? parent.width : 400
    implicitHeight: content.implicitHeight + 28
    radius: 12
    color: Theme.surface1
    border.width: 1
    border.color: root.urgent
        ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.55)
        : Theme.borderSubtle
    clip: true

    transform: Translate { id: slide; x: root.slideFrom }

    // Acciones visibles (el "default" se dispara clickeando el cuerpo)
    readonly property var actionButtons: {
        const out = []
        for (var i = 0; i < root.actions.length; i++) {
            const a = root.actions[i]
            if (a && a.identifier !== "default") out.push(a)
        }
        return out
    }
    readonly property var footerActions: {
        if (root.actionsExpanded) return []
        if (root.actionButtons.length > 2) return root.actionButtons.slice(0, 2)
        return root.actionButtons
    }
    readonly property bool hasOverflow: root.actionButtons.length > 2

    Component.onCompleted: {
        slide.x = root.slideFrom
        root.opacity = 0
        const now = Date.now()
        root._hardDeadline = now + NotifModel.HARD_MAX_MS
        root._deadline = NotifModel.firstDeadline(now, root.timeoutMs, NotifModel.HARD_MAX_MS)
        if (root.isPaused) root._pausedAt = now
        introAnim.start()
    }

    SequentialAnimation {
        id: introAnim
        ParallelAnimation {
            NumberAnimation { target: slide; property: "x"; to: 0; duration: 200; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "opacity"; to: 1; duration: 160; easing.type: Easing.OutCubic }
        }
    }

    SequentialAnimation {
        id: exitAnim
        ParallelAnimation {
            NumberAnimation { target: slide; property: "x"; to: root.slideFrom; duration: 160; easing.type: Easing.InCubic }
            NumberAnimation { target: root; property: "opacity"; to: 0; duration: 140; easing.type: Easing.InCubic }
        }
        ScriptAction { script: root.closed(root._closeReason) }
    }

    // Auto-cierre con pausa real: el tiempo en hover/expandido no consume el
    // timeout, pero la tarjeta nunca vive más de HARD_MAX_MS. Mientras se
    // responde no se cierra: perder el texto sería peor que un toast largo.
    Timer {
        id: lifetimeTicker
        interval: 200
        repeat: true
        running: !root.closing
        onTriggered: {
            if (root.replyOpen) return
            if (NotifModel.expired(Date.now(), root._deadline, root._hardDeadline, root.isPaused))
                root.close("expire")
        }
    }

    // Hover sobre toda la tarjeta: los Text de arriba se comen los eventos de
    // un MouseArea, por eso un handler pasivo. Pausa el auto-cierre.
    HoverHandler { id: hoverHandler }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onClicked: root._onCardClicked()
    }

    function _onCardClicked() {
        if (root.closing) return
        const def = root._findAction("default")
        if (def) { root._invoke(def); return }
        if (bodyText.truncated) root.expanded = !root.expanded
    }

    function _findAction(identifier) {
        for (var i = 0; i < root.actions.length; i++) {
            const a = root.actions[i]
            if (a && a.identifier === identifier) return a
        }
        return null
    }

    function _invoke(action) {
        if (!action) return
        console.log("[notif-action]", JSON.stringify({
            app: root.appName,
            id: action.identifier ?? "",
            text: action.text ?? ""
        }))
        try {
            action.invoke()
        } catch (e) {
            console.log("[notif-action] invoke failed: " + e)
        }
        // invoke() ya cierra la notificación cuando resident es false.
        if (!root.resident) root.close("action")
    }

    function _sendReply() {
        const text = replyField.text.trim()
        if (text === "") return
        try {
            if (root.notification && root.notification.hasInlineReply)
                root.notification.sendInlineReply(text)
        } catch (e) {
            console.log("[notif-reply] send failed: " + e)
        }
        replyField.text = ""
        root.replyOpen = false
        root.close("reply")
    }

    // Animación de salida única. El stack decide qué hacer con la notificación
    // según el motivo (expire → expirar, dismiss → cerrar, action → ya cerrada).
    function close(reason) {
        if (root.closing) return
        root._closeReason = reason
        root.closing = true
        exitAnim.start()
    }

    onReplyOpenChanged: {
        if (root.replyOpen) {
            Qt.callLater(function() { replyField.forceActiveFocus() })
        } else {
            root.replyClosed()
        }
    }
    onIsPausedChanged: {
        if (root.closing) return
        const now = Date.now()
        if (root.isPaused) {
            if (root._pausedAt === 0) root._pausedAt = now
        } else if (root._pausedAt > 0) {
            root._deadline = NotifModel.resumeDeadline(root._deadline, now - root._pausedAt)
            root._pausedAt = 0
        }
    }

    // Un duplicado refresca el deadline, pero nunca más allá del tope duro.
    onRenewalChanged: {
        if (root.closing) return
        const now = Date.now()
        root._deadline = NotifModel.renewDeadline(now, root.timeoutMs, root._hardDeadline)
        if (root.isPaused) root._pausedAt = now
    }

    // ── Contenido ─────────────────────────────────────────────────────────
    Column {
        id: content
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 14
        }
        spacing: 8

        Row {
            id: topRow
            width: parent.width
            spacing: 12

            // Icono (foto de perfil o icono de app) + badge de la app
            Item {
                id: iconBox
                width: 40
                height: 40
                anchors.top: parent.top

                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    color: Theme.surface2
                    clip: true

                    Image {
                        id: iconImg
                        anchors.fill: parent
                        source: NotifModel.iconSource(root.icon)
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 80
                        sourceSize.height: 80
                        asynchronous: true
                        visible: status === Image.Ready
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: iconImg.status !== Image.Ready
                        text: "󰂚"
                        color: Theme.muted1
                        font.pixelSize: 18
                    }
                }

                Rectangle {
                    id: appBadge
                    visible: _badgeSource !== ""
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: 16
                    height: 16
                    radius: 8
                    color: Theme.surface1
                    border.width: 1
                    border.color: Theme.borderSubtle

                    readonly property string _badgeSource: NotifModel.iconSource(root.appIcon)

                    Image {
                        anchors.centerIn: parent
                        source: appBadge._badgeSource
                        sourceSize.width: 24
                        sourceSize.height: 24
                        width: 11
                        height: 11
                        asynchronous: true
                    }
                }
            }

            Column {
                id: textColumn
                width: topRow.width - iconBox.width - topRow.spacing - 24
                spacing: 3

                Text {
                    id: appLabel
                    text: root.appName
                    color: Theme.muted2
                    font.pixelSize: 10
                    width: parent.width
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    visible: text !== ""
                }

                Row {
                    id: titleRow
                    width: parent.width
                    height: Math.max(titleText.implicitHeight, countChip.visible ? countChip.implicitHeight : 0)
                    spacing: 6

                    Text {
                        id: titleText
                        text: root.title
                        color: Theme.text
                        font.pixelSize: 14
                        font.bold: true
                        width: Math.min(implicitWidth, titleRow.width - (countChip.visible ? countChip.width + 6 : 0))
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        visible: text !== ""
                    }

                    // Los duplicados colapsados se cuentan acá, junto al título.
                    Rectangle {
                        id: countChip
                        visible: root.count > 1
                        y: (titleRow.height - height) / 2
                        implicitWidth: countLabel.implicitWidth + 10
                        implicitHeight: 15
                        radius: 5
                        color: Theme.accentSurface

                        Text {
                            id: countLabel
                            anchors.centerIn: parent
                            text: "×" + root.count
                            color: Theme.text
                            font.pixelSize: 9
                            font.bold: true
                        }
                    }
                }

                Text {
                    id: bodyText
                    text: root.body
                    color: Theme.muted1
                    font.pixelSize: 13
                    lineHeight: 1.2
                    width: parent.width
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    // EL cuwerpo puede expandirse hasta 20 líneas, pero por defecto se muestran 4 y se elidea
                    maximumLineCount: root.expanded ? 20 : 4
                    elide: root.expanded ? Text.ElideNone : Text.ElideRight
                    visible: text !== ""
                }

                Text {
                    visible: bodyText.text !== "" && (bodyText.truncated || root.expanded)
                    text: root.expanded ? "ver menos" : "ver más"
                    color: Theme.sky
                    font.pixelSize: 11

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.expanded = !root.expanded
                    }
                }

                // Reply inline (solo apps que lo soportan)
                Row {
                    width: parent.width
                    spacing: 6
                    visible: root.replyOpen

                    Rectangle {
                        width: parent.width - sendBtn.width - parent.spacing
                        height: 30
                        radius: 8
                        color: Theme.surface2
                        border.width: 1
                        border.color: Theme.borderSubtle

                        TextInput {
                            id: replyField
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: 12
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.text
                            clip: true
                            focus: root.replyOpen
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root._sendReply()
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Escape) {
                                    root.replyOpen = false
                                    event.accepted = true
                                }
                            }
                        }

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            verticalAlignment: Text.AlignVCenter
                            text: root.replyPlaceholder !== "" ? root.replyPlaceholder : "Responder…"
                            color: Theme.muted3
                            font.pixelSize: 12
                            visible: replyField.text === ""
                        }
                    }

                    Rectangle {
                        id: sendBtn
                        width: 60
                        height: 30
                        radius: 8
                        color: sendMouse.containsMouse ? Theme.accentSurface : Theme.surface2
                        border.width: 1
                        border.color: Theme.borderSubtle

                        Text {
                            anchors.centerIn: parent
                            text: "Enviar"
                            color: Theme.text
                            font.pixelSize: 11
                        }

                        MouseArea {
                            id: sendMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root._sendReply()
                        }
                    }
                }
            }
        }

        // Lista completa de acciones (solo si hay más de 2)
        Column {
            id: actionsList
            width: parent.width
            spacing: 2
            visible: root.actionsExpanded

            Repeater {
                model: root.actionButtons

                Rectangle {
                    id: overflowRow
                    required property var modelData
                    width: actionsList.width
                    height: 26
                    radius: 6
                    color: overflowMouse.containsMouse ? Theme.hover : "transparent"

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 16
                        text: overflowRow.modelData.text
                        color: Theme.accent
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: overflowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root._invoke(overflowRow.modelData)
                    }
                }
            }
        }

        Item {
            id: footer
            width: parent.width
            height: 22

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.timeLabel
                color: Theme.muted2
                font.pixelSize: 10
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                layoutDirection: Qt.RightToLeft

                Repeater {
                    model: root.footerActions

                    Rectangle {
                        id: footerAction
                        required property var modelData
                        radius: 6
                        color: footerActionMouse.containsMouse ? Theme.hover : "transparent"
                        implicitWidth: Math.min(footerActionLabel.implicitWidth, 160) + 14
                        implicitHeight: 22

                        Text {
                            id: footerActionLabel
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, 160)
                            text: footerAction.modelData.text
                            color: Theme.accent
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }

                        MouseArea {
                            id: footerActionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root._invoke(footerAction.modelData)
                        }
                    }
                }

                Rectangle {
                    visible: root.hasOverflow
                    radius: 6
                    color: moreMouse.containsMouse ? Theme.hover : "transparent"
                    implicitWidth: 22
                    implicitHeight: 22

                    Text {
                        anchors.centerIn: parent
                        text: root.actionsExpanded ? "‹" : "⋯"
                        color: Theme.accent
                        font.pixelSize: 12
                    }

                    MouseArea {
                        id: moreMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.actionsExpanded = !root.actionsExpanded
                    }
                }

                Rectangle {
                    visible: root.hasReply
                    radius: 6
                    color: replyMouse.containsMouse ? Theme.hover : "transparent"
                    implicitWidth: replyLabel.implicitWidth + 14
                    implicitHeight: 22

                    Text {
                        id: replyLabel
                        anchors.centerIn: parent
                        text: "Responder"
                        color: Theme.sky
                        font.pixelSize: 11
                    }

                    MouseArea {
                        id: replyMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.replyOpen = true
                            root.replyRequested()
                        }
                    }
                }
            }
        }
    }

    // Barra de urgencia (solo critical)
    Rectangle {
        visible: root.urgent
        anchors {
            left: parent.left
            top: parent.top
            bottom: parent.bottom
            topMargin: 10
            bottomMargin: 10
        }
        width: 3
        radius: 1
        color: Theme.error
    }

    // Cerrar (24px de área, no 16px)
    Rectangle {
        id: closeBtn
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 8
        width: 24
        height: 24
        radius: 6
        color: closeMouse.containsMouse ? Theme.hover : "transparent"

        Text {
            anchors.centerIn: parent
            text: "✕"
            color: closeMouse.containsMouse ? Theme.text : Theme.muted3
            font.pixelSize: 11
        }

        MouseArea {
            id: closeMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.close("dismiss")
        }
    }
}
