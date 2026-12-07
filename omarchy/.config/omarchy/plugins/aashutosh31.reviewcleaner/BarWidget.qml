import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Review Cleaner — a review-first disk cleanup widget.
//
// Scans are read-only and run through the bundled backend with Process, never
// through the bar's shell helper. Deleting only happens after the user opens
// the confirmation list and confirms it.
BarWidget {
  id: root
  moduleName: "aashutosh31.reviewcleaner"

  // ---- theme ----
  readonly property color surface: Commons.Color.popups.background
  readonly property color foreground: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.6)
  readonly property color danger: Commons.Color.urgent
  readonly property string family: root.bar ? root.bar.fontFamily : Style.font.family

  // ---- backend ----
  readonly property string backendPath: decodeURIComponent(
    Qt.resolvedUrl("scripts/cleaner-backend.sh").toString().replace("file://", ""))
  readonly property var tabs: [
    { key: "pacman", label: "Pacman Cache" },
    { key: "journal", label: "Journal" },
    { key: "trash", label: "Trash" },
    { key: "cache", label: "User Cache" }
  ]

  // Keep the cleanup command comfortably below the kernel's argument limit.
  // The backend enforces the same entry cap.
  readonly property int maxReviewedItems: 4096
  readonly property int maxCleanupCommandBytes: 1000000

  // ---- state ----
  property int activeTab: 0
  readonly property string categoryKey: tabs[activeTab] ? tabs[activeTab].key : "pacman"
  readonly property string categoryLabel: tabs[activeTab] ? tabs[activeTab].label : "Pacman Cache"

  property bool popupOpen: false
  readonly property bool opened: popupOpen

  property var dataCache: ({ pacman: null, journal: null, trash: null, cache: null })
  property var currentItems: []
  property real currentSize: 0
  property bool scanning: false
  property string scanError: ""
  property string scanCategory: ""
  property string pendingScan: ""

  property bool confirmOpen: false
  property bool cleaning: false
  property string cleanMessage: ""
  property string cleanError: ""

  // Snapshot of what the user is actually reviewing. The confirmation modal
  // renders this list and cleanup sends exactly this list, so anything added
  // after the modal opened is never touched.
  property var reviewItems: []
  property real reviewSize: 0
  property string reviewCategory: ""

  readonly property bool canReview: !scanning && scanError === "" && currentItems.length > 0

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The bar host routes summon/hide requests through these methods.
  function open() {
    popupOpen = true
  }

  function close() {
    if (cleaning) return
    confirmOpen = false
    popupOpen = false
  }

  function toggle() {
    if (popupOpen) close()
    else open()
  }

  function emptyCache() {
    return { pacman: null, journal: null, trash: null, cache: null }
  }

  function cacheSet(category, value) {
    var next = emptyCache()
    for (var i = 0; i < tabs.length; i++) {
      var key = tabs[i].key
      next[key] = dataCache[key]
    }
    next[category] = value
    dataCache = next
  }

  function showCategory(category) {
    category = category || categoryKey
    var cached = dataCache[category]
    if (cached) {
      currentItems = cached.items
      currentSize = Number(cached.size_bytes) || 0
      scanError = ""
      scanning = false
      return
    }
    currentItems = []
    currentSize = 0
    scanError = ""
    startScan(category)
  }

  // Switch tabs and scan explicitly. Reading categoryKey from inside the
  // change handler proved unreliable across QML engine versions, so the tab
  // button names its category instead of relying on the binding.
  function selectTab(index) {
    activeTab = index
    confirmOpen = false
    cleanMessage = ""
    cleanError = ""
    reviewItems = []
    reviewSize = 0
    reviewCategory = ""
    showCategory(tabs[index].key)
  }

  function startScan(category) {
    if (scanProcess.running) {
      if (scanCategory !== category) pendingScan = category
      return
    }
    scanCategory = category
    scanning = true
    scanError = ""
    // Assign the command directly rather than through a binding: a binding
    // can still hold the previous category when `running` flips, which made
    // the journal tab read the pacman result.
    scanProcess.command = ["bash", backendPath, "scan", category]
    scanProcess.running = true
  }

  function rescan() {
    if (scanProcess.running || cleaning) return
    var category = categoryKey
    cacheSet(category, null)
    currentItems = []
    currentSize = 0
    scanError = ""
    startScan(category)
  }

  function handleScan(category, exitCode, raw, stderrText) {
    scanning = false

    if (exitCode !== 0) {
      scanError = stderrText !== "" ? stderrText : "Could not read " + category + "."
      if (categoryKey === category) {
        currentItems = []
        currentSize = 0
      }
    } else {
      try {
        var parsed = JSON.parse(raw)
        var items = []
        if (parsed && Array.isArray(parsed.items)) {
          for (var i = 0; i < parsed.items.length; i++) {
            var item = parsed.items[i]
            if (!item || typeof item.path !== "string") continue
            var path = item.path
            if (path.length > 4096) continue
            items.push({
              path: path,
              size: Math.max(0, Number(item.size) || 0),
              ino: typeof item.ino === "string" ? item.ino : String(item.ino || "0"),
              tree: typeof item.tree === "string" ? item.tree : ""
            })
          }
        }
        items.sort(function(a, b) { return b.size - a.size })
        var result = {
          size_bytes: Math.max(0, Number(parsed && parsed.size_bytes) || 0),
          items: items
        }
        cacheSet(category, result)
        if (categoryKey === category) {
          currentItems = items
          currentSize = result.size_bytes
          scanError = ""
        }
      } catch (error) {
        scanError = "Could not parse cleanup data."
        if (categoryKey === category) {
          currentItems = []
          currentSize = 0
        }
      }
    }

    if (pendingScan !== "" && pendingScan !== category) {
      var next = pendingScan
      pendingScan = ""
      startScan(next)
    } else {
      pendingScan = ""
    }
  }

  function labelFor(category) {
    for (var i = 0; i < tabs.length; i++) {
      if (tabs[i].key === category) return tabs[i].label
    }
    return category
  }

  function openConfirmation() {
    if (!canReview || cleaning) return
    cleanError = ""
    cleanMessage = ""
    reviewItems = currentItems.slice()
    reviewSize = currentSize
    reviewCategory = categoryKey
    confirmOpen = true
  }

  function cancelConfirmation() {
    if (!cleaning) confirmOpen = false
  }

  function confirmCleanup() {
    if (cleaning) return
    if (reviewCategory === "pacman") {
      confirmOpen = false
      cleanMessage = "Pacman cleanup is report-only in v1. No files were deleted."
      return
    }

    // Trash and cache cleanup receive the reviewed snapshot as
    // path/size/inode/tree quadruplets. The backend verifies the full tree
    // fingerprint and deletes only the reviewed manifest, so a path added
    // after this list was built is never deleted.
    var args = ["bash", backendPath, "clean", reviewCategory]
    if (reviewCategory === "trash" || reviewCategory === "cache") {
      if (reviewItems.length > maxReviewedItems) {
        cleanError = "This review has too many entries to clean in one step (limit "
          + maxReviewedItems + "). Nothing was changed."
        return
      }
      var commandBytes = 0
      for (var i = 0; i < reviewItems.length; i++) {
        var item = reviewItems[i]
        var pathArg = String(item.path)
        var sizeArg = String(Math.max(0, Math.round(Number(item.size) || 0)))
        var inoArg = String(item.ino || "0")
        var treeArg = String(item.tree || "")
        args.push(pathArg)
        args.push(sizeArg)
        args.push(inoArg)
        args.push(treeArg)
        commandBytes += pathArg.length + sizeArg.length + inoArg.length + treeArg.length + 4
      }
      if (commandBytes > maxCleanupCommandBytes) {
        cleanError = "This review is too large to clean in one step. Nothing was changed."
        return
      }
    }

    cleaning = true
    cleanError = ""
    cleanMessage = ""
    cleanProcess.command = args
    cleanProcess.running = true
  }

  function handleClean(exitCode, raw, stderrText) {
    cleaning = false

    if (exitCode !== 0) {
      cleanError = stderrText !== "" ? stderrText : "Cleanup failed."
      return
    }

    var category = reviewCategory !== "" ? reviewCategory : categoryKey
    var freed = 0
    try {
      var parsed = JSON.parse(raw)
      freed = Math.max(0, Number(parsed && parsed.size_bytes) || 0)
    } catch (error) {
    }

    confirmOpen = false
    if (freed > 0) {
      cleanMessage = "Cleanup finished. Freed " + formatBytes(freed) + "."
      if (stderrText !== "") {
        cleanMessage += " Some reviewed entries were left in place."
      }
    } else if (stderrText !== "") {
      cleanMessage = "No reviewed items were removed."
    } else {
      cleanMessage = "Cleanup complete."
    }

    reviewItems = []
    reviewSize = 0
    reviewCategory = ""
    cacheSet(category, null)
    currentItems = []
    currentSize = 0
    startScan(category)
  }

  function formatBytes(bytes) {
    var value = Math.max(0, Number(bytes) || 0)
    if (value < 1024) return Math.round(value) + " B"
    var units = ["KB", "MB", "GB", "TB", "PB"]
    var index = -1
    do {
      value /= 1024
      index++
    } while (value >= 1024 && index < units.length - 1)
    var decimals = value >= 100 ? 0 : (value >= 10 ? 1 : 2)
    return value.toFixed(decimals) + " " + units[index]
  }

  onPopupOpenChanged: {
    if (!popupOpen) return
    dataCache = emptyCache()
    currentItems = []
    currentSize = 0
    scanError = ""
    cleanMessage = ""
    cleanError = ""
    confirmOpen = false
    reviewItems = []
    reviewSize = 0
    reviewCategory = ""
    showCategory(tabs[activeTab].key)
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰃢"
    tooltipText: "Review Cleaner"
    active: root.popupOpen
    onPressed: root.toggle()
  }

  Process {
    id: scanProcess
    stdout: StdioCollector {
      id: scanOut
      waitForEnd: true
    }
    stderr: StdioCollector {
      id: scanErr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      root.handleScan(root.scanCategory, exitCode, scanOut.text, scanErr.text.trim())
    }
  }

  Process {
    id: cleanProcess
    stdout: StdioCollector {
      id: cleanOut
      waitForEnd: true
    }
    stderr: StdioCollector {
      id: cleanErr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      root.handleClean(exitCode, cleanOut.text, cleanErr.text.trim())
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(520))
    contentHeight: popup.fittedContentHeight(mainColumn.implicitHeight, Style.space(620))

    Item {
      anchors.fill: parent

      Column {
        id: mainColumn
        width: parent.width
        spacing: Style.space(10)
        enabled: !root.confirmOpen

        Row {
          width: parent.width
          spacing: Style.space(10)

          Column {
            width: parent.width - refreshButton.width - Style.space(10)
            spacing: Style.space(2)

            Text {
              text: "Review Cleaner"
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.family
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Text {
              width: parent.width
              text: "See exactly what would be removed before anything is deleted."
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }
          }

          Button {
            id: refreshButton
            text: "Refresh"
            foreground: root.foreground
            enabled: !root.scanning && !root.cleaning
            onClicked: root.rescan()
          }
        }

        PanelSeparator { foreground: root.foreground }

        Row {
          id: tabRow
          width: parent.width
          spacing: Style.space(4)

          Repeater {
            model: root.tabs
            delegate: Button {
              required property var modelData
              required property int index

              width: (tabRow.width - Style.space(4) * (root.tabs.length - 1)) / root.tabs.length
              height: Style.space(34)
              text: modelData.label
              fontSize: Style.font.bodySmall
              selected: root.activeTab === index
              foreground: root.foreground
              onClicked: root.selectTab(index)
            }
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(8)

          Text {
            id: totalText
            text: root.formatBytes(root.currentSize)
            textFormat: Text.PlainText
            color: root.accent
            font.family: root.family
            font.pixelSize: Style.font.title
            font.bold: true
          }

          Text {
            id: freedLabel
            text: "would be freed"
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.family
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: totalText.verticalCenter
          }

          Item {
            width: Math.max(0, parent.width - totalText.width - freedLabel.width - countText.width
              - parent.spacing * 3)
            height: 1
          }

          Text {
            id: countText
            text: root.currentItems.length + (root.currentItems.length === 1 ? " item" : " items")
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.family
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: totalText.verticalCenter
          }
        }

        Text {
          width: parent.width
          visible: root.scanning
          text: "Scanning…"
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          width: parent.width
          visible: root.scanError !== ""
          text: root.scanError
          textFormat: Text.PlainText
          color: root.danger
          font.family: root.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width
          visible: root.cleanMessage !== ""
          text: root.cleanMessage
          textFormat: Text.PlainText
          color: root.accent
          font.family: root.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width
          visible: root.cleanError !== ""
          text: root.cleanError
          textFormat: Text.PlainText
          color: root.danger
          font.family: root.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
        }

        Item {
          width: parent.width
          // A tall empty list makes the card feel unfinished; keep it compact
          // when there is nothing to show.
          height: root.currentItems.length === 0 && !root.scanning
            ? Style.space(56) : Style.space(230)

          ListView {
            id: itemList
            anchors.fill: parent
            clip: true
            spacing: Style.space(4)
            model: root.currentItems
            delegate: Item {
              required property var modelData

              width: itemList.width
              height: itemRow.implicitHeight + Style.space(6)

              Row {
                id: itemRow
                width: parent.width
                spacing: Style.space(8)

                Text {
                  id: pathText
                  width: Math.max(0, parent.width - sizeText.implicitWidth - parent.spacing)
                  text: modelData.path
                  textFormat: Text.PlainText
                  color: root.foreground
                  font.family: root.family
                  font.pixelSize: Style.font.bodySmall
                  wrapMode: Text.WrapAnywhere
                }

                Text {
                  id: sizeText
                  text: root.formatBytes(modelData.size)
                  textFormat: Text.PlainText
                  color: root.dim
                  font.family: root.family
                  font.pixelSize: Style.font.caption
                }
              }
            }
          }

          Text {
            anchors.centerIn: parent
            visible: root.currentItems.length === 0 && !root.scanning && root.scanError === ""
            text: "Nothing to clean here."
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        Button {
          width: parent.width
          height: Style.space(44)
          text: "Review & Clean"
          fontSize: Style.font.subtitle
          foreground: root.accent
          background: Util.alpha(root.accent, 0.14)
          bordered: true
          enabled: root.canReview && !root.cleaning
          opacity: enabled ? 1 : 0.45
          onClicked: root.openConfirmation()
        }

        Text {
          width: parent.width
          text: root.categoryKey === "pacman"
            ? "Pacman cleanup is report-only in v1. This tab never deletes packages."
            : root.categoryKey === "journal"
              ? "After confirmation, a PolicyKit prompt authorizes journalctl --vacuum-size=50M. The preview is best-effort; journalctl has no true dry-run."
              : root.categoryKey === "trash"
                ? "Confirmation removes only the listed Trash entries and their .trashinfo records. Their full trees are verified against the reviewed snapshot; later changes are left alone."
                : "Confirmation removes only the listed top-level entries under ~/.cache, except ~/.cache/omarchy and ~/.cache/quickshell. Their full trees are verified against the reviewed snapshot; later changes are left alone."
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
        }
      }

      Rectangle {
        id: confirmOverlay
        anchors.fill: parent
        visible: root.confirmOpen
        color: Util.alpha(Commons.Color.background, 0.82)
        z: 100

        MouseArea {
          anchors.fill: parent
          onClicked: {}
        }

        BorderSurface {
          anchors.centerIn: parent
          width: Math.min(parent.width - Style.space(16), Style.space(460))
          height: Math.min(parent.height - Style.space(16),
            modalColumn.implicitHeight + Style.space(28))
          color: root.surface
          borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
          radius: Style.cornerRadius

          Column {
            id: modalColumn
            anchors.fill: parent
            anchors.margins: Style.space(14)
            spacing: Style.space(8)

            Text {
              text: "Confirm cleanup"
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Text {
              width: parent.width
              text: root.labelFor(root.reviewCategory) + " · "
                + root.formatBytes(root.reviewSize) + " · "
                + root.reviewItems.length
                + (root.reviewItems.length === 1 ? " item" : " items")
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Text {
              width: parent.width
              visible: root.reviewCategory === "pacman"
              text: "Pacman cleanup is report-only in v1. Confirming will not delete anything."
              textFormat: Text.PlainText
              color: root.danger
              font.family: root.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Text {
              width: parent.width
              visible: root.reviewCategory === "journal"
              text: "This requests PolicyKit authorization, then runs journalctl --vacuum-size=50M to remove archived journals. Active journals remain in use; cancel or deny the prompt to leave them unchanged."
              textFormat: Text.PlainText
              color: root.danger
              font.family: root.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Text {
              width: parent.width
              visible: root.reviewCategory === "trash"
              text: "Only the exact Trash entries listed below and their .trashinfo records will be removed. Each entry's full tree (paths, types, sizes, inodes, and timestamps) is verified against the reviewed snapshot; anything added or changed after this list was built is left alone."
              textFormat: Text.PlainText
              color: root.danger
              font.family: root.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Text {
              width: parent.width
              visible: root.reviewCategory === "cache"
              text: "Only the exact top-level ~/.cache entries listed below will be removed. omarchy and quickshell are never included. Each entry's full tree (paths, types, sizes, inodes, and timestamps) is verified against the reviewed snapshot; anything added or changed after this list was built is left alone."
              textFormat: Text.PlainText
              color: root.danger
              font.family: root.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            ListView {
              id: confirmList
              width: parent.width
              height: Math.min(contentHeight, Style.space(220))
              clip: true
              spacing: Style.space(4)
              model: root.reviewItems
              delegate: Item {
                required property var modelData

                width: confirmList.width
                height: confirmRow.implicitHeight + Style.space(6)

                Row {
                  id: confirmRow
                  width: parent.width
                  spacing: Style.space(8)

                  Text {
                    width: Math.max(0, parent.width - confirmSize.implicitWidth - parent.spacing)
                    text: modelData.path
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.family: root.family
                    font.pixelSize: Style.font.bodySmall
                    wrapMode: Text.WrapAnywhere
                  }

                  Text {
                    id: confirmSize
                    text: root.formatBytes(modelData.size)
                    textFormat: Text.PlainText
                    color: root.dim
                    font.family: root.family
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }

            Text {
              width: parent.width
              visible: root.cleanError !== ""
              text: root.cleanError
              textFormat: Text.PlainText
              color: root.danger
              font.family: root.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Item {
                width: Math.max(0, parent.width - cancelButton.width - confirmButton.width
                  - parent.spacing * 2)
                height: 1
              }

              Button {
                id: cancelButton
                text: "Cancel"
                foreground: root.foreground
                enabled: !root.cleaning
                onClicked: root.cancelConfirmation()
              }

              Button {
                id: confirmButton
                text: root.reviewCategory === "pacman"
                  ? "Close"
                  : (root.cleaning ? "Cleaning…" : "Confirm cleanup")
                foreground: root.reviewCategory === "pacman" ? root.foreground : root.danger
                background: root.reviewCategory === "pacman"
                  ? "transparent"
                  : Util.alpha(root.danger, 0.14)
                bordered: root.reviewCategory !== "pacman"
                enabled: !root.cleaning
                onClicked: root.confirmCleanup()
              }
            }
          }
        }
      }
    }
  }
}
