import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "ShelfModel.js" as ShelfModel

// The floating shelf, after Dropover's: a small card with a grab handle on
// top, the dropped files piled into one stack you drag out as a whole, and a
// label under the pile that opens it up into a grid of single files.
//
// The window covers its whole screen but only the card takes input (see
// `mask`), so clicks everywhere else fall through. The card moves inside it;
// moving a small layer surface by its margins instead would jitter, because
// the pointer is reported relative to wherever the compositor last put it.
PanelWindow {
  id: win

  property var service: null
  readonly property var strings: service ? service.strings : null
  readonly property bool shown: !!service && service.shelfShown
  readonly property int count: service ? service.count : 0
  readonly property bool expandedView: !!service && service.expanded && count > 1
  // The Convert view replaces the stack or grid while it is open.
  readonly property bool convertOpen: !!service && service.convertOpen
  // False only on a machine the converter is not built for.
  readonly property bool canConvert: !!service && service.converter.available

  readonly property color foreground: Commons.Color.popups.text
  readonly property color dim: Util.alpha(foreground, 0.6)
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: Style.font.family

  readonly property int padding: Style.spacing.popupPadding
  readonly property int columns: 4
  readonly property int tileSize: Style.space(76)
  readonly property int maxRows: 3
  readonly property int stackSize: Style.space(96)
  readonly property int compactWidth: Style.space(150)
  readonly property int contentWidth: expandedView || convertOpen ? columns * tileSize : compactWidth
  readonly property int edgeMargin: Style.gapsOut * 2
  readonly property int cursorGap: Style.space(28)

  // Every path on the shelf that is still there to be dragged.
  readonly property var draggablePaths: !service ? [] : service.items
    .map(function(item) { return item.path })
    .filter(function(path) {
      var m = service.meta[path]
      return !m || m.exists !== false
    })

  // ------------------------------------------------------------ selection
  // Finder's: click, Ctrl-click, Shift-click (rules in ShelfModel.selectClick).
  property var selected: ({})
  property string anchorPath: ""
  readonly property var allPaths: service ? service.items.map(function(item) { return item.path }) : []
  readonly property var selectedPaths: ShelfModel.selectedIn(allPaths, selected)
  readonly property int selectedCount: selectedPaths.length

  // ------------------------------------------------------------ sizes
  // "72 KB", in the language's number format (Preview's strings).
  function sizeText(bytes) {
    if (!strings) return ""
    var p = ShelfModel.sizeParts(bytes)
    return strings.t("preview.size." + p.unit).arg(Commons.I18n.formatNumber(p.value, p.decimals))
  }

  // Under the stack: the whole shelf, or the selection in the grid.
  readonly property var shelfSize: ShelfModel.totalSize(expandedView && selectedCount > 0 ? selectedPaths : allPaths,
    service ? service.meta : null)

  function clearSelection() {
    selected = ({})
    anchorPath = ""
  }

  function clickTile(index, ctrl, shift) {
    var r = ShelfModel.selectClick(allPaths, selected, anchorPath, index, ctrl, shift)
    selected = r.selected
    anchorPath = r.anchor
    keys.forceActiveFocus()
    if (service) service.noteInteraction()
    // Quick Look follows what you click.
    if (previewing && selectedCount > 0) openPreview()
  }

  // Arrow keys in the grid move a single selection, as in Finder.
  function moveSelection(direction) {
    var from = anchorPath ? allPaths.indexOf(anchorPath) : -1
    var to = ShelfModel.stepIndex(from, allPaths.length, columns, direction)
    if (to < 0) return
    var only = {}
    only[allPaths[to]] = true
    selected = only
    anchorPath = allPaths[to]
    grid.positionViewAtIndex(to, GridView.Contain)
    if (service) service.noteInteraction()
  }

  // ------------------------------------------------------------ preview
  // Space, as Quick Look: see ShelfModel.previewList for what it shows.
  property var previewPaths: []
  property int previewIndex: -1
  // Stepping through the whole shelf moves the selection along with it.
  property bool previewFollows: false
  readonly property bool previewing: shown && previewIndex >= 0 && previewIndex < previewPaths.length
  readonly property string previewPath: previewing ? previewPaths[previewIndex] : ""

  function openPreview() {
    var r = ShelfModel.previewList(allPaths, selected, anchorPath)
    if (r.paths.length === 0 || r.index < 0) return
    previewPaths = r.paths
    previewIndex = r.index
    previewFollows = r.follow
    if (service) service.noteInteraction()
  }

  function closePreview() {
    previewIndex = -1
    previewPaths = []
  }

  function stepPreview(direction) {
    if (!previewing) return
    if (previewFollows && expandedView) {
      // Walk the grid itself, and show whatever gets selected.
      anchorPath = previewPath
      moveSelection(direction)
      previewPaths = allPaths.slice()
      previewIndex = allPaths.indexOf(anchorPath)
      return
    }
    var delta = direction === "left" || direction === "up" ? -1 : 1
    previewIndex = Math.max(0, Math.min(previewPaths.length - 1, previewIndex + delta))
    if (previewFollows && selectedCount === 1) {
      var only = {}
      only[previewPath] = true
      selected = only
      anchorPath = previewPath
    }
  }

  // Files that leave the shelf leave the preview; a new one dropped on while
  // stepping through everything joins it.
  onAllPathsChanged: {
    if (previewPaths.length === 0) return
    var r = ShelfModel.prunePreview(previewPaths, previewIndex, allPaths)
    if (r.index < 0) {
      closePreview()
      return
    }
    var current = r.paths[r.index]
    previewPaths = previewFollows ? allPaths.slice() : r.paths
    previewIndex = previewPaths.indexOf(current)
  }

  Binding {
    target: win.service
    property: "previewing"
    value: win.previewing
    when: !!win.service
  }

  // Something is being dragged over the shelf or its Convert target.
  readonly property bool dragIn: drop.containsDrag || quickDrop.containsDrag

  Binding {
    target: win.service
    property: "dragHovering"
    value: win.dragIn
    when: !!win.service
  }

  function arrowName(key) {
    return key === Qt.Key_Left ? "left" : key === Qt.Key_Right ? "right"
      : key === Qt.Key_Up ? "up" : key === Qt.Key_Down ? "down" : ""
  }

  // Finder's keys, once the shelf has been clicked:
  //   Space preview · arrows move (or step the preview) · Page Up/Down,
  //   Home/End page through a PDF · Ctrl+V paste
  //   Ctrl+A select all · Delete/Backspace remove selected
  //   Enter open selected · Escape close the preview, deselect, then hide
  function handleKey(event) {
    if (!service) return
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var arrow = arrowName(event.key)
    // The Convert view: ← → page, Escape goes back (or stops a run).
    if (convertOpen) {
      if (event.key === Qt.Key_Escape) {
        if (service.converter.busy) service.converter.cancel()
        else service.closeConvert()
      } else if (arrow === "left" || arrow === "right") {
        var forward = (arrow === "right") !== Commons.I18n.rightToLeft
        convertPanel.step(forward ? 1 : -1)
      }
      event.accepted = true
      return
    }
    if (previewing) {
      if (event.key === Qt.Key_Space || event.key === Qt.Key_Escape) {
        closePreview()
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        service.openPath(previewPath)
        closePreview()
        event.accepted = true
        return
      }
      if (arrow !== "" && !ctrl) {
        stepPreview(arrow)
        event.accepted = true
        return
      }
      if (preview.pageKey(event.key)) {
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_C && ctrl && preview.copySelection()) {
        event.accepted = true
        return
      }
    }
    if ((event.key === Qt.Key_V && ctrl)
        || (event.key === Qt.Key_Insert && (event.modifiers & Qt.ShiftModifier))) {
      service.paste()
      event.accepted = true
    } else if (event.key === Qt.Key_A && ctrl) {
      if (count > 1) {
        service.setExpanded(true)
        selectEverything()
      }
      event.accepted = true
    } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
      if (selectedCount > 0) removeSelected()
      event.accepted = true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      var open = selectedCount > 0 ? selectedPaths : (count === 1 ? allPaths : [])
      for (var i = 0; i < open.length && i < 10; i++) service.openPath(open[i])
      event.accepted = true
    } else if (event.key === Qt.Key_Space) {
      openPreview()
      event.accepted = true
    } else if (arrow !== "" && expandedView && !ctrl) {
      moveSelection(arrow)
      event.accepted = true
    } else if (event.key === Qt.Key_Escape) {
      if (selectedCount > 0) clearSelection()
      else service.hide()
      event.accepted = true
    }
  }

  function selectEverything() {
    selected = ShelfModel.selectAll(allPaths)
    anchorPath = allPaths.length > 0 ? allPaths[0] : ""
  }

  function removeSelected() {
    var paths = selectedPaths
    clearSelection()
    for (var i = 0; i < paths.length; i++) service.remove(paths[i])
  }

  onExpandedViewChanged: clearSelection()

  // Read from the service, never from this window's own `screen`: Quickshell
  // re-evaluates `visible` when the screen changes, which would loop.
  readonly property var targetScreen: service ? service.shelfScreen : null
  readonly property var spot: !service || !targetScreen ? ({ x: 0, y: 0 })
    : ShelfModel.placement(service.align, service.anchorX, service.anchorY,
        card.width, card.height, targetScreen.width, targetScreen.height, edgeMargin, cursorGap)

  screen: targetScreen
  // Stays mapped through its fade-out, then unmaps.
  property bool mapped: false
  onShownChanged: {
    clearSelection()
    closePreview()
    if (shown) {
      unmap.stop()
      mapped = true
    } else {
      unmap.restart()
    }
  }
  Timer {
    id: unmap
    interval: Style.duration(120) + 40
    onTriggered: win.mapped = false
  }
  visible: !!targetScreen && mapped
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Overlay
  // Never taken when the shelf appears, only when it is clicked, like any
  // window: Wayland tells a window about Ctrl and Shift only while it has the
  // keyboard, and selecting needs them.
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
  WlrLayershell.namespace: "dropshelf"
  anchors { top: true; left: true; right: true; bottom: true }
  // Only the card takes input or drops; nothing at all while it fades out.
  mask: Region {
    item: win.shown ? card : null
    Region { item: win.previewing ? preview : null }
  }

  Binding { target: win.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: win.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

  // Where the card is, so the service can tell a drop back on it from one
  // somewhere else.
  Binding {
    target: win.service
    property: "cardRect"
    value: Qt.rect(card.x, card.y, card.width, card.height)
    when: !!win.service
  }

  BorderSurface {
    id: card
    // Placement is in screen pixels from the left, whatever the language.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    x: win.spot.x
    y: win.spot.y
    width: win.contentWidth + win.padding * 2
    height: Math.round(column.implicitHeight + win.padding * 2)
    radius: Style.cornerRadius
    color: Commons.Color.popups.background
    borderSpec: Border.localOrSurfaceSpec("popups", "border",
      win.dragIn ? win.accent : Commons.Color.popups.border,
      Commons.Color.popups.border, Math.max(1, Style.space(win.dragIn ? 3 : 2)))

    // Grows from just under full size as it fades in; leaves faster.
    property real shownAmount: win.shown ? 1 : 0
    Behavior on shownAmount {
      id: showing
      NumberAnimation {
        duration: Style.duration(showing.targetValue > 0 ? 180 : 120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    opacity: shownAmount
    scale: 0.96 + 0.04 * shownAmount

    HoverHandler {
      id: hover
      onHoveredChanged: if (win.service) win.service.hovered = hovered
    }

    // Any click on the card takes the keyboard (see keyboardFocus).
    TapHandler {
      gesturePolicy: TapHandler.DragThreshold
      onPressedChanged: if (pressed) keys.forceActiveFocus()
    }

    // The shelf's keys (see handleKey), once it has been clicked.
    Item {
      id: keys
      focus: true
      Keys.onPressed: function(event) { win.handleKey(event) }
    }

    DropArea {
      id: drop
      anchors.fill: parent
      onEntered: function(drag) {
        // The shelf's own items dragged back over it: not a drop target.
        if (win.service && win.service.outgoingDrags > 0) {
          drag.accepted = false
          return
        }
        drag.accept(Qt.CopyAction)
      }
      onDropped: function(event) {
        if (win.service) win.service.acceptDrop(event)
      }
    }

    Column {
      id: column
      x: win.padding
      y: win.padding
      width: win.contentWidth
      spacing: Style.space(8)

      // ------------------------------------------------------------ handle
      // Close on the left, the grabber in the middle.
      // Anywhere on this row that is not a button moves the shelf.
      Item {
        id: header
        width: parent.width
        height: Style.spacing.controlHeight

        MouseArea {
          id: mover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
          property point pressAt
          property point startSpot

          onPressed: function(mouse) {
            pressAt = mover.mapToItem(win.contentItem, mouse.x, mouse.y)
            startSpot = Qt.point(win.spot.x, win.spot.y)
          }
          onPositionChanged: function(mouse) {
            if (!pressed || !win.service) return
            var p = mover.mapToItem(win.contentItem, mouse.x, mouse.y)
            win.service.moveTo(Math.round(startSpot.x + p.x - pressAt.x),
                               Math.round(startSpot.y + p.y - pressAt.y))
          }
        }

        // Out of the way of the Convert spot while dragging; nobody moves
        // the shelf mid-drag.
        Rectangle {
          visible: !quickTarget.visible
          anchors.centerIn: parent
          width: Style.space(34)
          height: Math.max(3, Style.space(4))
          radius: height / 2
          color: Util.alpha(win.foreground, mover.pressed ? 0.7 : mover.containsMouse ? 0.5 : 0.28)
        }

        HeaderButton {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          glyph: "\uf00d"
          hint: win.strings ? win.strings.t("shelf.close") : ""
          onActivated: win.service.close()
        }

        // ---------------------------------------------------- quick convert
        // While something is dragged over the shelf, the header's empty
        // right corner becomes a second target: files dropped on it go
        // straight to the Convert view without being shelved. It grows to
        // name itself when the drag is over it, leftwards, so it stays
        // under the pointer. Nothing else on the shelf moves.
        Rectangle {
          id: quickTarget
          readonly property bool over: quickDrop.containsDrag
          visible: win.canConvert && win.dragIn && !win.convertOpen
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(24)
          width: over ? quickRow.implicitWidth + Style.space(16) : height
          radius: height / 2
          color: over ? Util.alpha(win.accent, 0.22) : Util.alpha(win.foreground, 0.08)
          border.width: Math.max(1, Style.space(1))
          border.color: over ? win.accent : Util.alpha(win.foreground, 0.3)
          Behavior on width { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

          Row {
            id: quickRow
            anchors.centerIn: parent
            spacing: Style.space(4)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u{F1A94}"
              color: quickTarget.over ? win.accent : win.foreground
              font.family: win.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              visible: quickTarget.over
              textFormat: Text.PlainText
              text: win.strings ? win.strings.t("convert.button") : ""
              color: win.accent
              font.family: win.fontFamily
              font.pixelSize: Style.font.caption
              font.weight: Font.DemiBold
            }
          }

          // A little bigger than the spot, so it is easy to hit mid-drag.
          DropArea {
            id: quickDrop
            anchors.fill: parent
            anchors.margins: -Style.space(6)
            onEntered: function(drag) {
              if (win.service && win.service.outgoingDrags > 0) {
                drag.accepted = false
                return
              }
              drag.accept(Qt.CopyAction)
            }
            // Files open the Convert view; anything else (text, a picture's
            // bytes) can't be converted as it is, so it goes on the shelf.
            onDropped: function(event) {
              if (!win.service) return
              var files = event.hasUrls ? ShelfModel.splitUrls(event.urls).files : []
              if (files.length === 0) {
                win.service.acceptDrop(event)
                return
              }
              event.accept(Qt.CopyAction)
              keys.forceActiveFocus()
              win.service.openConvert(files, true)
            }
          }
        }
      }

      // ------------------------------------------------------- empty state
      Rectangle {
        visible: win.count === 0 && !win.convertOpen
        width: parent.width
        height: win.stackSize + Style.space(24)
        radius: Style.cornerRadius
        color: drop.containsDrag ? Util.alpha(win.accent, 0.12) : Util.alpha(win.foreground, 0.04)
        border.width: Math.max(1, Style.space(1))
        border.color: drop.containsDrag ? win.accent : Util.alpha(win.foreground, 0.25)

        Column {
          anchors.centerIn: parent
          width: parent.width - Style.space(16)
          spacing: Style.space(6)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: ""
            color: drop.containsDrag ? win.accent : win.foreground
            font.family: win.fontFamily
            font.pixelSize: Style.font.display
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: !win.strings ? "" : drop.containsDrag ? win.strings.t("shelf.release") : win.strings.t("shelf.empty")
            color: win.foreground
            font.family: win.fontFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.WordWrap
          }
        }
      }

      // ------------------------------------------------------------ stack
      // The latest drops fanned into a pile. Drag it to take everything.
      Item {
        id: stack
        visible: win.count > 0 && !win.expandedView && !win.convertOpen
        width: parent.width
        height: win.stackSize + Style.space(12)

        readonly property var cards: win.service ? ShelfModel.stackCards(win.service.items, 3) : []
        property var grab: null

        function refreshGrab() {
          if (!pile.visible || pile.width <= 0) return
          pile.grabToImage(function(result) { stack.grab = result })
        }

        onCardsChanged: if (stackHover.hovered) Qt.callLater(refreshGrab)

        Item {
          id: pile
          anchors.fill: parent

          // A drop lands with a small settle, so you see that it took.
          property int seen: 0
          Connections {
            target: win
            function onCountChanged() {
              if (win.count > pile.seen && win.shown) settle.restart()
              pile.seen = win.count
            }
          }
          Component.onCompleted: seen = win.count
          SequentialAnimation {
            id: settle
            NumberAnimation { target: pile; property: "scale"; to: 1.06; duration: Style.duration(90); easing.type: Easing.OutCubic }
            NumberAnimation { target: pile; property: "scale"; to: 1; duration: Style.duration(150); easing.type: Easing.OutCubic }
          }

          Repeater {
            model: stack.cards
            delegate: StackCard {}
          }
        }

        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
        Drag.proposedAction: Qt.CopyAction
        Drag.mimeData: ({ "text/uri-list": ShelfModel.uriList(win.draggablePaths) })
        Drag.imageSource: stack.grab ? stack.grab.url : ""
        Drag.hotSpot.x: stack.width / 2
        Drag.hotSpot.y: stack.height / 2
        Drag.active: stackDrag.active
        Drag.onDragStarted: win.service.dragStarted()
        Drag.onDragFinished: function(action) { win.service.dragFinished(win.draggablePaths, action) }

        DragHandler {
          id: stackDrag
          target: null
          enabled: win.draggablePaths.length > 0
        }

        HoverHandler {
          id: stackHover
          cursorShape: Qt.OpenHandCursor
          onHoveredChanged: if (hovered) stack.refreshGrab()
        }

        TapHandler {
          acceptedButtons: Qt.LeftButton
          onTapped: if (win.count > 1) win.service.setExpanded(true)
          onDoubleTapped: if (win.count === 1) win.service.openPath(win.service.items[0].path)
        }

        PanelToolTip {
          visible: stackHover.hovered && !stackDrag.active && win.count === 1
          text: win.count === 1 ? win.service.items[0].path : ""
          fontFamily: win.fontFamily
        }
      }

      // ------------------------------------------------------------- grid
      GridView {
        id: grid
        visible: win.expandedView && !win.convertOpen
        width: parent.width
        height: visible ? Math.min(win.maxRows, Math.ceil(count / win.columns)) * cellHeight : 0
        cellWidth: win.tileSize
        // Room for the name and the size under each thumbnail.
        cellHeight: win.tileSize + Style.space(16)
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        model: win.expandedView ? win.service.items : []
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        // A click between tiles (not on one) clears the selection.
        TapHandler {
          onTapped: function(eventPoint) {
            var p = eventPoint.position
            if (grid.indexAt(p.x + grid.contentX, p.y + grid.contentY) < 0) win.clearSelection()
          }
        }

        delegate: Tile {}
      }

      // ------------------------------------------------------------ label
      // "hello.txt" for one item; "3 items ›" for a pile, which opens it.
      Item {
        id: footer
        visible: win.count > 0 && !win.convertOpen
        width: parent.width
        height: Math.max(label.implicitHeight, Style.space(18)) + (sizeLine.visible ? sizeLine.implicitHeight : 0)

        Row {
          id: footerRow
          anchors.top: parent.top
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.min(implicitWidth, parent.width)
          spacing: Style.space(5)

          Text {
            id: label
            width: Math.min(implicitWidth, footer.width - (chevron.visible ? chevron.implicitWidth + Style.space(5) : 0))
            textFormat: Text.PlainText
            text: !win.service || win.count === 0 ? ""
              : win.service.convertedCount > 0 && win.strings
                ? win.strings.tn("convert.done", win.service.convertedCount)
                    .arg(Commons.I18n.formatNumber(win.service.convertedCount))
              : win.count === 1 ? ShelfModel.baseName(win.service.items[0].path)
              : !win.strings ? ""
              : win.expandedView && win.selectedCount > 0
                ? win.strings.t("shelf.selectedOf")
                    .arg(Commons.I18n.formatNumber(win.selectedCount))
                    .arg(Commons.I18n.formatNumber(win.count))
              : win.strings.tn("shelf.items", win.count).arg(Commons.I18n.formatNumber(win.count))
            color: (footerHover.hovered && win.count > 1) || win.service.convertedCount > 0 ? win.accent : win.foreground
            font.family: win.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
            elide: Text.ElideMiddle
          }

          Text {
            id: chevron
            visible: win.count > 1
            anchors.verticalCenter: label.verticalCenter
            textFormat: Text.PlainText
            text: ""
            rotation: win.expandedView ? 90 : 0
            color: label.color
            font.family: win.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          id: sizeLine
          visible: win.shelfSize.known && win.service.convertedCount === 0
          anchors.top: footerRow.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: win.sizeText(win.shelfSize.bytes)
          color: win.dim
          font.family: win.fontFamily
          font.pixelSize: Style.font.caption
        }

        HoverHandler {
          id: footerHover
          cursorShape: win.count > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
        }
        TapHandler {
          onTapped: if (win.count > 1) win.service.setExpanded(!win.service.expanded)
        }
      }

      // ---------------------------------------------------------- convert
      // Converts the selection, or everything when nothing is selected.
      Button {
        id: convertButton
        anchors.horizontalCenter: parent.horizontalCenter
        visible: win.count > 0 && win.canConvert && !win.convertOpen
        bordered: true
        iconText: "\u{F1A94}"
        fontSize: Style.font.bodySmall
        text: !win.strings ? ""
          : win.expandedView && win.selectedCount > 0
            ? win.strings.tn("convert.selected", win.selectedCount).arg(Commons.I18n.formatNumber(win.selectedCount))
          : win.strings.t("convert.button")
        onClicked: {
          keys.forceActiveFocus()
          win.service.openConvert(win.expandedView && win.selectedCount > 0 ? win.selectedPaths : win.draggablePaths, false)
        }
      }

      ConvertPanel {
        id: convertPanel
        visible: win.convertOpen
        width: parent.width
        shelf: win
      }
    }
  }

  // Quick Look, in the middle of the screen.
  Preview {
    id: preview
    service: win.service
    path: win.previewPath
    position: win.previewIndex + 1
    total: win.previewPaths.length
    maxWidth: Math.min(win.width * 0.7, Style.space(960))
    maxHeight: Math.min(win.height * 0.8, Style.space(760))
    tallMaxHeight: win.height * 0.9
    // Screen pixels, whatever the language, like the shelf.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    x: Math.round((win.width - width) / 2)
    y: Math.round((win.height - height) / 2)
    onCloseRequested: win.closePreview()
    onOpenRequested: {
      win.service.openPath(win.previewPath)
      win.closePreview()
    }
    onStepRequested: function(delta) { win.stepPreview(delta < 0 ? "left" : "right") }
    onPressed: {
      keys.forceActiveFocus()
      if (win.service) win.service.noteInteraction()
    }
    onKeyPressed: function(event) { win.handleKey(event) }
  }

  // --------------------------------------------------------------- pieces

  component HeaderButton: Item {
    id: button
    property string glyph: ""
    property string hint: ""
    signal activated()

    width: Style.spacing.controlHeight
    height: Style.spacing.controlHeight

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: buttonHover.hovered ? Style.hoverFill : "transparent"
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.glyph
      color: win.foreground
      font.family: win.fontFamily
      font.pixelSize: Style.font.icon
    }

    HoverHandler { id: buttonHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: button.activated() }

    PanelToolTip {
      visible: buttonHover.hovered && button.hint !== ""
      text: button.hint
      fontFamily: win.fontFamily
    }
  }

  // One card of the pile: a thumbnail for pictures, the file's glyph and
  // extension for everything else.
  component StackCard: Item {
    id: stackCard
    required property var modelData

    readonly property string path: modelData.path
    readonly property var info: win.service && win.service.meta ? win.service.meta[path] : undefined
    readonly property bool missing: !!info && info.exists === false
    readonly property bool isDir: !!info && info.dir === true
    readonly property bool image: !isDir && !missing && ShelfModel.isImage(path)
    readonly property string ext: ShelfModel.extension(path)

    width: Math.round(win.stackSize * 0.8)
    height: win.stackSize
    x: (pile.width - width) / 2 + Style.space(modelData.dx)
    y: (pile.height - height) / 2 + Style.space(modelData.dy)
    z: 10 - modelData.depth
    rotation: modelData.rotation
    antialiasing: true

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      antialiasing: true
      // Opaque even on themes with see-through popups, so the cards behind
      // stay behind instead of showing through the one on top.
      color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g,
                     Commons.Color.popups.background.b, 1)
      border.width: Math.max(1, Style.space(1))
      border.color: Util.alpha(win.foreground, stackCard.modelData.depth === 0 ? 0.35 : 0.22)

      Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: Util.alpha(win.foreground, 0.06 + 0.03 * stackCard.modelData.depth)
      }
    }

    Image {
      id: cardPreview
      anchors.fill: parent
      anchors.margins: Style.space(4)
      visible: stackCard.image && status === Image.Ready
      source: stackCard.image ? Util.fileUrl(stackCard.path) : ""
      sourceSize.width: width * 2
      sourceSize.height: height * 2
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: false
    }

    Column {
      anchors.centerIn: parent
      visible: !cardPreview.visible
      spacing: Style.space(4)
      opacity: stackCard.missing ? 0.45 : 1

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: ShelfModel.glyphFor(stackCard.path, stackCard.isDir)
        color: win.foreground
        font.family: win.fontFamily
        font.pixelSize: Style.font.displayLarge
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: text !== ""
        textFormat: Text.PlainText
        text: stackCard.isDir ? "" : stackCard.ext.toUpperCase().slice(0, 5)
        color: win.dim
        font.family: win.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  // One file in the opened-up grid: drag it alone, double-click to open,
  // middle-click for its folder, × to take it off the shelf.
  component Tile: Item {
    id: tile
    required property var modelData
    required property int index

    readonly property string path: modelData.path
    readonly property string name: ShelfModel.baseName(path)
    readonly property var info: win.service && win.service.meta ? win.service.meta[path] : undefined
    readonly property bool missing: !!info && info.exists === false
    readonly property bool isDir: !!info && info.dir === true
    readonly property bool image: !isDir && ShelfModel.isImage(path)
    readonly property bool selected: !!win.selected[path]
    // Grabbing a selected tile takes the whole selection; any other tile
    // goes alone. Files that have gone missing stay behind.
    readonly property var dragPaths: ShelfModel.dragSet(win.allPaths, win.selected, path)
      .filter(function(p) {
        var m = win.service ? win.service.meta[p] : null
        return !m || m.exists !== false
      })
    property var draggedPaths: []
    property var grab: null

    width: grid.cellWidth
    height: grid.cellHeight
    opacity: missing ? 0.45 : 1

    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
    Drag.proposedAction: Qt.CopyAction
    Drag.mimeData: ({
      "text/uri-list": ShelfModel.uriList(tile.dragPaths),
      "text/plain": tile.dragPaths.join("\n")
    })
    Drag.imageSource: tile.grab ? tile.grab.url : ""
    Drag.hotSpot.x: thumb.x + thumb.width / 2
    Drag.hotSpot.y: thumb.y + thumb.height / 2
    Drag.active: dragHandler.active
    Drag.onDragStarted: {
      tile.draggedPaths = tile.dragPaths.slice()
      // Finder: dragging something outside the selection selects it instead.
      if (!tile.selected) win.clickTile(tile.index, false, false)
      win.service.dragStarted()
    }
    Drag.onDragFinished: function(action) {
      win.service.dragFinished(tile.draggedPaths, action)
      if (action !== Qt.IgnoreAction && win.service.removeAfterDragOut) win.clearSelection()
    }

    DragHandler {
      id: dragHandler
      target: null
      enabled: !tile.missing
    }

    HoverHandler {
      id: tileHover
      cursorShape: tile.missing ? Qt.ArrowCursor : Qt.OpenHandCursor
      onHoveredChanged: if (hovered && !tile.missing) thumb.grabToImage(function(result) { tile.grab = result })
    }

    // One handler per modifier combination: pointer handlers report the
    // modifiers only by which of them accepts the click.
    TapHandler {
      acceptedButtons: Qt.LeftButton
      acceptedModifiers: Qt.NoModifier
      onTapped: win.clickTile(tile.index, false, false)
      onDoubleTapped: win.service.openPath(tile.path)
    }
    TapHandler {
      acceptedButtons: Qt.LeftButton
      acceptedModifiers: Qt.ControlModifier
      onTapped: win.clickTile(tile.index, true, false)
    }
    TapHandler {
      acceptedButtons: Qt.LeftButton
      acceptedModifiers: Qt.ShiftModifier
      onTapped: win.clickTile(tile.index, false, true)
    }
    TapHandler {
      acceptedButtons: Qt.LeftButton
      acceptedModifiers: Qt.ControlModifier | Qt.ShiftModifier
      onTapped: win.clickTile(tile.index, true, true)
    }

    TapHandler {
      acceptedButtons: Qt.MiddleButton
      onTapped: win.service.revealPath(tile.path)
    }

    Rectangle {
      anchors.fill: parent
      anchors.margins: Style.space(2)
      radius: Style.cornerRadius
      color: tile.selected ? Util.alpha(win.accent, tileHover.hovered ? 0.3 : 0.22)
        : tileHover.hovered || dragHandler.active ? Style.hoverFill : "transparent"
      border.width: tile.selected ? Math.max(1, Style.space(1)) : 0
      border.color: Util.alpha(win.accent, 0.8)
    }

    Item {
      id: thumb
      width: Math.round(win.tileSize * 0.52)
      height: width
      anchors.horizontalCenter: parent.horizontalCenter
      y: Style.space(8)

      Image {
        id: preview
        anchors.fill: parent
        visible: tile.image && status === Image.Ready
        source: tile.image && !tile.missing ? Util.fileUrl(tile.path) : ""
        sourceSize.width: width * 2
        sourceSize.height: height * 2
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: false
      }

      Text {
        anchors.centerIn: parent
        visible: !preview.visible
        textFormat: Text.PlainText
        text: ShelfModel.glyphFor(tile.path, tile.isDir)
        color: win.foreground
        font.family: win.fontFamily
        font.pixelSize: Style.font.displayLarge
      }
    }

    Text {
      anchors.top: thumb.bottom
      anchors.topMargin: Style.space(4)
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.space(4)
      anchors.rightMargin: Style.space(4)
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      id: tileName
      text: tile.missing && win.strings ? win.strings.t("shelf.missing") : tile.name
      color: tile.missing ? Commons.Color.urgent : win.foreground
      font.family: win.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideMiddle
      maximumLineCount: 1
    }

    Text {
      readonly property bool sized: !!tile.info && tile.info.exists !== false && !tile.isDir && isFinite(Number(tile.info.size))
      visible: sized
      anchors.top: tileName.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: sized ? win.sizeText(tile.info.size) : ""
      color: win.dim
      font.family: win.fontFamily
      font.pixelSize: Style.font.caption
    }

    // Take it off the shelf (the file itself is left alone).
    Rectangle {
      visible: tileHover.hovered && !dragHandler.active
      width: Style.space(18)
      height: width
      radius: width / 2
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: Style.space(3)
      color: removeHover.hovered ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.background, 0.9)
      border.width: Math.max(1, Style.space(1))
      border.color: Util.alpha(win.foreground, 0.35)

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: ""
        color: win.foreground
        font.family: win.fontFamily
        font.pixelSize: Style.font.caption
      }

      HoverHandler { id: removeHover; cursorShape: Qt.PointingHandCursor }
      TapHandler { onTapped: win.service.remove(tile.path) }
    }

    PanelToolTip {
      visible: tileHover.hovered && !dragHandler.active && !removeHover.hovered
      text: tile.path
      fontFamily: win.fontFamily
    }
  }
}
