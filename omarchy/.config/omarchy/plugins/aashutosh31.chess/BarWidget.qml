import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "chesslib.js" as ChessLib

BarWidget {
  id: root
  moduleName: "aashutosh31.chess"

  // ---- theme ----
  readonly property color surface: Commons.Color.popups.background
  readonly property color foreground: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color lightSquare: "#eeeed2"
  readonly property color darkSquare: "#769656"
  readonly property color whitePiece: "#f7f4ec"
  readonly property color blackPiece: "#15161a"
  readonly property color highlight: "#f6d365"
  readonly property color danger: "#ff5c5c"
  readonly property string family: root.bar ? root.bar.fontFamily : Style.fontFamily

  readonly property int squareSize: Style.space(30)
  readonly property int boardGridSize: squareSize * 8
  readonly property int coordinateSize: Style.space(12)
  readonly property int boardSize: boardGridSize + coordinateSize + Style.space(8)
  readonly property string botLabel: String(botRating)
  readonly property string botPath: Qt.resolvedUrl("bot.js").toString().replace("file://", "")

  // ---- game state ----
  property var game: null
  property var squares: []
  property var targets: ({})
  property string selected: ""
  property string lastFrom: ""
  property string lastTo: ""
  property string checkSquare: ""
  property string status: ""
  property bool thinking: false
  property bool flipped: false
  property string playerColor: "w"
  property int botRating: 1200
  property bool popupOpen: false
  readonly property bool opened: popupOpen

  // ---- promotion picker ----
  property bool promoting: false
  property string promoFrom: ""
  property string promoTo: ""

  readonly property var glyphs: ({
    p: "\u265F", n: "\u265E", b: "\u265D",
    r: "\u265C", q: "\u265B", k: "\u265A"
  })

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: newGame()

  // The bar host routes summon/hide requests through these methods.
  function open() {
    popupOpen = true
  }

  function close() {
    popupOpen = false
  }

  function toggle() {
    popupOpen = !popupOpen
  }

  // ---- lifecycle ----
  function startGame(color) {
    if (thinking) return
    playerColor = color === "b" ? "b" : "w"
    flipped = playerColor === "b"
    game = new ChessLib.Chess()
    selected = ""
    targets = ({})
    lastFrom = ""
    lastTo = ""
    checkSquare = ""
    thinking = false
    promoting = false
    refresh()
    // White moves first. If the player chose Black, let the bot open.
    if (game.turn() !== playerColor) startBot()
  }

  function newGame() {
    startGame(playerColor)
  }

  function refresh() {
    if (!game) return
    var b = game.board()
    var flat = []
    for (var r = 0; r < 8; r++)
      for (var c = 0; c < 8; c++)
        flat.push(b[r][c])
    squares = flat
    checkSquare = game.in_check() ? kingSquare(game.turn()) : ""
    updateStatus()
  }

  function kingSquare(color) {
    var b = game.board()
    for (var r = 0; r < 8; r++)
      for (var c = 0; c < 8; c++) {
        var s = b[r][c]
        if (s && s.type === "k" && s.color === color) return s.square
      }
    return ""
  }

  function updateStatus() {
    if (!game) { status = ""; return }
    if (thinking) { status = "Bot is thinking\u2026"; return }
    if (game.in_checkmate())
      status = game.turn() === playerColor ? "Checkmate \u2014 bot wins" : "Checkmate \u2014 you win!"
    else if (game.in_stalemate())
      status = "Stalemate \u2014 draw"
    else if (game.in_draw())
      status = "Draw"
    else if (game.in_check())
      status = game.turn() === playerColor ? "You are in check" : "Bot is in check"
    else
      status = game.turn() === playerColor ? "Your move" : "Bot's move"
  }

  function pieceAt(sq) {
    var b = game.board()
    for (var r = 0; r < 8; r++)
      for (var c = 0; c < 8; c++) {
        var s = b[r][c]
        if (s && s.square === sq) return s
      }
    return null
  }

  function squareName(index) {
    var col = index % 8
    var row = Math.floor(index / 8)
    return String.fromCharCode(97 + col) + (8 - row)
  }

  function boardIndexFor(visualIndex) {
    return flipped ? (63 - visualIndex) : visualIndex
  }

  // ---- interaction ----
  function onSquare(sq) {
    if (!game || game.game_over() || thinking || promoting) return
    if (selected !== "" && targets[sq] === true) {
      attemptMove(selected, sq)
      return
    }
    var p = pieceAt(sq)
    if (p && p.color === game.turn() && game.turn() === playerColor) {
      selected = sq
      var ms = game.moves({ square: sq, verbose: true })
      var t = {}
      for (var i = 0; i < ms.length; i++) t[ms[i].to] = true
      targets = t
    } else {
      selected = ""
      targets = ({})
    }
  }

  function attemptMove(from, to) {
    var ms = game.moves({ square: from, verbose: true })
    for (var i = 0; i < ms.length; i++) {
      if (ms[i].to === to && ms[i].promotion) {
        promoFrom = from
        promoTo = to
        promoting = true
        return
      }
    }
    doMove(from, to, "")
  }

  function doMove(from, to, promo) {
    var mv = { from: from, to: to }
    if (promo) mv.promotion = promo
    var res = game.move(mv)
    if (!res) return
    selected = ""
    targets = ({})
    lastFrom = from
    lastTo = to
    refresh()
    if (!game.game_over() && game.turn() !== playerColor) startBot()
  }

  function choosePromotion(type) {
    var from = promoFrom
    var to = promoTo
    promoting = false
    doMove(from, to, type)
  }

  function startBot() {
    thinking = true
    updateStatus()
    botProcess.command = ["node", root.botPath, game.fen(), String(botRating)]
    botProcess.running = true
  }

  function applyBotMove(raw) {
    thinking = false
    if (!game || !raw) { refresh(); return }
    var m
    try {
      m = JSON.parse(raw)
    } catch (error) {
      console.warn("Chess bot returned invalid output")
      refresh()
      return
    }
    if (!m.from) { refresh(); return }
    if (game.game_over() || game.turn() === playerColor) { refresh(); return }
    var mv = { from: m.from, to: m.to }
    if (m.promotion) mv.promotion = m.promotion
    if (game.move(mv)) {
      lastFrom = m.from
      lastTo = m.to
    }
    refresh()
  }

  function undo() {
    if (!game || thinking || promoting) return
    game.undo()
    if (game.turn() !== playerColor) game.undo()
    selected = ""
    targets = ({})
    lastFrom = ""
    lastTo = ""
    refresh()
  }

  Process {
    id: botProcess
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyBotMove(String(text || "").trim())
    }
    onExited: function(exitCode) {
      if (exitCode !== 0 && root.thinking) {
        root.thinking = false
        root.status = "Bot failed to move"
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u265E"
    tooltipText: "Chess \u2014 play a " + root.botLabel + " bot"
    active: root.opened
    onPressed: root.toggle()
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.popupOpen
    centerOnBar: false
    focusTarget: panel.loadedContent
    // KeyboardPanel's content width includes its own padding and border;
    // reserve those pixels so the board's fixed square grid fits inside.
    contentWidth: panel.fittedContentWidth(
      root.boardSize + panel.padding * 2
        + Border.left(panel.borderSpec) + Border.right(panel.borderSpec))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      id: keys
      implicitWidth: root.boardSize
      implicitHeight: column.implicitHeight
      onCloseRequested: root.close()

      Column {
        id: column
        anchors.fill: parent
        spacing: Style.space(8)

        // Header
        Item {
          width: root.boardSize
          height: Style.space(20)

          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Chess"
            color: root.foreground
            font.family: root.family
            font.pixelSize: Style.font.title
            font.bold: true
          }

          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Bot  " + root.botLabel
            color: Util.alpha(root.foreground, 0.6)
            font.family: root.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        // A discrete rating-style control. Ratings are a rough indication,
        // not an online/Elo calibration.
        Row {
          width: root.boardSize
          height: Style.space(15)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "APPROX. RATING"
            color: Util.alpha(root.foreground, 0.62)
            font.family: root.family
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1
          }

          Item { width: parent.width - strengthValue.implicitWidth - Style.space(8); height: 1 }

          Text {
            id: strengthValue
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: String(root.botRating)
            color: root.accent
            font.family: root.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

        Slider {
          id: difficultySlider
          width: root.boardSize
          height: Style.space(20)
          from: 800
          to: 2000
          stepSize: 100
          snapMode: Slider.SnapAlways
          value: root.botRating
          enabled: !root.thinking
          onMoved: root.botRating = Math.round(value / 100) * 100

          background: Rectangle {
            x: difficultySlider.leftPadding
            y: difficultySlider.topPadding + difficultySlider.availableHeight / 2 - height / 2
            width: difficultySlider.availableWidth
            height: Style.space(4)
            radius: height / 2
            color: Util.alpha(root.foreground, 0.18)

            Rectangle {
              width: difficultySlider.visualPosition * parent.width
              height: parent.height
              radius: height / 2
              color: root.accent
            }
          }

          handle: Rectangle {
            x: difficultySlider.leftPadding + difficultySlider.visualPosition
              * (difficultySlider.availableWidth - width)
            y: difficultySlider.topPadding + difficultySlider.availableHeight / 2 - height / 2
            width: Style.space(14)
            height: width
            radius: width / 2
            color: root.foreground
            border.width: Style.space(2)
            border.color: root.accent
          }
        }

        Row {
          width: root.boardSize
          spacing: Style.space(6)
          height: Style.space(26)

          Text {
            width: Style.space(72)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "PLAY AS"
            color: Util.alpha(root.foreground, 0.62)
            font.family: root.family
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1
          }

          MiniButton {
            width: (root.boardSize - Style.space(84)) / 2
            label: "White"
            selected: root.playerColor === "w"
            enabled: !root.thinking
            textColor: root.foreground
            accentColor: root.accent
            fontFamily: root.family
            onActivated: root.startGame("w")
          }

          MiniButton {
            width: (root.boardSize - Style.space(84)) / 2
            label: "Black"
            selected: root.playerColor === "b"
            enabled: !root.thinking
            textColor: root.foreground
            accentColor: root.accent
            fontFamily: root.family
            onActivated: root.startGame("b")
          }
        }

        // Board + promotion overlay
        Item {
          width: root.boardSize
          height: root.boardSize

          Rectangle {
            anchors.fill: parent
            radius: Style.space(5)
            color: "#3b3026"
            border.width: 1
            border.color: Util.alpha(root.foreground, 0.22)
          }

          Grid {
            id: boardGrid
            x: Style.space(4) + root.coordinateSize
            y: Style.space(4)
            width: root.boardGridSize
            height: root.boardGridSize
            columns: 8
            rows: 8
            clip: true

            Repeater {
              model: 64

              Rectangle {
                id: cell
                required property int index
                readonly property int bi: root.boardIndexFor(index)
                readonly property var piece: root.squares[bi]
                readonly property string sq: root.squareName(bi)

                width: root.squareSize
                height: root.squareSize
                color: ((Math.floor(index / 8) + index % 8) % 2 === 0)
                  ? root.lightSquare : root.darkSquare

                Rectangle {
                  anchors.fill: parent
                  visible: cell.sq === root.lastFrom || cell.sq === root.lastTo
                  color: Util.alpha(root.highlight, 0.30)
                }

                Rectangle {
                  anchors.fill: parent
                  visible: cell.sq === root.selected
                  color: Util.alpha(root.highlight, 0.55)
                }

                Rectangle {
                  anchors.fill: parent
                  visible: cell.sq === root.checkSquare
                  color: Util.alpha(root.danger, 0.45)
                }

                // Soft inset gives the two sides' pieces a crisp silhouette.
                Text {
                  anchors.centerIn: parent
                  visible: cell.piece !== null && cell.piece !== undefined
                  textFormat: Text.PlainText
                  text: cell.piece ? root.glyphs[cell.piece.type] : ""
                  color: cell.piece && cell.piece.color === "w" ? root.whitePiece : root.blackPiece
                  style: Text.Outline
                  styleColor: cell.piece && cell.piece.color === "w" ? root.blackPiece : root.whitePiece
                  font.family: root.family
                  font.pixelSize: Math.round(root.squareSize * 0.74)
                }

                Rectangle {
                  anchors.centerIn: parent
                  visible: root.targets[cell.sq] === true
                  width: cell.piece ? parent.width * 0.9 : parent.width * 0.3
                  height: width
                  radius: width / 2
                  color: cell.piece ? "transparent" : Util.alpha(root.foreground, 0.55)
                  border.width: cell.piece ? Style.space(3) : 0
                  border.color: Util.alpha(root.foreground, 0.55)
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.onSquare(cell.sq)
                }
              }
            }
          }

          Column {
            x: Style.space(4)
            y: Style.space(4)
            width: root.coordinateSize
            height: root.boardGridSize

            Repeater {
              model: 8
              Item {
                required property int index
                width: root.coordinateSize
                height: root.squareSize
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: root.flipped ? String(index + 1) : String(8 - index)
                  color: root.lightSquare
                  font.family: root.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }
          }

          Row {
            x: Style.space(4) + root.coordinateSize
            y: Style.space(4) + root.boardGridSize
            width: root.boardGridSize
            height: root.coordinateSize

            Repeater {
              model: 8
              Item {
                required property int index
                width: root.squareSize
                height: root.coordinateSize
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: String.fromCharCode((root.flipped ? 104 - index : 97 + index))
                  color: root.lightSquare
                  font.family: root.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }
          }

          Rectangle {
            anchors.fill: parent
            visible: root.promoting
            color: Util.alpha(root.surface, 0.88)

            Column {
              anchors.centerIn: parent
              spacing: Style.space(10)

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: "Promote to"
                color: root.foreground
                font.family: root.family
                font.pixelSize: Style.font.body
              }

              Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(8)

                Repeater {
                  model: ["q", "r", "b", "n"]

                  MiniButton {
                    required property string modelData
                    width: Style.space(46)
                    height: Style.space(46)
                    label: root.glyphs[modelData]
                    fontSize: Style.space(26)
                    textColor: root.foreground
                    accentColor: root.accent
                    fontFamily: root.family
                    onActivated: root.choosePromotion(modelData)
                  }
                }
              }
            }
          }
        }

        // Status
        Text {
          width: root.boardSize
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.status
          color: root.status.indexOf("check") >= 0 ? root.danger : Util.alpha(root.foreground, 0.75)
          font.family: root.family
          font.pixelSize: Style.font.bodySmall
        }

        // Controls
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(8)

          MiniButton {
            width: (root.boardSize - Style.space(16)) / 3
            label: "New"
            enabled: !root.thinking
            textColor: root.foreground
            accentColor: root.accent
            fontFamily: root.family
            onActivated: root.newGame()
          }

          MiniButton {
            width: (root.boardSize - Style.space(16)) / 3
            label: "Undo"
            textColor: root.foreground
            accentColor: root.accent
            fontFamily: root.family
            onActivated: root.undo()
          }

          MiniButton {
            width: (root.boardSize - Style.space(16)) / 3
            label: "Flip"
            textColor: root.foreground
            accentColor: root.accent
            fontFamily: root.family
            onActivated: root.flipped = !root.flipped
          }
        }
      }
    }
  }
}
