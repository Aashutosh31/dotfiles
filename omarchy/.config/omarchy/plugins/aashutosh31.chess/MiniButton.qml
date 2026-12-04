import QtQuick
import qs.Commons
import qs.Commons as Commons

Rectangle {
  id: root

  property string label: ""
  property color textColor: Commons.Color.popups.text
  property color accentColor: Commons.Color.accent
  property string fontFamily: Style.fontFamily
  property real fontSize: Style.font.bodySmall
  property bool selected: false
  signal activated()

  height: Style.space(26)
  radius: Style.space(6)
  opacity: enabled ? 1 : 0.45
  color: selected
    ? Util.alpha(accentColor, 0.32)
    : (area.containsMouse ? Util.alpha(accentColor, 0.24) : Util.alpha(textColor, 0.07))
  border.width: 1
  border.color: selected ? Util.alpha(accentColor, 0.72) : Util.alpha(textColor, 0.10)

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.label
    color: root.textColor
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
  }

  MouseArea {
    id: area
    anchors.fill: parent
    enabled: root.enabled
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.activated()
  }
}
