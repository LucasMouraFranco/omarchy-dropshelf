import QtQuick
import QtMultimedia
import qs.Commons

// A video or a sound, playing as soon as it is shown, as in Quick Look.
// Click to pause, click the bar to seek. Loaded by Preview.qml only when it
// is asked for, because QtMultimedia comes with qt6-multimedia; without it
// the preview falls back to the file's icon.
Item {
  id: root

  property string path: ""
  property bool video: true
  property color foreground: "white"
  property color accent: "white"
  property string fontFamily: ""
  // The video's own size once its first frame is in; 0 until then.
  readonly property real naturalWidth: video ? out.sourceRect.width : 0
  readonly property real naturalHeight: video ? out.sourceRect.height : 0

  onPathChanged: if (path) Qt.callLater(player.play)

  MediaPlayer {
    id: player
    source: root.path ? Util.fileUrl(root.path) : ""
    videoOutput: out
    audioOutput: AudioOutput {}
    Component.onCompleted: if (root.path) play()
  }

  Component.onDestruction: player.stop()

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius
    color: root.video ? "black" : Util.alpha(root.foreground, 0.04)
  }

  VideoOutput {
    id: out
    anchors.fill: parent
    visible: root.video
    fillMode: VideoOutput.PreserveAspectFit
  }

  // A sound has nothing to look at: its note, big.
  Text {
    anchors.centerIn: parent
    anchors.verticalCenterOffset: -bar.height / 2
    visible: !root.video
    textFormat: Text.PlainText
    text: "\uf1c7"
    color: player.playbackState === MediaPlayer.PlayingState ? root.accent : root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.displayLarge * 2
  }

  Text {
    anchors.centerIn: parent
    visible: player.error !== MediaPlayer.NoError
    width: parent.width - Style.space(32)
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: player.errorString
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  // Above the bar only: a tap there would otherwise reach both handlers.
  Item {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: bar.top
    TapHandler { onTapped: root.toggle() }
  }

  function toggle() {
    if (player.playbackState === MediaPlayer.PlayingState) player.pause()
    else player.play()
  }

  function clock(ms) {
    var s = Math.max(0, Math.floor(ms / 1000))
    var m = Math.floor(s / 60)
    var h = Math.floor(m / 60)
    var two = function(n) { return n < 10 ? "0" + n : String(n) }
    return h > 0 ? h + ":" + two(m % 60) + ":" + two(s % 60) : m + ":" + two(s % 60)
  }

  // ------------------------------------------------------------ the bar
  //   [▶]  ━━━━━━━━━━━━━━━○──────────  1:23 / 4:56
  Rectangle {
    id: bar
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: Style.space(34)
    color: root.video ? Qt.rgba(0, 0, 0, 0.55) : "transparent"
    opacity: !root.video || barHover.hovered || player.playbackState !== MediaPlayer.PlayingState ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }

    HoverHandler { id: barHover }

    Text {
      id: playGlyph
      x: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(18)
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: player.playbackState === MediaPlayer.PlayingState ? "\uf04c" : "\uf04b"
      color: root.video ? "white" : root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body

      HoverHandler { cursorShape: Qt.PointingHandCursor }
      TapHandler { onTapped: root.toggle() }
    }

    Text {
      id: time
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.clock(player.position) + " / " + root.clock(player.duration)
      color: root.video ? "white" : root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Item {
      id: track
      anchors.left: playGlyph.right
      anchors.right: time.left
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      height: Style.space(16)

      readonly property real progress: player.duration > 0 ? Math.min(1, player.position / player.duration) : 0

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Math.max(2, Style.space(3))
        radius: height / 2
        color: Util.alpha(root.video ? "white" : root.foreground, 0.3)

        Rectangle {
          width: parent.width * track.progress
          height: parent.height
          radius: parent.radius
          color: root.accent
        }
      }

      function seekTo(x) {
        if (player.seekable && player.duration > 0)
          player.position = Math.round(Math.max(0, Math.min(1, x / width)) * player.duration)
      }

      HoverHandler { cursorShape: Qt.PointingHandCursor }
      TapHandler { onTapped: function(point) { track.seekTo(point.position.x) } }
      DragHandler {
        target: null
        xAxis.enabled: true
        yAxis.enabled: false
        onCentroidChanged: if (active) track.seekTo(centroid.position.x)
      }
    }
  }
}
