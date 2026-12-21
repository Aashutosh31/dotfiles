pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root
    required property var host
    property bool editing: false
    property int selected: 0
    property var files: []
    readonly property string query: field.text.trim().toLowerCase()
    readonly property int listHeight: editing ? Math.max(1,choices.length)*43+14 : 0
    readonly property var choices: {
        if (!editing) return []
        const q=query
        let list=[]
        for (const row of host.actions) {
            if (row[0].toLowerCase().includes(q))
                list.push({name:row[0], type:"Command", args:row.slice(1)})
        }
        if (!q || host.preview) return list.slice(0,5)
        if (!q.startsWith("/")) {
            let apps=DesktopEntries.applications.values.filter(a=>a.name.toLowerCase().includes(q))
            apps.sort((a,b)=>a.name.toLowerCase().indexOf(q)-b.name.toLowerCase().indexOf(q))
            for (const a of apps.slice(0,4)) {
                const args=a.runInTerminal ? ["omarchy-launch-tui"].concat(a.command.filter(s=>!/^%[a-z]$/i.test(s))) : ["gtk-launch","--",a.id+".desktop"]
                list.push({name:a.name,type:"App",args:args})
            }
        }
        return list.slice(0,4).concat(files).slice(0,6)
    }
    onQueryChanged: {
        selected=0; files=[]
        debounce.stop()
        if (!host.preview && editing && query.replace(/^\//,"").length>=2) debounce.restart()
    }
    function begin() {
        editing=true
        field.forceActiveFocus()
    }
    function dismiss() {
        if (listening) voice("cancel")
        editing=false
        field.clear()
        field.focus=false
        debounce.stop()
        finder.running=false
    }
    function run(args) {
        dismiss()
        host.launch(args)
    }
    function accept(index) {
        const choice=choices[index]
        if (choice) run(choice.args)
    }
    Timer {
        id: debounce
        interval: 300
        onTriggered: {
            if (!root.editing) return
            if (finder.running) { restart(); return }
            finder.term=root.query
            finder.command=["timeout","1.5s","fd","--threads","1","--max-results","6","--max-depth","7",
                "--exclude","node_modules","--exclude","target","--exclude","build",
                "--fixed-strings","--ignore-case","--absolute-path","--print0","--",root.query.replace(/^\//,""),root.host.home]
            finder.running=true
        }
    }
    Process {
        id: finder
        property string term
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.editing || root.query!==finder.term) return
                root.files=text.split("\0").filter(p=>p.startsWith(root.host.home+"/")).map(p=>({
                    name:"~"+p.slice(root.host.home.length), type:"File", args:["xdg-open",p]
                }))
            }
        }
    }
    property bool listening: false
    function voice(verb) {
        if (host.preview || voiceProc.running) return
        voiceProc.verb=verb
        voiceProc.command=["superwhisper",verb]
        voiceProc.running=true
    }
    Process {
        id: voiceProc
        property string verb
        onExited: code=>{
            root.listening=code===0 && verb==="start"
            if (root.listening && !root.editing) root.voice("cancel")
        }
    }
    Component.onDestruction: if (listening && !host.preview) Quickshell.execDetached(["superwhisper","cancel"])
    Rectangle {
        anchors.fill:parent; radius:26; color:"transparent"
        border.width:1; border.color: root.editing || hover.hovered ? root.host.cyan : "transparent"
        HoverHandler { id:hover }
    }
    MouseArea {
        anchors.fill:parent; cursorShape:Qt.IBeamCursor
        onClicked:root.begin()
    }
    TextInput {
        id:field
        x:67; width:562; height:56
        enabled:root.editing
        verticalAlignment: TextInput.AlignVCenter
        color:"#f5edff"; font.family:root.host.family; font.pixelSize:17
        clip:true; maximumLength:96
        selectionColor:"#524067"
        onActiveFocusChanged: if (!activeFocus && root.editing) root.dismiss()
        onAccepted:root.accept(root.selected)
        Keys.onEscapePressed:root.dismiss()
        Keys.onDownPressed:root.selected=(root.selected+1)%Math.max(1,root.choices.length)
        Keys.onUpPressed:root.selected=(root.selected+root.choices.length-1)%Math.max(1,root.choices.length)
        Text {
            anchors.fill:parent; verticalAlignment:Text.AlignVCenter
            visible:!field.text && !field.preeditText
            color:"#c7b8e0"; font:field.font
            textFormat:Text.PlainText
            text:root.listening ? "Listening… click the mic to stop" : root.editing ? "Type to search  ·  / for files only" : "Search apps, files or commands…"
        }
    }
    Text {
        x:658; width:46; height:56
        verticalAlignment:Text.AlignVCenter; horizontalAlignment:Text.AlignHCenter
        textFormat:Text.PlainText
        text:root.listening ? "■" : ""
        color:root.listening ? "#ff7098" : mic.containsMouse ? root.host.cyan : root.host.violet
        font.family:root.host.family; font.pixelSize:18
        MouseArea {
            id:mic; anchors.fill:parent; hoverEnabled:true; cursorShape:Qt.PointingHandCursor
            onClicked:{root.begin();root.voice(root.listening?"stop":"start")}
        }
    }
    Rectangle {
        y:64; width:root.width; height:root.listHeight; visible:root.editing
        radius:15; color:"#fc100d29"; border.color:"#9871cc"
        Text {
            visible:!root.choices.length
            anchors.centerIn:parent; color:"#c7b8e0"; font.family:root.host.family
            textFormat:Text.PlainText; text:finder.running || debounce.running ? "Searching…" : "No matches"
        }
        Repeater {
            model:root.choices
            Rectangle {
                required property int index
                required property var modelData
                x:8; y:7+index*43; width:root.width-16; height:42; radius:8
                color:root.selected===index ? "#382859" : "transparent"
                Text {
                    x:16; height:42; width:552; verticalAlignment:Text.AlignVCenter
                    textFormat:Text.PlainText; elide:Text.ElideMiddle
                    text:parent.modelData.name; color:"#f4eaff"; font.family:root.host.family; font.pixelSize:16
                }
                Text {
                    x:580; height:42; width:105; verticalAlignment:Text.AlignVCenter; horizontalAlignment:Text.AlignRight
                    textFormat:Text.PlainText; text:parent.modelData.type; color:root.host.cyan; font.family:root.host.family
                }
                MouseArea {
                    anchors.fill:parent; hoverEnabled:true; cursorShape:Qt.PointingHandCursor
                    onPositionChanged:root.selected=parent.index
                    onClicked:root.accept(parent.index)
                }
            }
        }
    }
}
