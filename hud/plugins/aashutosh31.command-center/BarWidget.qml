import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

BarWidget {
  id: launcher
  moduleName: "aashutosh31.command-center"
  implicitWidth: vertical ? barSize : 35
  implicitHeight: vertical ? 35 : barSize

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: launcher.bar
    labelVisible: false
    hasVisualContent: true
    tooltipText: strings.t("launcher")
    pressFeedbackButtons: Qt.LeftButton
    onPressed: function(button) {
      if (button === Qt.LeftButton)
        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/share/command-hud/toggle"])
    }
    Item {
      anchors.centerIn: parent
      width: 22; height: 22
      scale: button.pressScale * (button.tooltipHovered ? 1.1 : 1)
      Behavior on scale { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }
      Image {
        anchors.fill: parent
        source: "reactor.svg"
        sourceSize: Qt.size(88,88)
        mipmap: true
        rotation: button.tooltipHovered ? 45 : 0
        Behavior on rotation { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
      }
      Image {
        anchors.fill: parent
        source: "core.svg"
        sourceSize: Qt.size(88,88)
        mipmap: true
      }
    }
  }
}
