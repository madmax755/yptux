import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// yptux keeps its state in $XDG_RUNTIME_DIR/yptux.json and is driven through
// yptuxctl. Nothing here polls: the file is watched, and a clock runs only
// while the timer does (once a minute for the bar, once a second for the panel).
Panel {
  id: root
  moduleName: "yptux.timer"
  ipcTarget: "yptux.timer"

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  // Not Qt.darker, which makes text stand out more on a light theme.
  readonly property color dim: Util.alpha(foreground, 0.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // ---- state
  property double now: Date.now()
  readonly property var parsed: Model.parse(statusFile.text)
  // A crash leaves the file behind; its process tells.
  property bool alive: false
  readonly property var status: alive ? parsed : null
  readonly property string timerState: status ? status.state : "idle"
  readonly property bool ready: !!status && status.signedIn
  readonly property real live: Model.since(status, now)
  readonly property real elapsed: status ? status.elapsed + live : 0
  readonly property real today: status ? status.today + live : 0
  readonly property real goalProgress: status && status.goal > 0 ? Math.min(1, today / status.goal) : 0
  readonly property var subjects: ready ? status.subjects : []

  readonly property string barTime: {
    var label = setting("label", "session")
    if (label === "none" || !ready) return ""
    if (label === "today") return Model.short(today)
    return timerState === "idle" ? "" : Model.short(elapsed)
  }
  readonly property string barLabel: vertical ? ""
    : (setting("showSubject", false) === true && timerState !== "idle"
      ? (Model.text(status.subject, 24) + " " + barTime).trim() : barTime)
  readonly property bool vertical: bar ? bar.vertical : false

  readonly property string note: {
    if (!ready) return ""
    if (status.stuck > 0) return strings.tn("note.stuck", status.stuck).arg(Commons.I18n.formatNumber(status.stuck))
    if (!status.online) return strings.t("note.offline")
    if (status.pending > 0) return strings.tn("note.pending", status.pending).arg(Commons.I18n.formatNumber(status.pending))
    return status.elsewhere ? strings.t("note.elsewhere") : ""
  }

  WatchedFile {
    id: statusFile
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/yptux.json"
  }

  FileView {
    id: process
    path: root.parsed ? "/proc/" + root.parsed.pid + "/comm" : ""
    preload: false
    blockAllReads: true
    printErrors: false
  }

  // Added as a plugin on its own, the widget has no app behind it yet.
  property bool installed: true
  Process {
    id: lookup
    command: ["sh", "-c", "command -v yptuxctl"]
    onExited: function(code) { root.installed = code === 0 }
  }

  function refresh() {
    lookup.running = true
    process.reload()
    alive = !!parsed && process.text().trim() === "yptux"
    now = Date.now()
  }

  onParsedChanged: Qt.callLater(refresh)
  Component.onCompleted: refresh()

  Timer {
    // Lands just after the minute turns over.
    interval: root.opened ? 1000 : Math.max(1, 60 - Math.floor((root.setting("label", "session") === "today" ? root.today : root.elapsed) % 60)) * 1000
    running: root.timerState === "running" || (root.opened && !!root.status && !!root.status.pomodoro)
    repeat: true
    onTriggered: root.refresh()
  }

  // Omarchy's lock screen is not announced anywhere yptux itself could hear.
  readonly property bool locked: bar && "sessionLocked" in bar ? bar.sessionLocked === true : false
  onLockedChanged: if (locked && timerState === "running" && status.pauseOnLock) control(["lock"])

  function control(args) { Util.execArgv(["yptuxctl"].concat(args)) }
  function showInstall() { Util.execArgv(["xdg-open", "https://github.com/madmax755/yptux#install"]); close() }
  function toggleTimer() { control(["toggle"]) }
  function stopTimer() { if (timerState !== "idle") control(["stop"]) }
  function openApp() {
    if (!installed) return showInstall()
    control(["show"])
    close()
  }
  function openMini() { control(["mini"]); close() }

  // The subject under way pauses and resumes; any other takes over.
  function pick(index) {
    var subject = subjects[index]
    if (!subject) return
    if (timerState !== "idle" && subject.id === status.active) toggleTimer()
    else control(["start", String(subject.id)])
  }

  // ---- keyboard
  property int cursor: 0
  onSubjectsChanged: cursor = Math.max(0, Math.min(cursor, subjects.length - 1))

  function activate() {
    if (!ready) openApp()
    else pick(cursor)
  }

  function moveCursor(step) {
    cursor = Math.max(0, Math.min(subjects.length - 1, cursor + step))
    if (panel.loadedContent) panel.loadedContent.reveal(cursor)
  }

  onOpenedChanged: {
    refresh()
    if (!opened || !ready) return
    var wanted = timerState === "idle" ? status.last : status.active
    cursor = Math.max(0, subjects.findIndex(function(s) { return s.id === wanted }))
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.reveal(root.cursor) })
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.timerState === "running" ? "󱎫" : (root.timerState === "paused" ? "󱫞" : "󰔛")
    labelText: root.barLabel
    dimmed: root.timerState !== "running"
    // The tooltip's text format is not ours to set, so subject names go in
    // without anything that could read as markup.
    tooltipText: {
      if (!root.status) return strings.t(root.installed ? "notRunning" : "notInstalled")
      if (!root.ready) return strings.t(root.status.restoring ? "restoring" : "signedOut")
      if (root.timerState === "idle") return strings.t("tooltip.idle").arg(Model.short(root.today))
      return strings.t("tooltip." + root.timerState)
        .arg(root.status.subject.replace(/[<>&]/g, "")).arg(Model.short(root.elapsed)).arg(Model.short(root.today))
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.toggleTimer()
      else if (mouseButton === Qt.MiddleButton) root.openApp()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      implicitHeight: head.height + (list.visible ? list.anchors.topMargin + list.contentHeight : 0)

      function reveal(index) { list.positionViewAtIndex(index, ListView.Contain) }

      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveCursor(dy) }
      onActivateRequested: root.activate()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(key) {
        key = key.toLowerCase()
        if (key === "p") root.toggleTimer()
        else if (key === "s") root.stopTimer()
        else if (key === "o") root.openApp()
        else if (key === "m") root.openMini()
      }

      Column {
        id: head
        width: parent.width
        spacing: Style.space(12)

        PanelHero {
          title: root.timerState === "idle" ? strings.t("title") : root.status.subject
          meta: {
            if (!root.status) return strings.t(root.installed ? "notRunning" : "notInstalled")
            if (!root.ready) return strings.t(root.status.restoring ? "restoring" : "signedOut")
            return root.status.goal > 0
              ? strings.t("meta.today").arg(Model.short(root.today)).arg(Model.short(root.status.goal))
              : strings.t("meta.todayNoGoal").arg(Model.short(root.today))
          }
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconComponent: GoalRing {}
          trailingControl: Row {
            visible: root.ready
            spacing: Style.space(4)

            HeroAction {
              iconText: root.timerState === "running" ? "󰏤" : "󰐊"
              tooltipText: strings.t(root.timerState === "running" ? "action.pause"
                : (root.timerState === "paused" ? "action.resume" : "action.start"))
              onClicked: root.toggleTimer()
            }
            HeroAction {
              visible: root.timerState !== "idle"
              iconText: "󰓛"
              tooltipText: strings.t("action.stop")
              onClicked: root.stopTimer()
            }
          }
        }

        Item {
          visible: root.timerState !== "idle"
          width: parent.width
          implicitHeight: clock.implicitHeight

          Label {
            id: clock
            text: Model.long(root.elapsed)
            font.pixelSize: Math.round(Style.font.displayLarge * 1.3)
            font.bold: true
            opacity: root.timerState === "running" ? 1 : 0.5
            Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
          }
          Label {
            visible: !!root.status && !!root.status.pomodoro
            anchors.right: parent.right
            anchors.baseline: clock.baseline
            color: root.dim
            text: visible ? strings.t("pomodoro." + root.status.pomodoro.phase)
              .arg(Model.countdown(Model.pomodoroLeft(root.status, root.now))) : ""
          }
        }

        Label {
          visible: root.note !== ""
          width: parent.width
          wrapMode: Text.WordWrap
          text: root.note
          color: !!root.status && root.status.stuck > 0 ? root.urgent : root.dim
          font.pixelSize: Style.font.bodySmall
        }

        Button {
          visible: !root.ready && !(root.status && root.status.restoring)
          width: parent.width
          bordered: true
          hasCursor: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          text: strings.t(root.status ? "action.signIn" : (root.installed ? "action.launch" : "action.install"))
          onClicked: root.openApp()
        }

        PanelSeparator { visible: root.ready; foreground: root.foreground }

        Item {
          visible: root.ready
          width: parent.width
          implicitHeight: openButton.implicitHeight

          PanelSectionHeader {
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("subjects")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }
          Row {
            anchors.right: parent.right
            spacing: Style.space(2)
            HeroAction {
              iconText: "󰹙"
              fontSize: Style.font.icon
              tooltipText: strings.t("action.mini")
              onClicked: root.openMini()
            }
            HeroAction {
              id: openButton
              iconText: "󰏌"
              fontSize: Style.font.icon
              tooltipText: strings.t("action.open")
              onClicked: root.openApp()
            }
          }
        }

        Label {
          visible: root.ready && root.subjects.length === 0
          width: parent.width
          wrapMode: Text.WordWrap
          text: strings.t("noSubjects")
          color: root.dim
        }
      }

      ListView {
        id: list
        visible: root.subjects.length > 0
        anchors { top: head.bottom; topMargin: Style.space(4); left: parent.left; right: parent.right; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        // By count, so the rows stay put while their times change.
        model: root.subjects.length

        delegate: CursorSurface {
          id: row
          required property int index
          readonly property var subject: root.subjects[index] || ({ id: -1, title: "", color: "", today: 0 })
          readonly property bool active: root.timerState !== "idle" && subject.id === root.status.active

          width: ListView.view.width
          implicitHeight: name.implicitHeight + Style.space(12)
          foreground: root.foreground
          hasCursor: root.cursor === index
          current: active

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: root.cursor = row.index
            onClicked: root.pick(row.index)
          }

          Rectangle {
            id: dot
            anchors { left: parent.left; leftMargin: Style.space(10); verticalCenter: parent.verticalCenter }
            width: Style.space(8)
            height: width
            radius: width / 2
            color: row.subject.color || root.dim
          }
          Label {
            id: name
            anchors { left: dot.right; leftMargin: Style.space(10); right: time.left; rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
            text: row.subject.title
            font.bold: row.active
          }
          Label {
            id: time
            anchors { right: parent.right; rightMargin: Style.space(10); verticalCenter: parent.verticalCenter }
            readonly property real total: row.subject.today + (row.active ? root.live : 0)
            text: Model.short(total)
            color: total > 0 ? root.foreground : root.dim
          }
        }
      }
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component HeroAction: PanelActionButton {
    foreground: root.foreground
    fontFamily: root.fontFamily
    fontSize: Style.font.iconLarge
  }

  // Today against the daily goal.
  component GoalRing: Item {
    implicitWidth: Math.round(Style.font.display * 1.4)
    implicitHeight: implicitWidth

    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      Arc { sweep: 360; strokeColor: Util.alpha(root.foreground, 0.15) }
      Arc { sweep: 360 * root.goalProgress; strokeColor: Commons.Color.accent }
    }
    Label {
      anchors.centerIn: parent
      text: root.timerState === "running" ? "󱎫" : (root.timerState === "paused" ? "󱫞" : "󰔛")
      font.pixelSize: Style.font.icon
    }
  }

  component Arc: ShapePath {
    id: arc
    property real sweep: 0
    readonly property real size: Math.round(Style.font.display * 1.4)
    fillColor: "transparent"
    strokeWidth: Style.space(3)
    capStyle: ShapePath.FlatCap
    PathAngleArc {
      centerX: arc.size / 2; centerY: arc.size / 2
      radiusX: (arc.size - arc.strokeWidth) / 2; radiusY: radiusX
      startAngle: -90
      sweepAngle: arc.sweep
    }
  }
}
