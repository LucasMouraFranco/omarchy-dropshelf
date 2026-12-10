import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "Store.js" as Store

// The bar end of the shelf: an inbox icon with the number of files on it.
//   left-click   the settings menu: shake on/off, sensitivity with a live
//                tryout, and how the shelf behaves
//   right-click  open or close the shelf under the icon
//   drop         files dropped on the icon are shelved without opening it
// The shelf itself belongs to Service.qml.
Panel {
  id: root

  moduleName: "lucasmourafranco.dropshelf"
  // The service owns the lucasmourafranco.dropshelf IPC target.
  ipcTarget: ""
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Util.alpha(foreground, 0.6)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool shakeToOpen: setting("shakeToOpen", true)
  // Older configs carry Low/Medium/High; read them until a number is saved.
  readonly property int shakeStrength: {
    var value = Number(setting("shakeStrength", NaN))
    if (isFinite(value)) return Math.max(1, Math.min(10, Math.round(value)))
    var legacy = { "Low": 3, "Medium": 5, "High": 8 }[String(setting("sensitivity", ""))]
    return legacy || 4
  }
  readonly property bool ignoreFullscreen: setting("ignoreFullscreen", true)
  readonly property bool onlyWhileDragging: setting("onlyWhileDragging", false)
  readonly property int autoHideSeconds: setting("autoHideSeconds", 4)
  readonly property bool removeAfterDragOut: setting("removeAfterDragOut", true)
  readonly property bool clearOnClose: setting("clearOnClose", true)
  readonly property bool keepOriginals: setting("keepOriginals", false)
  readonly property bool saveNextToOriginals: setting("saveNextToOriginals", false)
  readonly property bool showCount: setting("showCount", true)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ------------------------------------------------------------ the service
  property var store: null
  readonly property int count: store ? store.count : 0
  // Keeps the icon showing in an Indicator Group, which hides it otherwise.
  readonly property bool active: count > 0

  function bindStore() {
    if (!store) {
      var host = bar && bar.shell ? bar.shell : null
      var s = host && typeof host.serviceFor === "function" ? host.serviceFor("lucasmourafranco.dropshelf") : null
      if (!s) s = Store.get()
      if (!s) return
      store = s
    }
    pushSettings()
  }

  function pushSettings() {
    if (!store) return
    store.shakeToOpen = shakeToOpen
    store.shakeStrength = shakeStrength
    store.ignoreFullscreen = ignoreFullscreen
    store.onlyWhileDragging = onlyWhileDragging
    store.autoHideSeconds = autoHideSeconds
    store.removeAfterDragOut = removeAfterDragOut
    store.clearOnClose = clearOnClose
    store.keepOriginals = keepOriginals
    store.saveNextToOriginals = saveNextToOriginals
  }

  onBarChanged: bindStore()
  onShakeToOpenChanged: pushSettings()
  onShakeStrengthChanged: pushSettings()
  onIgnoreFullscreenChanged: pushSettings()
  onOnlyWhileDraggingChanged: pushSettings()
  onAutoHideSecondsChanged: pushSettings()
  onRemoveAfterDragOutChanged: pushSettings()
  onClearOnCloseChanged: pushSettings()
  onKeepOriginalsChanged: pushSettings()
  onSaveNextToOriginalsChanged: pushSettings()

  Timer {
    interval: 200
    running: root.store === null
    repeat: true
    onTriggered: root.bindStore()
  }

  // Saved to this widget's entry in shell.json, the way the clock saves its
  // format: applied here at once, and echoed back by the bar as the same value.
  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]
    delete entry.sensitivity
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  // Open the shelf on the side of the icon facing into the screen. The bar
  // window spans its whole screen, so window coordinates are screen-local.
  function toggleShelf() {
    if (!store) return
    var window = button.QsWindow.window
    if (!window || !window.screen) return
    var position = bar ? bar.position : "top"
    var gap = Style.gapsOut * 2
    var p
    var side
    if (position === "bottom") {
      p = button.mapToItem(null, button.width / 2, 0)
      p = Qt.point(p.x, p.y - gap)
      side = "above"
    } else if (position === "left") {
      p = button.mapToItem(null, button.width, button.height / 2)
      p = Qt.point(p.x + gap, p.y)
      side = "right"
    } else if (position === "right") {
      p = button.mapToItem(null, 0, button.height / 2)
      p = Qt.point(p.x - gap, p.y)
      side = "left"
    } else {
      p = button.mapToItem(null, button.width / 2, button.height)
      p = Qt.point(p.x, p.y + gap)
      side = "below"
    }
    store.toggleAt(window.screen, p.x, p.y, side)
  }

  // ------------------------------------------------------ shake settings card
  property bool settingsOpen: false
  // Shakes caught while the card is open, to show the setting working.
  property int caught: 0
  property bool justCaught: false

  onSettingsOpenChanged: {
    caught = 0
    if (store) store.tuning = settingsOpen
  }

  Connections {
    target: root.store
    function onShakeDetected() {
      if (!root.settingsOpen) return
      root.caught += 1
      root.justCaught = true
      caughtFlash.restart()
    }
  }

  Timer {
    id: caughtFlash
    interval: 900
    onTriggered: root.justCaught = false
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelText: root.showCount && root.count > 0 ? Commons.I18n.formatNumber(root.count) : ""
    active: (root.store && root.store.shelfShown) || iconDrop.containsDrag || root.settingsOpen
    tooltipText: root.settingsOpen ? ""
      : root.count > 0 ? strings.tn("bar.tooltipCount", root.count).arg(Commons.I18n.formatNumber(root.count))
      : strings.t("bar.tooltip")
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) {
        root.settingsOpen = !root.settingsOpen
      } else if (buttonCode === Qt.RightButton) {
        root.settingsOpen = false
        root.toggleShelf()
      }
    }
  }

  // Dropping on the icon shelves the files without opening the shelf.
  DropArea {
    id: iconDrop
    anchors.fill: parent
    onEntered: function(drag) { drag.accept(Qt.CopyAction) }
    onDropped: function(event) { if (root.store) root.store.acceptDrop(event) }
  }

  // What the card and the bar close when you click away or open another popup.
  QtObject {
    id: settingsOwner
    function close() { root.settingsOpen = false }
    function closeForPopoutSwitch() { root.settingsOpen = false }
  }

  PopupCard {
    id: settingsCard
    anchorItem: button
    owner: settingsOwner
    bar: root.bar
    open: root.settingsOpen
    contentWidth: settingsCard.fittedContentWidth(Style.space(300))
    contentHeight: settingsCard.fittedContentHeight(settingsColumn.implicitHeight)

    Column {
      id: settingsColumn
      anchors.fill: parent
      spacing: Style.space(10)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: strings.t("settings.title")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.weight: Font.DemiBold
        elide: Text.ElideRight
      }

      // ----------------------------------------------------------- shake
      ToggleRow {
        text: strings.t("settings.shakeToOpen")
        strong: true
        checked: root.shakeToOpen
        onToggled: root.persistSettings({ shakeToOpen: !root.shakeToOpen })
      }

      Column {
        width: parent.width
        spacing: Style.space(10)
        visible: root.shakeToOpen

        Column {
          width: parent.width
          spacing: Style.space(6)

          ValueLabel {
            text: strings.t("settings.sensitivity")
            value: Commons.I18n.formatNumber(Math.round(strengthSlider.liveValue)) + " / " + Commons.I18n.formatNumber(10)
          }

          PanelSlider {
            id: strengthSlider
            width: parent.width
            bar: root.bar
            minimum: 1
            maximum: 10
            step: 1
            integer: true
            tickCount: 10
            value: root.shakeStrength
            onReleased: function(value) {
              var next = Math.max(1, Math.min(10, Math.round(value)))
              if (next !== root.shakeStrength) root.persistSettings({ shakeStrength: next })
            }
          }

          Item {
            width: parent.width
            height: hardLabel.implicitHeight

            Text {
              id: hardLabel
              anchors.left: parent.left
              textFormat: Text.PlainText
              text: strings.t("settings.harder")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            Text {
              anchors.right: parent.right
              textFormat: Text.PlainText
              text: strings.t("settings.easier")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        // Try it: while this menu is open a shake is only counted here, so
        // you can find the setting that catches yours and nothing else.
        Rectangle {
          width: parent.width
          height: tryText.implicitHeight + Style.space(14)
          radius: Style.cornerRadius
          color: root.justCaught ? Util.alpha(Commons.Color.accent, 0.22) : Util.alpha(root.foreground, 0.05)
          border.width: Math.max(1, Style.space(1))
          border.color: root.justCaught ? Commons.Color.accent : Util.alpha(root.foreground, 0.18)
          Behavior on color { ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

          Text {
            id: tryText
            anchors.centerIn: parent
            width: parent.width - Style.space(16)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.caught === 0 ? strings.t("settings.tryIt")
              : strings.tn("settings.caught", root.caught).arg(Commons.I18n.formatNumber(root.caught))
            color: root.justCaught ? Commons.Color.accent : root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        ToggleRow {
          text: strings.t("settings.onlyWhileDragging")
          checked: root.onlyWhileDragging
          onToggled: root.persistSettings({ onlyWhileDragging: !root.onlyWhileDragging })
        }

        ToggleRow {
          text: strings.t("settings.ignoreFullscreen")
          checked: root.ignoreFullscreen
          onToggled: root.persistSettings({ ignoreFullscreen: !root.ignoreFullscreen })
        }
      }

      PanelSeparator { width: parent.width; foreground: root.foreground }

      // ----------------------------------------------------------- shelf
      Column {
        width: parent.width
        spacing: Style.space(6)

        ValueLabel {
          text: strings.t("settings.autoHide")
          value: strings.t("settings.seconds").arg(Commons.I18n.formatNumber(Math.round(hideSlider.liveValue)))
        }

        PanelSlider {
          id: hideSlider
          width: parent.width
          bar: root.bar
          minimum: 2
          maximum: 30
          step: 1
          integer: true
          value: root.autoHideSeconds
          onReleased: function(value) {
            var next = Math.max(2, Math.min(30, Math.round(value)))
            if (next !== root.autoHideSeconds) root.persistSettings({ autoHideSeconds: next })
          }
        }
      }

      ToggleRow {
        text: strings.t("settings.removeAfterDragOut")
        checked: root.removeAfterDragOut
        onToggled: root.persistSettings({ removeAfterDragOut: !root.removeAfterDragOut })
      }

      ToggleRow {
        text: strings.t("settings.clearOnClose")
        checked: root.clearOnClose
        onToggled: root.persistSettings({ clearOnClose: !root.clearOnClose })
      }

      ToggleRow {
        text: strings.t("settings.keepOriginals")
        checked: root.keepOriginals
        onToggled: root.persistSettings({ keepOriginals: !root.keepOriginals })
      }

      ToggleRow {
        text: strings.t("settings.saveNextToOriginals")
        checked: root.saveNextToOriginals
        onToggled: root.persistSettings({ saveNextToOriginals: !root.saveNextToOriginals })
      }

      ToggleRow {
        text: strings.t("settings.showCount")
        checked: root.showCount
        onToggled: root.persistSettings({ showCount: !root.showCount })
      }

      PanelSeparator { width: parent.width; foreground: root.foreground }

      Button {
        width: parent.width
        bordered: true
        iconText: ""
        text: root.count > 0
          ? strings.tn("settings.openShelfCount", root.count).arg(Commons.I18n.formatNumber(root.count))
          : strings.t("settings.openShelf")
        foreground: root.foreground
        fontFamily: root.fontFamily
        onClicked: {
          root.settingsOpen = false
          root.toggleShelf()
        }
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: strings.t("settings.rightClickHint")
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }

  // A label with a switch on its trailing edge.
  component ToggleRow: Item {
    id: row
    property string text: ""
    property bool checked: false
    property bool strong: false
    signal toggled()

    width: parent ? parent.width : 0
    height: Math.max(rowLabel.implicitHeight, rowSwitch.implicitHeight)

    Text {
      id: rowLabel
      anchors.left: parent.left
      anchors.right: rowSwitch.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.text
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: row.strong ? Style.font.body : Style.font.bodySmall
      font.weight: row.strong ? Font.DemiBold : Font.Normal
      wrapMode: Text.WordWrap
    }

    ToggleSwitch {
      id: rowSwitch
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: row.checked
      cursorRing: false
      foreground: root.foreground
      onToggled: row.toggled()
    }
  }

  // A setting's name with its current value on the trailing edge.
  component ValueLabel: Item {
    id: valueLabel
    property string text: ""
    property string value: ""

    width: parent ? parent.width : 0
    height: nameText.implicitHeight

    Text {
      id: nameText
      anchors.left: parent.left
      anchors.right: valueText.left
      anchors.rightMargin: Style.space(8)
      textFormat: Text.PlainText
      text: valueLabel.text
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      id: valueText
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: valueLabel.value
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
