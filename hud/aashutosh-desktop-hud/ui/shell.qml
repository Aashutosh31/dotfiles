pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Mpris

ShellRoot {
    id: app
    readonly property bool preview: Quickshell.env("HUD_PREVIEW") === "1"
    readonly property string home: Quickshell.env("HOME")
    readonly property var monitor: preview ? null : Hyprland.focusedMonitor
    readonly property var workspace: monitor?.activeWorkspace ?? null
    readonly property bool empty: preview || (!!workspace && workspace.toplevels.values.length === 0)
    readonly property color cyan: "#7eeaff"
    readonly property color violet: "#cb9aff"
    readonly property string family: "JetBrainsMono Nerd Font"
    readonly property var actions: [
        ["Files", "xdg-open", home], ["Browser", "omarchy-launch-browser"],
        ["Terminal", "omarchy-launch-terminal"], ["Projects", "xdg-open", home+"/Projects"],
        ["Settings", "omarchy-menu","summon","setup"], ["Music","omarchy-launch-or-focus","spotify"],
        ["GitHub","omarchy-launch-browser","https://github.com/"], ["Code","omarchy-launch-editor"],
        ["AI","omarchy-agent","--pick"], ["Downloads","xdg-open",home+"/Downloads"],
        ["Command Center",home+"/.local/share/command-hud/toggle"],
        ["Audio","omarchy-shell","shell","summon","omarchy.audio","{}"],
        ["Network","omarchy-shell","shell","summon","omarchy.network","{}"],
        ["System monitor","omarchy-launch-tui","btop"],
        ["Apps","omarchy-shell","omarchy.dock","apps"]
    ]
    function launch(args) {
        if (preview) return
        Quickshell.execDetached(["env","-u","MALLOC_CONF","uwsm-app","--"].concat(args))
    }
    IpcHandler {
        target: "desktop"
        function status(): string { return app.empty ? "visible" : "paused" }
    }
    component Label: Text {
        textFormat: Text.PlainText
        font.family: app.family
        font.pixelSize: 16
        color: "#f5edff"
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Hot: MouseArea {
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Rectangle {
            anchors.fill: parent; radius: 10
            color: parent.pressed ? "#417eeaff" : "#21c490ff"
            border.color: "#997eeaff"
            opacity: parent.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 105 } }
        }
    }
    LazyLoader {
        active: app.empty
        PanelWindow {
            id: win
            screen: Quickshell.screens.find(s => s.name === app.monitor?.name) ?? Quickshell.screens[0]
            anchors { top:true; left:true; bottom:true; right:true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "aashutosh-desktop-hud"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            mask: Region {
                Region { item: quick }
                Region { item: buttons }
                Region { item: reactor }
                Region { item: status }
                Region { item: media }
                Region { item: search }
                Region { item: results.visible ? results : null }
            }
            Rectangle {
                anchors.fill: parent
                visible: app.preview
                color: "#171130"
            }
            Item {
                id: stage
                width:1920; height:1080; anchors.centerIn: parent
                scale: Math.min(parent.width/width,parent.height/height)
                Image { anchors.fill: parent; source: "desktop-ui.png" }
                Item {
                    id: quick
                    x:71; y:183; width:287; height:230
                    Repeater {
                        model: 5
                        Hot {
                            required property int index
                            y: index*47; width:287; height:42
                            onClicked: search.run(app.actions[index].slice(1))
                        }
                    }
                }
                Item {
                    id: buttons
                    x:578; y:668; width:764; height:78
                    Repeater {
                        model: 5
                        Hot {
                            required property int index
                            x:index*156; width:140; height:78
                            onClicked: search.run(app.actions[index+5].slice(1))
                        }
                    }
                }
                MouseArea {
                    id: reactor
                    x:822; y:57; width:276; height:276
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: search.run(app.actions[10].slice(1))
                    property real angle: 0
                    Timer {
                        interval: 67; repeat: true; running: reactor.containsMouse
                        onTriggered: reactor.angle=(reactor.angle+1)%360
                    }
                    Image { source:"ticks.png"; rotation: -reactor.angle }
                    Image { source:"arcs.png"; rotation: reactor.angle }
                }
                Hot {
                    id: status
                    x:1546; y:121; width:319; height:239
                    onClicked: search.run(app.actions[13].slice(1))
                    property var stats: app.preview ? [18,46,53,78,42] : [-1,-1,-1,-1,-1]
                    Process {
                        command:["bash",Qt.resolvedUrl("stats").toString().replace(/^file:\/\//,"")]
                        running: !app.preview
                        stdout: SplitParser { onRead: data => { try { status.stats=JSON.parse(data) } catch (_) {} } }
                    }
                    Label {
                        x:215; y:16; width:78; height:25; horizontalAlignment: Text.AlignRight
                        font.pixelSize:14; color:"#bcafd9"
                        text: status.stats[4]<0 ? "—" : status.stats[4]+"°C"
                    }
                    Repeater {
                        model:4
                        Item {
                            id: meter
                            required property int index
                            x:26; y:60+43*index; width:267; height:35
                            readonly property int value: status.stats[index]
                            readonly property int count: Math.round(value*.34)
                            Label {
                                width:parent.width; height:24; horizontalAlignment:Text.AlignRight
                                font.pixelSize:14; color:app.cyan
                                text: meter.value<0 ? (meter.index===3 ? "AC" : "—") : meter.value+"%"
                            }
                            Repeater {
                                model:34
                                Rectangle {
                                    required property int index
                                    x:index*7.92; y:27; width:5.7; height:6; radius:1
                                    color:index>=meter.count ? "#45355f" : index===meter.count-1 ? app.cyan : app.violet
                                }
                            }
                        }
                    }
                }
                Item {
                    id: media
                    x:1546; y:382; width:319; height:135
                    readonly property var player: {
                        if (app.preview) return null
                        let list=Mpris.players.values
                        return list.find(p=>p.isPlaying) || list.find(p=>p.trackTitle) || list[0] || null
                    }
                    readonly property string cover: player?.trackArtUrl || ""
                    Image { x:25; y:33; width:72; height:72; source:"art.png" }
                    Image {
                        x:25; y:33; width:72; height:72; sourceSize: Qt.size(144,144)
                        source: media.cover.startsWith("file:///") ? media.cover : ""
                        asynchronous:true; cache:false; fillMode:Image.PreserveAspectCrop; clip:true
                    }
                    Label { x:115; y:33; width:185; height:26; text:media.player?.trackTitle || "Nothing playing" }
                    Label { x:115; y:56; width:185; height:20; font.pixelSize:13; color:"#bcafd9"; text:media.player?.trackArtist || media.player?.identity || "Open Spotify" }
                    Hot { x:20; y:29; width:279; height:47; onClicked:search.run(app.actions[5].slice(1)) }
                    Repeater {
                        model:["󰒮",media.player?.isPlaying ? "󰏤" : "󰐊","󰒭","󰕾"]
                        Hot {
                            required property int index
                            required property string modelData
                            x:index===3 ? 262 : 108+37*index; y:77; width:34; height:32
                            enabled:index===0 ? !!media.player?.canGoPrevious : index===2 ? !!media.player?.canGoNext : true
                            opacity:enabled ? 1 : .45
                            Label { anchors.centerIn: parent; font.pixelSize:19; color:parent.index===1 ? app.cyan : app.violet; text:parent.modelData }
                            onClicked: {
                                if (index===3) search.run(app.actions[11].slice(1))
                                else if (!media.player) search.run(app.actions[5].slice(1))
                                else if (index===0) media.player.previous()
                                else if (index===2) media.player.next()
                                else media.player.togglePlaying()
                            }
                        }
                    }
                    Rectangle {
                        x:26; y:115; width:267; height:2; color:"#524067"
                        Rectangle {
                            id: progress
                            height:2; color:app.cyan
                            function update() {
                                let p=media.player
                                width=p?.lengthSupported && p.positionSupported && p.length>0 ? Math.max(0,Math.min(267,267*p.position/p.length)) : 0
                            }
                            Timer { running:!!media.player?.isPlaying; repeat:true; interval:3000; triggeredOnStart:true; onTriggered:progress.update() }
                            Connections { target:media.player; function onIsPlayingChanged(){progress.update()} }
                        }
                    }
                    onPlayerChanged: Qt.callLater(()=>progress.update())
                }
                Search {
                    id: search
                    x:601; y:340; width:718; height:56
                    host: app
                }
                Item { id:results; x:search.x; y:search.y+64; width:search.width; height:search.listHeight; visible:height>0 }
            }
        }
    }
}
