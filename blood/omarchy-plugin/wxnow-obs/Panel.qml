import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// wxnow observing-console panel. Station-honest by construction: every
// source is listed side by side with its age, disagreements are shown as a
// conflict line, nothing is averaged. There is intentionally NO forecast
// row — compare stock omarchy.weather, which shows 4 days.
Panel {
  id: root
  moduleName: "wxnow.obs"
  ipcTarget: "wxnow.obs"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  property var snap: null
  property string error: ""
  readonly property string label: Model.pillLabel(snap)
  readonly property var current: Model.primary(snap)
  readonly property string conflicts: Model.conflictLine(snap)
  readonly property int refreshMinutes: Math.max(1, parseInt(setting("refreshMinutes", 2), 10) || 2)
  readonly property string query: setting("location", "")

  function setting(name, fallback) {
    var v = root.settings ? root.settings[name] : undefined
    return (v === undefined || v === null) ? fallback : v
  }

  function open() { root.controller.show(); refresh() }
  function openFromHotkey() { root.controller.show(); refresh() }
  function close() { root.controller.hide() }
  function toggle() { if (root.opened) root.close(); else root.openFromHotkey() }
  function refresh() { if (!fetchProc.running) fetchProc.running = true }

  function wxnowBin() {
    var home = Quickshell.env("HOME")
    return home + "/.local/bin/wxnow"
  }

  Process {
    id: fetchProc
    command: [root.wxnowBin(), "--json"].concat(root.query !== "" ? [root.query] : [])
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) { root.error = "empty response"; return }
        try {
          root.snap = JSON.parse(raw)
          root.error = ""
        } catch (e) { root.error = "parse failed" }
      }
    }
    onExited: function(code) { if (code !== 0 && !root.snap) root.error = "wxnow exited " + code }
  }

  Timer {
    id: refreshTimer
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.openFromHotkey() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(body.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()

      Column {
        id: body
        width: parent.width
        spacing: Style.space(12)

        Row {
          spacing: Style.space(12)
          Text {
            textFormat: Text.PlainText
            text: root.current ? Model.tempShort(root.current.temperature_c) : "—"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: 48
            font.bold: true
          }
          Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            Text {
              textFormat: Text.PlainText
              text: root.snap ? root.snap.pin.name.toUpperCase() : "…"
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
              font.letterSpacing: 1
            }
            Text {
              textFormat: Text.PlainText
              text: root.current ? (root.current.source_label + (root.current.kind === "nowcast" ? " ~model" : "") + Model.ageSuffix(root.current, root.snap)) : ""
              color: Qt.darker(root.bar.foreground, 1.5)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        Text {
          visible: root.conflicts !== ""
          textFormat: Text.PlainText
          text: "disagreement · " + root.conflicts
          color: Color.urgent
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        Repeater {
          model: root.snap ? root.snap.observations : []
          Row {
            required property var modelData
            spacing: Style.space(8)
            width: parent.width
            Text {
              textFormat: Text.PlainText
              text: modelData.source_label + (modelData.kind === "nowcast" ? " ~" : "")
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
              width: Style.space(110)
              elide: Text.ElideRight
            }
            Text {
              textFormat: Text.PlainText
              text: (modelData.temperature_c === null || modelData.temperature_c === undefined) ? "—" : Model.tempShort(modelData.temperature_c)
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
              width: Style.space(64)
            }
            Text {
              textFormat: Text.PlainText
              text: (modelData.station ? modelData.station.id + " " : "") + Model.ageSuffix(modelData, root.snap) + (modelData.stale ? " stale" : "")
              color: Qt.darker(root.bar.foreground, 1.5)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }
        }

        Repeater {
          model: root.snap ? root.snap.alerts : []
          Text {
            required property var modelData
            textFormat: Text.PlainText
            text: "▲ " + modelData.event
            color: Color.urgent
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.body
          }
        }

        Text {
          visible: root.error !== ""
          textFormat: Text.PlainText
          text: root.error
          color: Color.urgent
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.italic: true
        }

        // Every color above is root.bar.foreground / Color.urgent and every
        // size is Style.font.* / Style.space() — the widget re-skins itself
        // on `omarchy theme set` with no code changes.
      }
    }
  }
}
