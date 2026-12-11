// qmllint disable uncreatable-type
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import "../Components/notification-model.js" as NotifModel

// NotificationStack — pila de toasts por pantalla (máx. 3). Dueña de la ventana,
// del modelo de tarjetas y del ciclo de vida (expire/dismiss/acción/reply).
// La presentación vive en NotificationCard.qml.
PanelWindow {
    id: root

    // Contrato con shell.qml
    property var    targetScreen: null   // ShellScreen al que pertenece esta pila
    property string position:     "top-right"
    property int    dismissMs:    4000
    property int    marginTop:    44
    property int    marginRight:  14
    property int    cardWidth:    400
    property int    maxCards:     3
    property int    cardGap:      8

    readonly property bool _right:  position.endsWith("right")
    readonly property bool _bottom: position.startsWith("bottom")
    readonly property real _slideFrom: _right ? 40 : -40

    color: "transparent"
    implicitWidth: root.cardWidth
    implicitHeight: root.screen ? root.screen.height : 900

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: root._replyingKey !== ""
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    anchors {
        top:    !root._bottom
        bottom: root._bottom
        right:  root._right
        left:   !root._right
    }
    // qmllint disable unqualified unresolved-type
    margins {
        top:    root._bottom ? 0 : root.marginTop
        bottom: root._bottom ? root.marginTop : 0
        right:  root._right ? root.marginRight : 0
        left:   root._right ? 0 : root.marginRight
    }
    // qmllint enable unqualified unresolved-type

    // Solo las tarjetas reciben input; el resto de la ventana deja pasar clicks.
    Region { id: clickRegion; item: column }
    mask: clickRegion

    // Entrada de la notificación más reciente
    ListModel { id: cards }
    readonly property int cardCount: cards.count

    property var    _data: ({})          // key -> { actions, notification, deadline, resident }
    property var    _pending: []         // [{ key, deadline }] expiraciones de tarjetas desalojadas
    property string _replyingKey: ""

    Column {
        id: column
        width: root.cardWidth
        spacing: root.cardGap

        Repeater {
            model: cards

            delegate: Item {
                id: delegateRoot
                required property var model

                width: column.width
                implicitHeight: card.implicitHeight

                NotificationCard {
                    id: card
                    width: parent.width
                    slideFrom: root._slideFrom
                    title: delegateRoot.model.title
                    body: delegateRoot.model.body
                    icon: delegateRoot.model.icon
                    appName: delegateRoot.model.appName
                    appIcon: delegateRoot.model.appIcon
                    urgent: delegateRoot.model.urgent
                    count: delegateRoot.model.notifCount
                    timeLabel: delegateRoot.model.timeLabel
                    renewal: delegateRoot.model.renewal
                    timeoutMs: delegateRoot.model.timeoutMs
                    hasReply: delegateRoot.model.hasReply
                    replyPlaceholder: delegateRoot.model.replyPlaceholder
                    resident: delegateRoot.model.resident
                    actions: root._data[delegateRoot.model.key]
                        ? (root._data[delegateRoot.model.key].actions ?? [])
                        : []
                    notification: root._data[delegateRoot.model.key]
                        ? root._data[delegateRoot.model.key].notification
                        : null

                    onClosed: function(reason) { root._onClosed(delegateRoot.model.key, reason) }
                    onReplyRequested: root._replyingKey = delegateRoot.model.key
                    onReplyClosed: {
                        if (root._replyingKey === delegateRoot.model.key) root._replyingKey = ""
                    }
                }
            }
        }
    }

    // ── API ───────────────────────────────────────────────────────────────
    // Notificación real del daemon (shell.qml la recibe del NotificationServer).
    function present(notification) {
        if (!notification) return
        const app = notification.appName ?? ""
        const title = notification.summary ?? ""
        const body = NotifModel.normalizeBody(notification.body)
        const urgent = notification.urgency === NotificationUrgency.Critical

        root._insert({
            key: app + "\u0001" + title + "\u0001" + body,
            title: title,
            body: body,
            icon: root._iconFor(notification),
            appName: app,
            appIcon: notification.appIcon ?? "",
            urgent: urgent,
            timeoutMs: NotifModel.timeoutMs(notification.expireTimeout, root.dismissMs),
            hasReply: notification.hasInlineReply === true,
            replyPlaceholder: notification.inlineReplyPlaceholder ?? "",
            resident: notification.resident === true,
            actions: notification.actions ?? [],
            notification: notification
        })
    }

    // Toast generado por el shell (batería, etc.): sin Notification* detrás.
    function presentInternal(title, body, icon, urgent) {
        const isUrgent = urgent === true
        const text = NotifModel.normalizeBody(body)
        root._insert({
            key: "\u0002internal\u0001" + title + "\u0001" + text,
            title: title,
            body: text,
            icon: icon ?? "",
            appName: "",
            appIcon: "",
            urgent: isUrgent,
            timeoutMs: NotifModel.timeoutMs(0, root.dismissMs),
            hasReply: false,
            replyPlaceholder: "",
            resident: false,
            actions: [],
            notification: null
        })
    }

    function dismissAll() {
        for (var i = cards.count - 1; i >= 0; i--) {
            const key = cards.get(i).key
            const d = root._data[key]
            if (d && d.notification) {
                try { d.notification.dismiss() } catch (e) {}
            }
            delete root._data[key]
        }
        cards.clear()
        root._pending = []
        sweeper.stop()
        root._replyingKey = ""
    }

    function _insert(spec) {
        const now = Date.now()
        const existing = root._rowOf(spec.key)

        // Duplicado visible: cuenta y refresca el timer, sin pasar el tope duro.
        if (existing !== -1) {
            cards.setProperty(existing, "notifCount", (cards.get(existing).notifCount ?? 1) + 1)
            cards.setProperty(existing, "timeLabel", Qt.formatDateTime(new Date(now), "HH:mm"))
            cards.setProperty(existing, "renewal", (cards.get(existing).renewal ?? 0) + 1)
            const d = root._data[spec.key]
            if (d) d.deadline = NotifModel.renewDeadline(now, spec.timeoutMs, d.hardDeadline)
            if (existing !== 0) root._moveToTop(existing, spec.key)
            return
        }

        root._data[spec.key] = {
            actions: spec.actions,
            notification: spec.notification,
            hardDeadline: now + NotifModel.HARD_MAX_MS,
            deadline: NotifModel.firstDeadline(now, spec.timeoutMs, NotifModel.HARD_MAX_MS),
            resident: spec.resident
        }

        cards.insert(0, {
            key: spec.key,
            title: spec.title,
            body: spec.body,
            icon: spec.icon,
            appName: spec.appName,
            appIcon: spec.appIcon,
            urgent: spec.urgent,
            notifCount: 1,
            timeLabel: Qt.formatDateTime(new Date(now), "HH:mm"),
            renewal: 0,
            timeoutMs: spec.timeoutMs,
            hasReply: spec.hasReply,
            replyPlaceholder: spec.replyPlaceholder,
            resident: spec.resident
        })

        while (cards.count > root.maxCards) root._evict(cards.count - 1)
    }

    function _iconFor(notification) {
        const image = notification.image ?? ""
        if (image !== "") return image
        return notification.appIcon ?? ""
    }

    function _rowOf(key) {
        for (var i = 0; i < cards.count; i++) {
            if (cards.get(i).key === key) return i
        }
        return -1
    }

    function _moveToTop(row, key) {
        const rowData = {}
        const item = cards.get(row)
        for (const role of ["key", "title", "body", "icon", "appName", "appIcon", "urgent",
                            "notifCount", "timeLabel", "renewal", "timeoutMs", "hasReply",
                            "replyPlaceholder", "resident"]) {
            rowData[role] = item[role]
        }
        cards.remove(row)
        cards.insert(0, rowData)
    }

    function _evict(row) {
        const key = cards.get(row).key
        const d = root._data[key]
        if (d) {
            // Fuera de la pantalla la tarjeta no existe: el stack respeta el
            // timeout de la app para no dejar la notificación viva para siempre.
            if (!d.resident && d.deadline > 0) {
                root._pending.push({ key: key, deadline: d.deadline })
                if (!sweeper.running) sweeper.start()
            } else {
                delete root._data[key]
            }
        }
        cards.remove(row)
    }

    function _onClosed(key, reason) {
        const row = root._rowOf(key)
        if (row === -1) return
        cards.remove(row)

        const d = root._data[key]
        if (d) {
            try {
                if (!d.notification) { /* toast interno: nada que cerrar */ }
                // Resident: la app pidió que sobreviva en el servidor; solo se cierra el toast.
                else if (reason === "expire" && !d.resident) d.notification.expire()
                else if (reason === "dismiss") d.notification.dismiss()
                // "action" y "reply": invoke()/sendInlineReply() ya la resolvieron.
            } catch (e) {
                console.log("[notif] close failed: " + e)
            }
            delete root._data[key]
        }
        if (root._replyingKey === key) root._replyingKey = ""
    }

    // Expira tarjetas desalojadas (ya no tienen delegate propio).
    Timer {
        id: sweeper
        interval: 500
        repeat: true
        running: false

        onTriggered: {
            const now = Date.now()
            const keep = []
            for (var i = 0; i < root._pending.length; i++) {
                const p = root._pending[i]
                if (now < p.deadline) { keep.push(p); continue }
                const d = root._data[p.key]
                if (d) {
                    try { if (d.notification) d.notification.expire() } catch (e) {}
                    delete root._data[p.key]
                }
            }
            root._pending = keep
            if (keep.length === 0) sweeper.stop()
        }
    }
}
