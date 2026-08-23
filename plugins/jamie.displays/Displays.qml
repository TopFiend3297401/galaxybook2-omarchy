import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

// Fn+F4 -- the screen/projector keycap.
//
// F4 emits KEY_SWITCHVIDEOMODE (evdev 227), which carries the XF86Display
// keysym. It is an ordinary bindable key -- Omarchy simply binds nothing to it,
// which is the whole reason it appeared dead. Bound in ~/.config/hypr/bindings.lua.
//
// State model, read from Omarchy's own toggle flags so this panel and the
// stock menu can never disagree:
//   ~/.local/state/omarchy/toggles/hypr/internal-monitor-mirror.lua   -> mirroring
//   ~/.local/state/omarchy/toggles/hypr/internal-monitor-disable.lua  -> external only
//   neither                                                          -> extended
//
// Everything is applied through the stock omarchy-hyprland-monitor-* commands
// rather than by writing those flags directly: they also handle the refusals
// that matter (no external attached, "can't disable the only active display"),
// and they emit the same notifications the menu route does.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property var monitors: []
  property bool hasExternal: false
  property bool mirroring: false
  property bool internalOff: false
  property int selected: 0

  readonly property color onScrim: "white"
  readonly property color onScrimDim: Qt.rgba(1, 1, 1, 0.55)

  readonly property string mode: internalOff ? "external" : (mirroring ? "mirror" : "extend")

  // Actions are declared as data so the button row, the keyboard handler and
  // the enabled/disabled logic all read from one list rather than three.
  // Glyphs are built from code points rather than pasted literally: these live
  // in Unicode plane 15 (4-byte UTF-8), and a literal paste was silently
  // truncated to the 3-byte U+F050 range on the way into this file, which
  // rendered as stray digits. Keeping the source pure ASCII removes the whole
  // class of problem. All four confirmed present in JetBrainsMono Nerd Font.
  readonly property var actions: [
    { key: "extend",   label: "Extend",        glyph: String.fromCodePoint(0xF0509),
      cmd: ["omarchy-hyprland-monitor-internal-mirror", "off"], needsExternal: true },
    { key: "mirror",   label: "Mirror",        glyph: String.fromCodePoint(0xF0F4B),
      cmd: ["omarchy-hyprland-monitor-internal-mirror", "on"],  needsExternal: true },
    { key: "external", label: "External only", glyph: String.fromCodePoint(0xF0379),
      cmd: ["omarchy-hyprland-monitor-internal", "off"],        needsExternal: true },
    { key: "laptop",   label: "Laptop only",   glyph: String.fromCodePoint(0xF0322),
      cmd: ["omarchy-hyprland-monitor-internal", "on"],         needsExternal: false }
  ]

  function refresh() {
    probe.running = true
  }

  function open(payloadJson) {
    root.selected = 0
    root.refresh()
    root.opened = true
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  function close() { root.opened = false }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide("jamie.displays")
    else root.close()
  }

  function apply(action) {
    if (!action) return
    if (action.needsExternal && !root.hasExternal) return
    Quickshell.execDetached(action.cmd)
    root.dismiss()
  }

  // One process, one JSON blob: monitors, whether an external is physically
  // attached (a DRM connector check, so it sees displays Hyprland has not
  // configured), and the two toggle flags.
  Process {
    id: probe
    command: ["bash", "-c",
      'printf \'{"monitors":%s,"external":%s,"mirror":%s,"internalOff":%s}\' ' +
      '"$(hyprctl monitors all -j)" ' +
      '"$(omarchy-hw-external-monitors && echo true || echo false)" ' +
      '"$([ -f "$HOME/.local/state/omarchy/toggles/hypr/internal-monitor-mirror.lua" ] && echo true || echo false)" ' +
      '"$([ -f "$HOME/.local/state/omarchy/toggles/hypr/internal-monitor-disable.lua" ] && echo true || echo false)"']
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root.monitors = d.monitors || []
          root.hasExternal = d.external === true
          root.mirroring = d.mirror === true
          root.internalOff = d.internalOff === true
        } catch (e) {}
      }
    }
  }

  PanelWindow {
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "jamie-displays"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.86)
      MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.onEscapePressed: root.dismiss()
      Keys.onReturnPressed: root.apply(root.actions[root.selected])
      Keys.onEnterPressed: root.apply(root.actions[root.selected])
      Keys.onLeftPressed:  root.selected = Math.max(0, root.selected - 1)
      Keys.onRightPressed: root.selected = Math.min(root.actions.length - 1, root.selected + 1)

      ColumnLayout {
        anchors.centerIn: parent
        spacing: Style.space(30)

        // ---- title ------------------------------------------------------
        ColumnLayout {
          Layout.alignment: Qt.AlignHCenter
          spacing: Style.space(6)
          Text {
            Layout.alignment: Qt.AlignHCenter
            text: "DISPLAYS"
            color: root.onScrimDim
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 4
          }
          Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.hasExternal
              ? (root.mode === "mirror" ? "mirrored"
                 : root.mode === "external" ? "external only" : "extended")
              : "no external display connected"
            color: Qt.rgba(1, 1, 1, 0.3)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        // ---- the outputs -------------------------------------------------
        RowLayout {
          Layout.alignment: Qt.AlignHCenter
          spacing: Style.space(22)

          Repeater {
            model: root.monitors
            delegate: ColumnLayout {
              required property var modelData
              readonly property bool internal: /^(eDP|LVDS|DSI)-/.test(modelData.name || "")
              readonly property bool off: modelData.disabled === true
              spacing: Style.space(8)

              Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: Style.space(190)
                height: Style.space(112)
                radius: Style.space(8)
                color: off ? Qt.rgba(1, 1, 1, 0.03) : Qt.rgba(1, 1, 1, 0.07)
                border.width: 1
                border.color: off ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.3)

                ColumnLayout {
                  anchors.centerIn: parent
                  spacing: Style.space(3)
                  Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: modelData.name || "?"
                    color: off ? Qt.rgba(1, 1, 1, 0.35) : root.onScrim
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }
                  Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: off ? "disabled"
                      : (modelData.width || 0) + "×" + (modelData.height || 0)
                        + "  " + Math.round(modelData.refreshRate || 0) + "Hz"
                    color: Qt.rgba(1, 1, 1, 0.4)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }
              }
              Text {
                Layout.alignment: Qt.AlignHCenter
                text: internal ? "internal" : "external"
                color: Qt.rgba(1, 1, 1, 0.32)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }

          // Placeholder so the panel still reads as a *switcher* with nothing
          // plugged in, rather than looking like it failed to find anything.
          ColumnLayout {
            visible: !root.hasExternal
            spacing: Style.space(8)
            Rectangle {
              Layout.alignment: Qt.AlignHCenter
              width: Style.space(190)
              height: Style.space(112)
              radius: Style.space(8)
              color: "transparent"
              border.width: 1
              border.color: Qt.rgba(1, 1, 1, 0.10)
              Text {
                anchors.centerIn: parent
                text: "nothing\nconnected"
                horizontalAlignment: Text.AlignHCenter
                color: Qt.rgba(1, 1, 1, 0.22)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
            Text {
              Layout.alignment: Qt.AlignHCenter
              text: "external"
              color: Qt.rgba(1, 1, 1, 0.18)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }

        // ---- actions -------------------------------------------------------
        RowLayout {
          Layout.alignment: Qt.AlignHCenter
          spacing: Style.space(12)

          Repeater {
            model: root.actions
            delegate: Rectangle {
              required property var modelData
              required property int index

              readonly property bool usable: !modelData.needsExternal || root.hasExternal
              readonly property bool current: root.mode === modelData.key
                || (modelData.key === "laptop" && !root.hasExternal && root.mode === "extend")
              readonly property bool active: index === root.selected && usable

              implicitWidth: label.implicitWidth + Style.space(34)
              implicitHeight: Style.space(40)
              radius: Style.space(8)
              opacity: usable ? 1 : 0.3
              color: active ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.05)
              border.width: current ? 2 : 1
              border.color: current ? Color.accent
                : (active ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(1, 1, 1, 0.12))
              Behavior on color { ColorAnimation { duration: 110 } }

              Row {
                id: label
                anchors.centerIn: parent
                spacing: Style.space(8)
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: modelData.glyph
                  color: current ? Color.accent : root.onScrimDim
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: modelData.label
                  color: root.onScrim
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                onEntered: if (usable) root.selected = index
                onClicked: root.apply(modelData)
              }
            }
          }
        }

        Text {
          Layout.alignment: Qt.AlignHCenter
          Layout.topMargin: Style.space(4)
          text: "← → choose  ·  enter apply  ·  esc close"
          color: Qt.rgba(1, 1, 1, 0.24)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      opacity: root.opened ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    }
  }
}
