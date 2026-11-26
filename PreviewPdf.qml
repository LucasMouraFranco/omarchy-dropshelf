import QtQuick
import QtQuick.Controls
import QtQuick.Pdf
import qs.Commons
import qs.Commons as Commons

// A PDF the way Quick Look shows one: the card takes the page's shape so a
// whole page is in view, pages scroll one after another, and a strip of
// thumbnails down the side jumps to any of them. Pages are rendered at the
// screen's pixel density, so text stays sharp on a scaled display.
//
// Loaded by Preview.qml only when it is asked for, because QtQuick.Pdf comes
// with qt6-webengine; without it the preview falls back to the file's icon.
Item {
  id: root

  property string path: ""
  property color foreground: "white"
  property color accent: "white"
  property string fontFamily: ""

  // What Preview.qml reads, from the viewer of the file now open.
  readonly property var shown: viewer.item
  readonly property bool ready: !!shown && shown.ready
  // Encrypted, damaged, or not a PDF after all: Preview shows the plain card.
  readonly property bool failed: !!shown && shown.failed
  readonly property int pageCount: shown ? shown.pageCount : 0
  // Width over height of the first page, for Preview to size the card by.
  readonly property real pageAspect: shown ? shown.pageAspect : 0
  // What the thumbnail strip takes off the card's width, gap included.
  readonly property real sidebarWidth: shown ? shown.sidebarWidth : 0

  // Page Up/Down and Home/End, passed on by the shelf while this is shown.
  function pageKey(key) {
    return !!shown && shown.pageKey(key)
  }

  // Each file gets a viewer of its own, document and all, so nothing of the
  // last one is left rendering when the next opens (and it opens at page one).
  property string openPath: ""
  onPathChanged: {
    openPath = ""
    Qt.callLater(function() { root.openPath = root.path })
  }
  Component.onCompleted: openPath = path

  Loader {
    id: viewer
    anchors.fill: parent
    active: root.openPath !== ""
    sourceComponent: Item {
      id: v

      readonly property bool ready: doc.status === PdfDocument.Ready && doc.pageCount > 0
      readonly property bool failed: doc.status === PdfDocument.Error
      readonly property int pageCount: ready ? doc.pageCount : 0
      readonly property real pageAspect: {
        if (!ready) return 0
        var s = doc.pagePointSize(0)
        return s.width > 0 && s.height > 0 ? s.width / s.height : 0
      }
      readonly property bool showThumbs: pageCount > 1
      readonly property real thumbWidth: Style.space(64)
      readonly property real gap: Style.space(10)
      readonly property real sidebarWidth: showThumbs ? thumbWidth + Style.space(16) + gap : 0
      readonly property int currentPage: Math.max(0, pages.indexAt(pages.width / 2, pages.contentY + pages.height / 2))

      PdfDocument {
        id: doc
        source: Util.fileUrl(root.openPath)
      }

      function goToPage(n) {
        if (!ready) return
        pages.positionViewAtIndex(Math.max(0, Math.min(pageCount - 1, n)), ListView.Beginning)
      }

      function pageKey(key) {
        if (!ready) return false
        if (key === Qt.Key_PageDown) goToPage(currentPage + 1)
        else if (key === Qt.Key_PageUp) goToPage(currentPage - 1)
        else if (key === Qt.Key_Home) goToPage(0)
        else if (key === Qt.Key_End) goToPage(pageCount - 1)
        else return false
        return true
      }

      // ----------------------------------------------------------- thumbnails
      Rectangle {
        id: sidebar
        visible: v.showThumbs
        width: v.sidebarWidth - v.gap
        height: parent.height
        radius: Style.cornerRadius
        color: Util.alpha(root.foreground, 0.04)

        ListView {
          id: thumbs
          anchors.fill: parent
          anchors.topMargin: Style.space(8)
          anchors.bottomMargin: Style.space(8)
          clip: true
          spacing: Style.space(10)
          boundsBehavior: Flickable.StopAtBounds
          model: v.showThumbs ? v.pageCount : 0
          cacheBuffer: Style.space(400)
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          delegate: Item {
            id: thumb
            required property int index
            readonly property size points: doc.pagePointSize(index)
            readonly property bool current: index === v.currentPage
            width: thumbs.width
            height: paperThumb.height + number.height + Style.space(4)

            Rectangle {
              id: paperThumb
              anchors.horizontalCenter: parent.horizontalCenter
              width: v.thumbWidth
              height: Math.round(width * thumb.points.height / Math.max(1, thumb.points.width))
              color: "white"
              border.width: thumb.current ? Math.max(2, Style.space(2)) : Math.max(1, Style.space(1))
              border.color: thumb.current ? root.accent : Util.alpha(root.foreground, 0.2)

              PdfPageImage {
                anchors.fill: parent
                anchors.margins: parent.border.width
                document: doc
                currentFrame: thumb.index
                sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                sourceSize.height: 0
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
              }
            }

            Text {
              id: number
              anchors.top: paperThumb.bottom
              anchors.topMargin: Style.space(3)
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(thumb.index + 1)
              color: thumb.current ? root.accent : Util.alpha(root.foreground, 0.6)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: v.goToPage(thumb.index) }
          }
        }
      }

      // The strip keeps the page you are on in sight.
      onCurrentPageChanged: if (v.showThumbs) thumbs.positionViewAtIndex(v.currentPage, ListView.Contain)

      // ---------------------------------------------------------------- pages
      Rectangle {
        id: desk
        x: v.sidebarWidth
        width: parent.width - v.sidebarWidth
        height: parent.height
        radius: Style.cornerRadius
        color: Util.alpha(root.foreground, 0.04)
        clip: true

        ListView {
          id: pages
          anchors.fill: parent
          spacing: v.gap
          boundsBehavior: Flickable.StopAtBounds
          model: v.ready ? v.pageCount : 0
          // One page above and below are ready before you scroll to them.
          cacheBuffer: Math.max(0, height * 2)
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          delegate: Rectangle {
            id: paper
            required property int index
            readonly property size points: doc.pagePointSize(index)
            width: pages.width
            height: Math.round(width * points.height / Math.max(1, points.width))
            color: "white"

            PdfPageImage {
              id: pageImage
              anchors.fill: parent
              document: doc
              currentFrame: paper.index
              // Rendered at the size it is drawn, in physical pixels.
              sourceSize.width: Math.round(paper.width * Screen.devicePixelRatio)
              sourceSize.height: 0
              fillMode: Image.PreserveAspectFit
              asynchronous: true
              cache: false
              smooth: true
            }
          }
        }

        // "3 / 14" at the bottom while you scroll, gone a moment after so it
        // never sits on the page's own text.
        Timer {
          id: counterLinger
          interval: 1200
        }
        Connections {
          target: v
          function onCurrentPageChanged() { counterLinger.restart() }
        }

        Rectangle {
          visible: v.pageCount > 1 && opacity > 0
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(10)
          width: counter.implicitWidth + Style.space(20)
          height: counter.implicitHeight + Style.space(8)
          radius: height / 2
          color: Qt.rgba(0, 0, 0, 0.7)
          opacity: pages.moving || counterLinger.running ? 1 : 0
          Behavior on opacity { NumberAnimation { duration: Style.duration(200) } }

          Text {
            id: counter
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: Commons.I18n.formatNumber(v.currentPage + 1) + " / " + Commons.I18n.formatNumber(v.pageCount)
            color: "white"
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

      }
    }
  }

  Text {
    anchors.centerIn: parent
    visible: !root.ready
    textFormat: Text.PlainText
    text: "\uf1c1"
    color: Util.alpha(root.foreground, 0.4)
    font.family: root.fontFamily
    font.pixelSize: Style.font.displayLarge * 2
  }
}
