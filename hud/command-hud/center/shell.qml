import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.Mpris

ShellRoot {
    id: app
    property var data: ({})
    property string message: ""
    property bool listening: false
    property bool closing: false
    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property string cyan: "#78e5ff"
    readonly property string violet: "#c490ff"

    IpcHandler {
        target: "hud"
        function dismiss(): void { app.dismiss() }
    }
    function dismiss() {
        if (listening || voice.running) {
            closing = true
            if (!voice.running) voiceAction("cancel")
        } else Qt.quit()
    }
    function voiceAction(verb) {
        if (voice.running) return
        input.forceActiveFocus()
        voice.verb = verb
        voice.command = [Quickshell.env("HOME")+"/.local/bin/superwhisper",verb]
        voice.running = true
    }
    Process {
        id: voice
        property string verb
        onExited: (code,status) => {
            if (code === 0) app.listening = verb === "start"
            app.message = code !== 0 ? "Check Superwhisper • microphone unavailable"
                        : app.listening ? "Listening • click the mic to stop"
                        : "Review your command and press Enter"
            if (app.closing) {
                if (app.listening && verb === "start") Qt.callLater(() => app.voiceAction("cancel"))
                else Qt.quit()
            }
        }
    }
    Process {
        command: ["python3", Qt.resolvedUrl("metrics.py").toString().replace(/^file:\/\//,"")]
        running: true
        stdout: SplitParser {
            onRead: line => {
                try { app.data = JSON.parse(line) }
                catch (e) { app.message = "Telemetry unavailable" }
            }
        }
        onExited: app.message = "Telemetry stopped"
    }
    function run(args,success,exitAfter) {
        if (action.running) return
        action.command = args
        action.success = success
        action.exitAfter = exitAfter
        action.running = true
    }
    Process {
        id: action
        property string success
        property bool exitAfter
        onExited: (code,status) => {
            if (code !== 0) { app.message = "Action unavailable"; return }
            app.message = success
            if (exitAfter) Qt.quit()
        }
    }
    function submit(raw) {
        if (listening || voice.running || action.running) return
        const cmd = raw.trim().toLowerCase().replace(/[.!?]+$/, "").replace(/\s+/g," ")
        input.clear()
        const panels = {"tasks":"aashutosh31.taskcoach","show tasks":"aashutosh31.taskcoach",
                        "network":"omarchy.network","media":"aashutosh31.media"}
        if (Object.prototype.hasOwnProperty.call(panels,cmd)) {
            if (cmd === "media" && !Mpris.players.values.length) {
                message = "No media player • open a music or video app first"
                return
            }
            run(["omarchy-shell","shell","summon",panels[cmd],"{}"], "", true)
        } else if (cmd === "open files" || cmd === "files") {
            Quickshell.execDetached(["xdg-open", Quickshell.env("HOME")])
            Qt.quit()
        } else if (/^volume (100|[0-9]{1,2})%?$/.test(cmd)) {
            const n = parseInt(cmd.split(" ")[1],10)
            run(["wpctl","set-volume","@DEFAULT_AUDIO_SINK@",n+"%"],"Volume • "+n+"%",false)
        } else if (cmd === "focus mode" || cmd === "focus off") {
            const on = cmd === "focus mode"
            run(["omarchy-shell","notifications","setDnd",on?"on":"off"],on?"Do not disturb enabled":"Do not disturb disabled",false)
        } else if (cmd === "play music" || cmd === "pause music") {
            const players = Mpris.players.values
            const player = players.find(p => p.isPlaying) || players.find(p => p.canPlay)
            if (!player) { message = "No active player"; return }
            if (cmd === "play music") player.play()
            else player.pause()
            message = cmd === "play music" ? "Playback resumed" : "Playback paused"
        } else if (cmd === "lock") {
            Quickshell.execDetached(["omarchy-system-lock"])
            Qt.quit()
        } else if (cmd === "close") dismiss()
        else message = "files · tasks · network · media · volume 40 · play/pause music · focus mode/off · lock"
    }

    component Label: Text {
        textFormat: Text.PlainText
        font.family: app.font
        font.pixelSize: 18
        color: "#f4eaff"
        verticalAlignment: Text.AlignVCenter
    }
    component Hit: MouseArea {
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
    }
    PanelWindow {
        id: overlay
        color: "#2b07051a"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "aashutosh-command-center"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        Hit { anchors.fill: parent; cursorShape: Qt.ArrowCursor; onClicked: app.dismiss() }
        Item {
            id: card
            width: 1200; height: 700
            anchors.centerIn: parent
            scale: Math.min(1,(parent.width-32)/width,(parent.height-32)/height)
            Component.onCompleted: Qt.callLater(() => input.forceActiveFocus())
            Keys.onEscapePressed: app.dismiss()
            MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }
            Image { x: -1; y: -1; width: 1202; height: 702; source: "base.png"; mipmap: true }
            Hit {
                x: 1103; y: 38; width: 52; height: 52
                onClicked: app.dismiss()
                Rectangle { anchors.fill: parent; radius: 10; color: "#24ad84ff"; visible: parent.containsMouse }
            }
            Repeater {
                model: ["cpu","memory","disk"]
                delegate: Item {
                    id: meter
                    required property int index
                    required property string modelData
                    readonly property var value: app.data[modelData]
                    x: 60; y: 230+88*index; width: 290
                    Label {
                        anchors.right: parent.right; y: -23; height: 30
                        color: app.cyan; font.pixelSize: 21
                        text: meter.value === undefined ? "—" : meter.value+"%"
                    }
                    Row {
                        y: 16; spacing: 3
                        Repeater {
                            model: 29
                            delegate: Rectangle {
                                required property int index
                                width: 7; height: 12; radius: 1
                                color: index < Math.round((meter.value||0)*.29) ?
                                    (index%3 ? "#ae7bf7" : "#c492ff") : "#362950"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }
                }
            }
            Repeater {
                model: ["battery","temp","wifi","uptime"]
                delegate: Label {
                    required property string modelData
                    required property int index
                    x: 945; width: 197; y: 208+index*62; height: 30
                    horizontalAlignment: Text.AlignRight
                    font.pixelSize: 19
                    text: app.data[modelData] ?? "—"
                    color: index === 2 ? app.cyan : "#f4eaff"
                }
            }
            Repeater {
                model: ["inner","outer"]
                delegate: Image {
                    required property string modelData
                    required property int index
                    source: modelData+".png"; mipmap: true
                    x: 476; y: 172; width: 248; height: 248
                    rotation: wave.tick * (index ? 360/680 : -360/460) % 360
                }
            }
            Item {
                id: wave
                x: 455; y: 476
                property real phase: 0
                property int tick: 0
                Timer {
                    interval: 50; repeat: true; running: overlay.visible
                    onTriggered: {
                        wave.tick++
                        wave.phase = (wave.phase + (app.listening ? .44 : .16)) % (Math.PI*2)
                    }
                }
                Repeater {
                    model: 59
                    delegate: Rectangle {
                        required property int index
                        readonly property int n: index-29
                        x: index*5; y: -height/2; width: 2; radius: 1
                        height: 4+Math.exp(-n*n/165)*(28+18*Math.sin(n*1.3+wave.phase))*(app.listening?1.6:1)
                        color: Math.abs(n-6*Math.sin(wave.phase)) < 8 ? app.cyan : app.violet
                    }
                }
            }
            Repeater {
                model: ["Tasks","Network","Media"]
                delegate: Rectangle {
                    required property int index
                    required property string modelData
                    x: 58+367*index; y: 525; width: 350; height: 57; radius: 9
                    color: hit.containsMouse ? "#312446" : "#211939"
                    border.color: hit.containsMouse ? app.cyan : "#51406c"
                    Row {
                        anchors.centerIn: parent; spacing: 16
                        Label { text: ["","",""][index]; color: app.cyan; font.pixelSize: 20 }
                        Label { text: modelData }
                    }
                    Hit { id: hit; anchors.fill: parent; onClicked: app.submit(parent.modelData) }
                }
            }
            Rectangle {
                x: 58; y: 602; width: 1084; height: 63; radius: 9
                color: "#0b0920"; border.color: app.listening ? app.cyan : "#614881"
                Label { x: 26; anchors.verticalCenter: parent.verticalCenter; text: "❯"; color: app.cyan }
                TextInput {
                    id: input
                    x: 60; width: 940; anchors.verticalCenter: parent.verticalCenter
                    font.family: app.font; font.pixelSize: 18; color: "#f4eaff"
                    focus: true; maximumLength: 160; clip: true
                    onAccepted: app.submit(text)
                    onTextEdited: if (!app.listening) app.message = ""
                    Keys.onEscapePressed: app.dismiss()
                    Label {
                        visible: !input.text && !input.preeditText
                        color: "#a99bc7"; text: app.message || "Type a command…"
                    }
                }
                Hit {
                    anchors.right: parent.right; width: 94; height: parent.height
                    onClicked: app.voiceAction(app.listening ? "stop" : "start")
                    Label {
                        anchors.centerIn: parent
                        font.pixelSize: 22; color: app.listening || parent.containsMouse ? app.cyan : app.violet
                        text: app.listening ? "■" : ""
                    }
                }
            }
        }
    }
}
