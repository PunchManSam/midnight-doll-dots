import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BarModel.js" as BarModel

Item {
  id: root

  // The omarchy-shell host injects omarchyPath from OMARCHY_PATH.
  property string omarchyPath: ""
  // Injected by the host shell so bar slots can resolve enabled widgets.
  property var barWidgetRegistry: null
  // Injected by the host shell every time shell.json is reloaded. Holds the
  // `bar:` subtree: position, centerAnchor, layout. The host owns file IO;
  // the bar just renders whatever it's handed. The bar font follows the
  // OS-level fontconfig monospace binding — it is not stored in shell.json.
  property var barConfig: fallbackBarConfig
  // Injected by the host shell. Used for shell-wide actions such as opening
  // settings and persisting inline widget state.
  property var shell: null
  // Manifest for the active bar option. Present for custom bars and useful for
  // diagnostics; the built-in bar does not otherwise need it.
  property var manifest: null
  // Mirrors the on-disk `bar-off` flag so the user can hide the bar without
  // killing the entire shell. Hidden panels stay mapped but park off-screen
  // without an exclusion zone; updated by the FileView watcher further down.
  property bool barHidden: false
  onBarHiddenChanged: {
    if (root.appIsFullscreen) {
      root.fullscreenBarsRevealed = !root.barHidden
    } else {
      root.fullscreenBarsRevealed = false
    }
    root.triggerFullscreenSync()
  }

  property string home: Quickshell.env("HOME")
  readonly property string midnightThemeDir: root.home + "/.config/omarchy/themes/midnight-doll"

  property bool appIsFullscreen: false
  property bool fullscreenBarsRevealed: false
  property bool autoHiddenByFullscreen: false
  readonly property bool fullscreenIndicatorVisible: root.appIsFullscreen && root.fullscreenBarsRevealed && !root.barHidden
  property bool fullscreenModeActive: root.fullscreenIndicatorVisible

  Timer {
    id: fullscreenSyncDebounceTimer
    interval: 80
    repeat: false
    onTriggered: root.syncLiveFullscreenState()
  }

  function triggerFullscreenSync() {
    fullscreenSyncDebounceTimer.restart()
  }

  function syncLiveFullscreenState() {
    var ws = Hyprland.focusedWorkspace
    var fs = ws ? Boolean(ws.hasFullscreen) : false
    if (!fs && Hyprland.toplevels && Hyprland.toplevels.values) {
      for (var i = 0; i < Hyprland.toplevels.values.length; i++) {
        var t = Hyprland.toplevels.values[i]
        if (t && t.workspace && t.workspace.id === (ws ? ws.id : -1)) {
          var ipc = t.lastIpcObject
          if (ipc && (ipc.fullscreen > 0 || ipc.fullscreenClient > 0)) {
            fs = true
            break
          }
        }
      }
    }

    if (root.appIsFullscreen !== fs) {
      root.appIsFullscreen = fs
    }

    if (!fs) {
      root.fullscreenBarsRevealed = false
      if (root.autoHiddenByFullscreen) {
        root.autoHiddenByFullscreen = false
        root.run("omarchy-toggle bar-off off")
      }
    } else {
      if (!root.barHidden && !root.fullscreenBarsRevealed && !root.autoHiddenByFullscreen) {
        root.autoHiddenByFullscreen = true
        root.run("omarchy-toggle bar-off on")
      }
    }

    root.updateCornerWindowState()
  }
  FileView {
    id: currentThemeFile
    path: root.home + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onLoaded: root.activeTheme = String(text() || "").trim()
    onFileChanged: reload()
  }
  property string activeTheme: "midnight-doll"
  property string hudTitle: "MIDNIGHT-DOLL"
  property string hudSubtitle: "HUD"
  property string hudCommand: "omarchy-launch-or-focus-tui btop"
  readonly property string effectiveHudCommand: (root.midnightConfig && root.midnightConfig.hudCommand !== undefined) ? String(root.midnightConfig.hudCommand) : root.hudCommand
  property color secondaryColor: "#bb9af7"
  property string menuIcon: "󰚌"

  function hudTooltipText() {
    if (!root.effectiveHudCommand || root.effectiveHudCommand.trim() === "") return ""
    if (root.effectiveHudCommand.indexOf("btop") !== -1) return "Activity Monitor (btop)"
    return "Run: " + root.effectiveHudCommand
  }
  readonly property bool isMidnightDoll: true
  onIsMidnightDollChanged: applyBarConfig()
  readonly property string midnightShortcutsPath: root.midnightThemeDir + "/midnight-shortcuts.json"
  property var midnightShortcutsList: []
  FileView {
    id: midnightShortcutsFile
    path: root.midnightShortcutsPath
    watchChanges: true
    printErrors: false
    atomicWrites: true
    onLoaded: root.parseMidnightShortcuts(text())
    onFileChanged: reload()
  }
  function parseMidnightShortcuts(raw) {
    try {
      var parsed = JSON.parse(String(raw || "[]"))
      if (Array.isArray(parsed)) {
        midnightShortcutsList = parsed
        return
      }
    } catch (e) {
      console.warn("parseMidnightShortcuts error", e)
    }
    midnightShortcutsList = []
  }
  function saveMidnightShortcuts(list) {
    midnightShortcutsList = list
    midnightShortcutsFile.setText(JSON.stringify(list, null, 2) + "\n")
  }
  property bool midnightShortcutEditorOpen: false
  property bool midnightThemeCenterOpen: false

  readonly property string midnightConfigPath: root.midnightThemeDir + "/midnight-config.json"
  property var midnightConfig: ({
    sideBarEnabled: true,
    sideBarPosition: "left",
    primaryAccent: "#ff51c5",
    secondaryAccent: "#bb9af7",
    barOpacity: 1.0,
    menuIcon: "󰚌",
    menuIconColor: "primary",
    hudTitle: "MIDNIGHT-DOLL",
    hudTitleColor: "secondary",
    hudSubtitle: "HUD",
    hudSubtitleColor: "primary",
    hudCommand: "omarchy-launch-or-focus-tui btop",
    hudMeters: ({
      cpu: true,
      fan: true,
      ram: true,
      dsk: true,
      conns: true,
      net: true
    }),
    barActions: ({})
  })

  readonly property var defaultBarActions: ({
    visualizer: {
      click: root.midnightThemeDir + "/bin/launch-cliamp.sh",
      rightClick: root.midnightThemeDir + "/bin/launch-audio-tool.sh",
      scrollUp: "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+",
      scrollDown: "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"
    },
    sysHud: {
      click: "omarchy-launch-or-focus-tui btop",
      rightClick: "omarchy-launch-or-focus-tui --app-id=TUI.float " + root.midnightThemeDir + "/bin/launch-comms.sh",
      scrollUp: "",
      scrollDown: ""
    },
    comms: {
      click: "omarchy-launch-or-focus-tui --app-id=TUI.float " + root.midnightThemeDir + "/bin/launch-comms.sh",
      rightClick: "",
      scrollUp: "",
      scrollDown: ""
    },
    menu: {
      click: "",
      rightClick: "xdg-terminal-exec",
      scrollUp: "",
      scrollDown: ""
    },
    clock: {
      click: "",
      rightClick: "",
      scrollUp: "",
      scrollDown: ""
    },
    notifications: {
      click: "",
      rightClick: "",
      scrollUp: "",
      scrollDown: ""
    }
  })

  readonly property var barActions: (root.midnightConfig && root.midnightConfig.barActions) ? root.midnightConfig.barActions : ({})

  function getBarAction(elementKey, actionType) {
    if (root.midnightConfig && root.midnightConfig.barActions &&
        root.midnightConfig.barActions[elementKey] &&
        root.midnightConfig.barActions[elementKey][actionType] !== undefined &&
        root.midnightConfig.barActions[elementKey][actionType] !== "") {
      return String(root.midnightConfig.barActions[elementKey][actionType])
    }
    if (root.defaultBarActions && root.defaultBarActions[elementKey] &&
        root.defaultBarActions[elementKey][actionType] !== undefined) {
      return String(root.defaultBarActions[elementKey][actionType])
    }
    return ""
  }

  function getRawBarAction(elementKey, actionType) {
    if (root.midnightConfig && root.midnightConfig.barActions &&
        root.midnightConfig.barActions[elementKey] &&
        root.midnightConfig.barActions[elementKey][actionType] !== undefined) {
      return String(root.midnightConfig.barActions[elementKey][actionType])
    }
    return ""
  }

  function saveBarActionMatrix(actionsMap) {
    var cfg = Object.assign({}, root.midnightConfig, { barActions: actionsMap })
    root.saveMidnightConfig(cfg)
  }

  function resetBarActionsToDefault() {
    var cfg = Object.assign({}, root.midnightConfig)
    delete cfg.barActions
    root.saveMidnightConfig(cfg)
  }

  readonly property var hudMeters: (root.midnightConfig && root.midnightConfig.hudMeters) ? root.midnightConfig.hudMeters : ({
    cpu: true, fan: true, ram: true, dsk: true, conns: true, net: true
  })
  readonly property bool hudMeterCpu: root.hudMeters.cpu !== false
  readonly property bool hudMeterFan: root.hudMeters.fan !== false
  readonly property bool hudMeterRam: root.hudMeters.ram !== false
  readonly property bool hudMeterDsk: root.hudMeters.dsk !== false
  readonly property bool hudMeterConns: root.hudMeters.conns !== false
  readonly property bool hudMeterNet: root.hudMeters.net !== false

  function isHudMeterEnabled(meterKey) {
    if (root.hudMeters && root.hudMeters[meterKey] !== undefined) {
      return Boolean(root.hudMeters[meterKey])
    }
    return true
  }

  function toggleHudMeter(meterKey) {
    var current = Object.assign({
      cpu: true, fan: true, ram: true, dsk: true, conns: true, net: true
    }, root.hudMeters || {})
    current[meterKey] = !current[meterKey]
    var cfg = Object.assign({}, root.midnightConfig, { hudMeters: current })
    root.saveMidnightConfig(cfg)
  }

  function setHudMetersPreset(preset) {
    var meters = { cpu: true, fan: true, ram: true, dsk: true, conns: true, net: true }
    if (preset === "all") {
      meters = { cpu: true, fan: true, ram: true, dsk: true, conns: true, net: true }
    } else if (preset === "hardware") {
      meters = { cpu: true, fan: true, ram: true, dsk: true, conns: false, net: false }
    } else if (preset === "network") {
      meters = { cpu: false, fan: false, ram: false, dsk: false, conns: true, net: true }
    } else if (preset === "minimal") {
      meters = { cpu: true, fan: false, ram: true, dsk: false, conns: false, net: false }
    }
    var cfg = Object.assign({}, root.midnightConfig, { hudMeters: meters })
    root.saveMidnightConfig(cfg)
  }

  readonly property bool sideBarEnabled: (root.midnightConfig && root.midnightConfig.sideBarEnabled !== undefined) ? root.midnightConfig.sideBarEnabled : true
  readonly property string sideBarPosition: (root.midnightConfig && root.midnightConfig.sideBarPosition) ? root.midnightConfig.sideBarPosition : "left"
  readonly property real configuredBarOpacity: (root.midnightConfig && root.midnightConfig.barOpacity !== undefined) ? Number(root.midnightConfig.barOpacity) : 1.0
  readonly property real barOpacity: root.transparent ? 0.0 : root.configuredBarOpacity

  function resolveHudColor(mode, fallback) {
    if (!mode || mode === "primary") {
      return (root.midnightConfig && root.midnightConfig.primaryAccent) ? root.midnightConfig.primaryAccent : Commons.Color.accent
    }
    if (mode === "secondary") {
      return (root.midnightConfig && root.midnightConfig.secondaryAccent) ? root.midnightConfig.secondaryAccent : root.secondaryColor
    }
    if (mode === "white") return "#ffffff"
    if (typeof mode === "string" && mode.charAt(0) === "#") return mode
    return fallback || Commons.Color.accent
  }

  readonly property string effectiveMenuIcon: (root.midnightConfig && root.midnightConfig.menuIcon !== undefined) ? String(root.midnightConfig.menuIcon) : root.menuIcon
  readonly property string effectiveMenuIconColor: (root.midnightConfig && root.midnightConfig.menuIconColor) ? String(root.midnightConfig.menuIconColor) : "primary"
  readonly property color resolvedMenuIconColor: root.resolveHudColor(root.effectiveMenuIconColor, Commons.Color.accent)

  readonly property string effectiveHudTitle: (root.midnightConfig && root.midnightConfig.hudTitle !== undefined) ? String(root.midnightConfig.hudTitle) : root.hudTitle
  readonly property string effectiveHudTitleColor: (root.midnightConfig && root.midnightConfig.hudTitleColor) ? String(root.midnightConfig.hudTitleColor) : "secondary"
  readonly property color resolvedHudTitleColor: root.resolveHudColor(root.effectiveHudTitleColor, root.secondaryColor)

  readonly property string effectiveHudSubtitle: (root.midnightConfig && root.midnightConfig.hudSubtitle !== undefined) ? String(root.midnightConfig.hudSubtitle) : root.hudSubtitle
  readonly property string effectiveHudSubtitleColor: (root.midnightConfig && root.midnightConfig.hudSubtitleColor) ? String(root.midnightConfig.hudSubtitleColor) : "primary"
  readonly property color resolvedHudSubtitleColor: root.resolveHudColor(root.effectiveHudSubtitleColor, Commons.Color.accent)

  // Live telemetry metrics mirrored for previews and HUD consumers
  property int liveCpuVal: 24
  property int liveCpuTemp: 48
  property int liveMemVal: 38
  property string liveMemGb: "6.2G"
  property int liveDskVal: 45

  function saveHudBranding(icon, iconColor, title, titleColor, sub, subColor) {
    var cfg = Object.assign({}, root.midnightConfig, {
      menuIcon: icon !== undefined ? icon : root.effectiveMenuIcon,
      menuIconColor: iconColor !== undefined ? iconColor : root.effectiveMenuIconColor,
      hudTitle: title !== undefined ? title : root.effectiveHudTitle,
      hudTitleColor: titleColor !== undefined ? titleColor : root.effectiveHudTitleColor,
      hudSubtitle: sub !== undefined ? sub : root.effectiveHudSubtitle,
      hudSubtitleColor: subColor !== undefined ? subColor : root.effectiveHudSubtitleColor
    })
    root.saveMidnightConfig(cfg)
  }

  function resetHudBrandingDefaults() {
    var cfg = Object.assign({}, root.midnightConfig, {
      menuIcon: root.menuIcon,
      menuIconColor: "primary",
      hudTitle: root.hudTitle,
      hudTitleColor: "secondary",
      hudSubtitle: root.hudSubtitle,
      hudSubtitleColor: "primary",
      hudCommand: root.hudCommand,
      hudMeters: ({
        cpu: true, fan: true, ram: true, dsk: true, conns: true, net: true
      })
    })
    root.saveMidnightConfig(cfg)
  }

  function setBarOpacity(val) {
    val = Math.max(0.0, Math.min(1.0, Math.round(val * 100) / 100))
    var cfg = Object.assign({}, root.midnightConfig, { barOpacity: val })
    root.saveMidnightConfig(cfg)
    if (val === 0.0) {
      if (!root.requestedTransparent) root.setRequestedTransparency(true)
    } else {
      if (root.requestedTransparent) root.setRequestedTransparency(false)
    }
  }

  FileView {
    id: midnightConfigFile
    path: root.midnightConfigPath
    watchChanges: true
    printErrors: false
    atomicWrites: true
    onLoaded: root.parseMidnightConfig(text())
    onFileChanged: reload()
  }

  function parseMidnightConfig(raw) {
    try {
      if (raw && raw.trim().length > 0) {
        var parsed = JSON.parse(String(raw))
        if (parsed && typeof parsed === "object") {
          var updated = Object.assign({
            sideBarEnabled: true,
            sideBarPosition: "left",
            primaryAccent: "#ff51c5",
            secondaryAccent: "#bb9af7",
            barOpacity: 1.0,
            menuIcon: root.menuIcon,
            menuIconColor: "primary",
            hudTitle: root.hudTitle,
            hudTitleColor: "secondary",
            hudSubtitle: root.hudSubtitle,
            hudSubtitleColor: "primary",
            hudCommand: root.hudCommand,
            hudMeters: ({
              cpu: true,
              fan: true,
              ram: true,
              dsk: true,
              conns: true,
              net: true
            })
          }, parsed)
          if (parsed.hudMeters && typeof parsed.hudMeters === "object") {
            updated.hudMeters = Object.assign({
              cpu: true, fan: true, ram: true, dsk: true, conns: true, net: true
            }, parsed.hudMeters)
          }
          if (parsed.barActions && typeof parsed.barActions === "object") {
            updated.barActions = parsed.barActions
          }
          midnightConfig = updated
          return
        }
      }
    } catch (e) {
      console.warn("parseMidnightConfig error", e)
    }
  }

  function saveMidnightConfig(cfg) {
    midnightConfig = cfg
    midnightConfigFile.setText(JSON.stringify(cfg, null, 2) + "\n")
  }

  function isWidgetInLayout(widgetId) {
    if (!root.barConfig || !root.barConfig.layout) return false
    var regions = ["left", "center", "right", "midnightRight", "status"]
    for (var r = 0; r < regions.length; r++) {
      var list = root.barConfig.layout[regions[r]]
      if (Array.isArray(list)) {
        for (var i = 0; i < list.length; i++) {
          if (list[i] && list[i].id === widgetId) return true
        }
      }
    }
    return false
  }

  function toggleBarWidget(widgetId, defaultRegion) {
    if (!root.shell || typeof root.shell.mutateShellConfig !== "function") return
    root.shell.mutateShellConfig(function(config) {
      if (!config.bar || !config.bar.layout) return
      var found = false
      var regions = Object.keys(config.bar.layout)
      for (var r = 0; r < regions.length; r++) {
        var list = config.bar.layout[regions[r]]
        if (Array.isArray(list)) {
          for (var i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === widgetId) {
              list.splice(i, 1)
              found = true
              break
            }
          }
          if (found) break
        }
      }
      if (!found) {
        var targetRegion = defaultRegion || "center"
        if (!Array.isArray(config.bar.layout[targetRegion])) {
          config.bar.layout[targetRegion] = []
        }
        config.bar.layout[targetRegion].push({ id: widgetId })
      }
    })
  }

  function restoreMidnightDollDefaults() {
    if (!root.shell || typeof root.shell.mutateShellConfig !== "function") return
    root.shell.mutateShellConfig(function(config) {
      if (!config.bar) config.bar = {}
      config.bar.layout = {
        "left": [
          { "id": "omarchy.menu" },
          { "id": "midnight-doll.notifications" },
          { "id": "omarchy.workspaces" }
        ],
        "center": [
          { "id": "omarchy.indicators" },
          { "id": "omarchy.elsewhen", "zones": "Eastern|US/Eastern, London|Europe/London, Dubai|Asia/Dubai, Tokyo|Asia/Tokyo, Los Angeles|America/Los_Angeles" },
          { "dateFormat": "full", "format": "dddd HH:mm:ss", "formatAlt": "d MMMM 'W'ww yyyy", "id": "omarchy.clock", "precision": true, "timeFormat": "24h", "verticalFormat": "HH\n—\nmm" },
          { "id": "omarchy.weather" },
          { "id": "omarchy.system-update" }
        ],
        "midnightRight": [
          { "id": "midnight-doll.sys-hud" },
          { "id": "midnight-doll.visualizer" }
        ],
        "right": [
          { "id": "omarchy.keyboard-layout" },
          { "id": "omarchy.tray" },
          { "id": "omarchy.agents", "providers": { "antigravity": { "enabled": true }, "claude": { "enabled": true }, "codex": { "enabled": true }, "fireworks": { "enabled": true }, "hermes": { "enabled": true } } },
          { "id": "omarchy.audio" },
          { "id": "omarchy.bluetooth" },
          { "id": "omarchy.network" },
          { "id": "omarchy.monitor" },
          { "id": "omarchy.power", "showPercentage": true }
        ]
      }
    })
  }

  // Responsive corner fillet radius based on bar size and screen resolution / scaling
  readonly property int midnightCornerRadius: {
    if (Style.cornerRadius > 0) return Style.cornerRadius
    var base = Math.round(root.barSize * 0.5)
    var rounded = Math.max(12, Math.min(24, base))
    return Math.round(rounded / 4) * 4
  }

  // Dynamic rounding active whenever top/bottom bar and side rail meet
  readonly property bool barsMeet: root.isMidnightDoll && root.sideBarEnabled && !root.barHidden && (root.position === "top" || root.position === "bottom")

  property bool cornerWindowActive: false
  property real activeCornerStrokeWidth: 2.0
  property real cornerStrokeWidth: (root.barsMeet && root.cornerWindowActive) ? (root.activeCornerStrokeWidth + 2.0) : 2.0
  Behavior on cornerStrokeWidth {
    NumberAnimation {
      duration: 95
      easing.type: Easing.OutCubic
    }
  }
  readonly property real cornerStrokeOffset: Math.max(0.0, Math.min(1.0, (root.cornerStrokeWidth - 2.0) * (1.0 / 2.0)))
  readonly property real cornerEffectiveRadius: Math.max(1.0, root.midnightCornerRadius - root.cornerStrokeOffset)

  Process {
    id: hyprBorderSizeProc
    command: ["hyprctl", "getoption", "general:border_size", "-j"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var str = String(text || "").trim()
          if (str) {
            var j = JSON.parse(str)
            if (typeof j.int === "number" && j.int > 0) {
              root.activeCornerStrokeWidth = j.int
            }
          }
        } catch (e) {}
      }
    }
  }

  function updateCornerWindowState() {
    if (!root.barsMeet) {
      if (root.cornerWindowActive) root.cornerWindowActive = false
      return
    }

    var ws = Hyprland.focusedWorkspace
    var toplevels = (ws && ws.toplevels && ws.toplevels.values && ws.toplevels.values.length > 0)
      ? ws.toplevels.values
      : (Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values.filter(function(t) {
          return t && t.workspace && t.workspace.id === (ws ? ws.id : -1)
        }) : [])

    if (!ws || toplevels.length === 0) {
      if (root.cornerWindowActive) root.cornerWindowActive = false
      return
    }

    // 1. Fullscreen detection across all possible mechanisms
    var hasFs = Boolean(ws.hasFullscreen)
    if (!hasFs) {
      for (var f = 0; f < toplevels.length; f++) {
        var topF = toplevels[f]
        var ipcF = topF ? topF.lastIpcObject : null
        if (ipcF && (ipcF.fullscreen || ipcF.fullscreenClient)) {
          hasFs = true
          break
        }
      }
    }

    var activeTop = Hyprland.activeToplevel
    var activeTopWsId = (activeTop && activeTop.workspace) ? (activeTop.workspace.id !== undefined ? activeTop.workspace.id : activeTop.workspace) : null
    var activeTopOnCurrentWs = Boolean(activeTop && (!activeTopWsId || !ws || activeTopWsId === ws.id))
    var activeIpc = (activeTopOnCurrentWs && activeTop && activeTop.lastIpcObject) ? activeTop.lastIpcObject : null

    if (!hasFs && activeIpc && (activeIpc.fullscreen || activeIpc.fullscreenClient)) {
      hasFs = true
    }

    if (!hasFs && root.appIsFullscreen) {
      hasFs = true
    }

    if (hasFs) {
      if (!root.cornerWindowActive) root.cornerWindowActive = true
      return
    }

    // 2. Toplevel corner position check
    var mon = Hyprland.focusedMonitor
    var mx = mon ? (mon.x || 0) : 0
    var my = mon ? (mon.y || 0) : 0
    var mw = mon ? (mon.width || 1920) : 1920
    var mh = mon ? (mon.height || 1080) : 1080

    var border = root.activeCornerStrokeWidth || 2
    var maxMargin = 16
    var maxLeft = 36 + border + maxMargin
    var maxTop = root.barSize + border + maxMargin
    var maxRight = 36 + border + maxMargin
    var maxBottom = root.barSize + border + maxMargin

    function checkInCorner(ipc) {
      if (!ipc || ipc.floating || !ipc.at || !ipc.size) return false
      var relX = ipc.at[0] - mx
      var relY = ipc.at[1] - my
      var relR = mw - (relX + ipc.size[0])
      var relB = mh - (relY + ipc.size[1])

      var touchesTop = (relY <= maxTop)
      var touchesBottom = (relB <= maxBottom)
      var touchesLeft = (relX <= maxLeft)
      var touchesRight = (relR <= maxRight)

      if (root.position === "top" && root.sideBarPosition === "left") {
        return touchesTop && touchesLeft
      } else if (root.position === "top" && root.sideBarPosition === "right") {
        return touchesTop && touchesRight
      } else if (root.position === "bottom" && root.sideBarPosition === "left") {
        return touchesBottom && touchesLeft
      } else if (root.position === "bottom" && root.sideBarPosition === "right") {
        return touchesBottom && touchesRight
      }
      return false
    }

    // Find active window's IPC object if not directly available or during workspace transition
    if (!activeIpc) {
      for (var j = 0; j < toplevels.length; j++) {
        var t = toplevels[j]
        if (t && (t.activated || (activeTop && t.address && t.address === activeTop.address)) && t.lastIpcObject) {
          activeIpc = t.lastIpcObject
          break
        }
      }
    }
    if (!activeIpc && toplevels.length === 1 && toplevels[0] && toplevels[0].lastIpcObject) {
      activeIpc = toplevels[0].lastIpcObject
    }

    var inCorner = Boolean(activeIpc && checkInCorner(activeIpc))

    if (root.cornerWindowActive !== inCorner) {
      root.cornerWindowActive = inCorner
    }
  }

  readonly property color inactiveBorderColor: {
    try {
      return Qt.rgba(root.secondaryColor.r * 0.22, root.secondaryColor.g * 0.22, root.secondaryColor.b * 0.22, 1.0)
    } catch (e) {
      return "#2b0938"
    }
  }

  function updateFullscreenState() {
    root.triggerFullscreenSync()
  }

  property var urgentAddresses: ({})
  property int urgentTick: 0
  property var rawNotifications: []
  property var workspaceVisitedTimes: ({})

  function markWorkspaceVisited(wsId) {
    var id = parseInt(wsId, 10)
    if (isNaN(id) || id <= 0) return
    var visited = Object.assign({}, root.workspaceVisitedTimes)
    visited[id] = Date.now()
    root.workspaceVisitedTimes = visited
    root.urgentTick = (root.urgentTick + 1) % 1000
  }

  function isBrowserClass(cls) {
    if (!cls) return false
    var c = String(cls).toLowerCase().trim()
    return c === "chromium" || c === "google-chrome" || c === "chrome" ||
           c === "brave" || c === "brave-browser" || c === "firefox" ||
           c === "vivaldi" || c === "opera" || c === "microsoft-edge" ||
           c.indexOf("chrome-") === 0
  }

  function matchesApp(notifOrApp, ipc) {
    if (!notifOrApp || !ipc) return false
    var isObj = (typeof notifOrApp === "object" && notifOrApp !== null)
    var app = isObj ? (notifOrApp.app || "") : notifOrApp
    var a = String(app).toLowerCase().trim()
    if (!a || a === "notify-send") return false

    var c = String(ipc.class || "").toLowerCase().trim()
    var ic = String(ipc.initialClass || "").toLowerCase().trim()

    // Browser notification discrimination:
    // When notification comes from a browser, only match browser windows whose
    // webapp class, domain, or title specifically corresponds to the site/content.
    if (root.isBrowserClass(a)) {
      if (!root.isBrowserClass(c) && !root.isBrowserClass(ic)) return false

      var body = isObj ? String(notifOrApp.body || "") : ""
      var summary = isObj ? String(notifOrApp.summary || "") : ""
      var title = String(ipc.title || "").toLowerCase()
      var initialTitle = String(ipc.initialTitle || "").toLowerCase()

      // 1. Direct class match for PWAs/WebApps (e.g. chrome-teams.microsoft.com__-Default or chrome-chess.com__-Default)
      var urlMatch = body.match(/https?:\/\/([^\/\s"'>]+)/i)
      var host = urlMatch ? urlMatch[1].toLowerCase() : ""
      if (host && (c.indexOf(host) !== -1 || ic.indexOf(host) !== -1)) return true

      // 2. Extract significant domain keywords from notification body URL/anchor
      var keywords = []
      var generic = ["com", "org", "net", "edu", "gov", "cloud", "app", "io", "co", "uk", "de", "ca", "www", "web", "https", "http"]

      if (host) {
        var hostParts = host.split(".")
        for (var i = 0; i < hostParts.length; i++) {
          var hp = hostParts[i].trim()
          if (hp.length > 2 && generic.indexOf(hp) === -1) keywords.push(hp)
        }
      }

      var anchorMatch = body.match(/<a\b[^>]*>([^<]+)<\/a>/i)
      if (anchorMatch && anchorMatch[1]) {
        var anchorParts = anchorMatch[1].toLowerCase().split(/[.\s\-_/]+/)
        for (var j = 0; j < anchorParts.length; j++) {
          var ap = anchorParts[j].trim()
          if (ap.length > 2 && generic.indexOf(ap) === -1 && keywords.indexOf(ap) === -1) keywords.push(ap)
        }
      }

      // Check keywords against window title or PWA class
      for (var k = 0; k < keywords.length; k++) {
        var kw = keywords[k]
        if (title.indexOf(kw) !== -1 || initialTitle.indexOf(kw) !== -1 || c.indexOf(kw) !== -1 || ic.indexOf(kw) !== -1) {
          return true
        }
      }

      // Also check summary if specific enough (e.g. sender name or channel)
      var sumLower = summary.trim().toLowerCase()
      if (sumLower.length > 3 && (title.indexOf(sumLower) !== -1 || initialTitle.indexOf(sumLower) !== -1)) {
        return true
      }

      // If notification came from a browser and didn't match this browser window's web app, REJECT.
      return false
    }

    // Standard non-browser desktop application identity matching
    if (c === a || ic === a) return true
    if (c && (c.indexOf(a) !== -1 || a.indexOf(c) !== -1)) return true
    if (ic && (ic.indexOf(a) !== -1 || a.indexOf(ic) !== -1)) return true
    var cParts = c.split(".")
    var cLast = cParts[cParts.length - 1]
    if (cLast && (cLast === a || cLast.indexOf(a) !== -1 || a.indexOf(cLast) !== -1)) return true
    var icParts = ic.split(".")
    var icLast = icParts[icParts.length - 1]
    if (icLast && (icLast === a || icLast.indexOf(a) !== -1 || a.indexOf(icLast) !== -1)) return true
    return false
  }

  Process {
    id: notifProc
    command: ["python3", "-c", "import glob, json, os\nbase = os.path.expanduser('~/.local/state/omarchy/notifications')\nnotifs = []\ndef add_entry(d, active):\n    if not isinstance(d, dict): return\n    ts_raw = d.get('ts', d.get('timestamp', 0)) or 0\n    try:\n        ts_val = float(ts_raw)\n    except Exception:\n        ts_val = 0.0\n    ts_ms = int(ts_val * 1000) if 0 < ts_val < 1e12 else int(ts_val)\n    body = str(d.get('rawBody') or d.get('body') or '')\n    notifs.append({'app': str(d.get('app','')).lower(), 'ts': ts_ms, 'active': active, 'summary': str(d.get('summary','')), 'body': body})\nfor fname, active in (('live.json', True), ('history.json', False)):\n    p = os.path.join(base, fname)\n    if os.path.isfile(p):\n        try:\n            with open(p) as f:\n                arr = json.load(f)\n            if isinstance(arr, list):\n                for d in arr: add_entry(d, active)\n        except Exception: pass\nfor p in glob.glob(os.path.join(base, '*.json')):\n    if os.path.basename(p) in ('live.json', 'history.json', 'quiet.json'): continue\n    try:\n        with open(p) as f: add_entry(json.load(f), True)\n    except Exception: pass\nfor p in glob.glob(os.path.join(base, 'history', '*.json')):\n    try:\n        with open(p) as f: add_entry(json.load(f), False)\n    except Exception: pass\nprint(json.dumps(notifs))"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var str = String(text || "").trim()
        if (!str) {
          root.rawNotifications = []
          return
        }
        try {
          var parsed = JSON.parse(str)
          if (Array.isArray(parsed)) {
            root.rawNotifications = parsed
            root.urgentTick = (root.urgentTick + 1) % 1000
          }
        } catch (e) {}
      }
    }
  }

  Timer {
    id: notifTimer
    interval: 800
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (!notifProc.running) {
        notifProc.running = true
      }
    }
  }

  function workspaceNotificationCount(workspaceId, workspaceObj) {
    if (!workspaceObj) return 0
    var total = 0

    var toplevels = (workspaceObj.toplevels && workspaceObj.toplevels.values) ? workspaceObj.toplevels.values : []
    var visitedTime = (root.workspaceVisitedTimes && root.workspaceVisitedTimes[workspaceId]) || 0

    // 1. Native Wayland / X11 window urgency or Hyprland urgent event
    for (var i = 0; i < toplevels.length; i++) {
      var top = toplevels[i]
      if (!top) continue
      var ipc = top.lastIpcObject
      var isUrgent = (top.urgent === true) || (ipc && ipc.address && root.urgentAddresses && root.urgentAddresses[ipc.address])
      if (isUrgent) {
        total += 1
      }
    }

    // 2. Desktop notification popups & unread notifications matching windows on this workspace
    if (root.rawNotifications && root.rawNotifications.length > 0 && toplevels.length > 0) {
      for (var n = 0; n < root.rawNotifications.length; n++) {
        var notif = root.rawNotifications[n]
        if (!notif || !notif.app) continue

        var isUnread = notif.ts && notif.ts > visitedTime

        if (!isUnread) continue

        for (var t = 0; t < toplevels.length; t++) {
          var tipc = toplevels[t] ? toplevels[t].lastIpcObject : null
          if (!tipc) continue
          if (root.matchesApp(notif, tipc)) {
            total += 1
            break
          }
        }
      }
    }

    return total
  }

  function hasAnyUrgentWorkspaces() {
    var _ = root.urgentTick
    var focusedId = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : null
    var wsList = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < wsList.length; i++) {
      var ws = wsList[i]
      if (!ws || ws.id === focusedId || ws.id <= 0) continue
      if (root.workspaceNotificationCount(ws.id, ws) > 0) return true
    }
    return false
  }

  readonly property bool hasUrgentWorkspaceNotification: {
    var _ = root.urgentTick
    return root.hasAnyUrgentWorkspaces()
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() {
      root.triggerFullscreenSync()
      root.updateCornerWindowState()
    }
    function onFocusedWorkspaceChanged() {
      var ws = Hyprland.focusedWorkspace
      if (ws && ws.id) {
        root.markWorkspaceVisited(ws.id)
      }
      root.triggerFullscreenSync()
      root.updateCornerWindowState()
    }
    function onRawEvent(event) {
      if (!event) return
      if (event.name === "fullscreen") {
        var val = String(event.data || "").trim()
        if (val === "0" || val === "false") {
          root.appIsFullscreen = false
          root.fullscreenBarsRevealed = false
          if (root.autoHiddenByFullscreen) {
            root.autoHiddenByFullscreen = false
            root.run("omarchy-toggle bar-off off")
          }
        } else if (val === "1" || val === "true") {
          root.appIsFullscreen = true
          root.fullscreenBarsRevealed = false
          if (!root.barHidden) {
            root.autoHiddenByFullscreen = true
            root.run("omarchy-toggle bar-off on")
          }
        }
        Hyprland.refreshWorkspaces()
        root.triggerFullscreenSync()
        root.updateCornerWindowState()
      } else if (event.name === "openwindow" || event.name === "closewindow" ||
                 event.name === "movewindow" || event.name === "changefloatingmode") {
        Hyprland.refreshWorkspaces()
        root.triggerFullscreenSync()
        root.updateCornerWindowState()
      } else if (event.name === "workspace" || event.name === "focusedmon") {
        if (event.name === "workspace") {
          root.markWorkspaceVisited(event.data)
        }
        root.triggerFullscreenSync()
        root.updateCornerWindowState()
      } else if (event.name === "activewindow" || event.name === "activewindowv2") {
        root.updateCornerWindowState()
      }
      if (event.name === "urgent") {
        var addr = String(event.data || "").trim()
        if (addr) {
          var map = Object.assign({}, root.urgentAddresses)
          map[addr] = true
          root.urgentAddresses = map
          root.urgentTick = (root.urgentTick + 1) % 1000
        }
      } else if (event.name === "activewindow" || event.name === "activewindowv2") {
        var activeTop = Hyprland.activeToplevel
        var activeAddr = (activeTop && activeTop.lastIpcObject) ? activeTop.lastIpcObject.address : null
        if (activeAddr && root.urgentAddresses[activeAddr]) {
          var map = Object.assign({}, root.urgentAddresses)
          delete map[activeAddr]
          root.urgentAddresses = map
          root.urgentTick = (root.urgentTick + 1) % 1000
        }
      }
    }
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: {
      root.urgentTick = (root.urgentTick + 1) % 1000
      root.updateCornerWindowState()
    }
  }
  property QtObject leftBarContext: QtObject {
    id: leftBarCtx
    property string position: root.sideBarPosition || "left"
    property string sideBarPosition: root.sideBarPosition || "left"
    property bool sideBarEnabled: root.sideBarEnabled
    property bool vertical: true
    property int barSize: 36
    property bool isMidnightDoll: root.isMidnightDoll
    property color foreground: root.foreground
    property color background: root.background
    property color urgent: root.urgent
    property color barForeground: root.barForeground
    property color themeForeground: root.themeForeground
    property string fontFamily: root.fontFamily
    property bool foregroundAnimationEnabled: true
    property bool barHovered: root.barHovered
    property var activePopout: root.activePopout
    property var shell: root.shell
    property bool transparent: root.transparent
    property string mainBarPosition: root.position
    property var mainBar: root

    function run(cmd) { root.run(cmd) }
    function requestPopout(owner) { root.requestPopout(owner) }
    function releasePopout(owner) { root.releasePopout(owner) }
    function showTooltip(target, text) { root.showTooltip(target, text) }
    function hideTooltip(target) { root.hideTooltip(target) }
    function moduleWidgets(name) { return root.moduleWidgets(name) }
    function canonicalWidgetId(id) { return root.canonicalWidgetId(id) }
    function registerClickTarget(target) { root.registerClickTarget(target) }
    function unregisterClickTarget(target) { root.unregisterClickTarget(target) }
    function switchPanelFrom(owner, dir) { return root.switchPanelFrom(owner, dir) }
  }
  property string stateHome: home + "/.local/state"
  property string omarchyConfigDir: home + "/.config/omarchy"
  property var fallbackBarConfig: ({
    position: "top",
    transparent: false,
    centerAnchor: "omarchy.clock",
    layout: { left: [], center: [], right: [], status: [] }
  })
  property var layoutConfig: fallbackBarConfig.layout
  property string centerAnchor: ""
  property bool requestedTransparent: false
  property bool useTransparentForeground: false
  property bool transparent: false

  property real barAnimProgress: root.barHidden ? 0.0 : 1.0
  Behavior on barAnimProgress {
    NumberAnimation {
      duration: root.barHidden ? Style.duration(200) : Style.duration(260)
      easing.type: root.barHidden ? Easing.InCubic : Easing.OutCubic
    }
  }
  property bool centerSectionHovered: false
  // One bar surface exists per monitor and each reports into this count, so a
  // pointer crossing from one monitor's bar to another's stays counted however
  // the enter and leave interleave. A single shared bool would be left false by
  // whichever event landed last.
  property int barHoverCount: 0
  // True while the pointer is over any bar, widgets included.
  readonly property bool barHovered: barHoverCount > 0
  property bool centerSectionRevealHeld: false
  property bool centerHoverRevealSuppressed: false
  property int barConfigSerial: 0
  property string position: "top"
  property string fontFamily: isMidnightDoll ? "JetBrainsMono Nerd Font" : Style.font.family
  // Bound to the central Color singleton so the bar tracks shell.toml's
  // [bar] section. Property names kept for the rest of this file's bindings.
  property color themeForeground: isMidnightDoll ? Commons.Color.accent : Commons.Color.bar.text
  property color themeContrastForeground: Commons.Color.background
  property color transparentForeground: Commons.Color.bar.text
  property color foreground: themeForeground
  property color barForeground: (isMidnightDoll || !useTransparentForeground) ? themeForeground : transparentForeground
  property bool foregroundAnimationEnabled: true
  property color background: isMidnightDoll ? "#010101" : Commons.Color.bar.background
  property color urgent: isMidnightDoll ? Commons.Color.accent : Commons.Color.bar.active

  Behavior on barForeground { enabled: root.foregroundAnimationEnabled; ColorAnimation { duration: 420; easing.type: Easing.InOutCubic } }
  Behavior on background { ColorAnimation { duration: 420; easing.type: Easing.InOutCubic } }
  Behavior on urgent { ColorAnimation { duration: 420; easing.type: Easing.InOutCubic } }
  property var tooltipTarget: null
  property var pendingTooltipTarget: null
  property string tooltipText: ""
  property string pendingTooltipText: ""
  property bool tooltipShown: false
  property int tooltipRequest: 0
  property var activePopout: null
  property var barDragSource: null
  property var barDragTarget: null
  property var barDragTargetGeometry: null
  property bool barDragAfter: false
  property var barDragWindow: null
  property var barDragScreen: null
  property url barDragImageUrl: ""
  property real barDragSceneX: 0
  property real barDragSceneY: 0
  property real barDragScreenX: 0
  property real barDragScreenY: 0
  property real barDragOffsetX: 0
  property real barDragOffsetY: 0
  property bool barMoveActive: false
  property string barMoveCandidate: ""
  property var barMoveWindow: null
  property var barMoveScreen: null
  property var clickTargets: []
  property var moduleSlots: []

  function registerClickTarget(target) {
    if (!target || clickTargets.indexOf(target) !== -1) return
    var next = clickTargets.slice()
    next.push(target)
    clickTargets = next
  }

  function unregisterClickTarget(target) {
    var next = clickTargets.filter(function(item) { return item !== target })
    clickTargets = next
  }

  function registerModuleSlot(slot) {
    if (!slot || moduleSlots.indexOf(slot) !== -1) return
    var next = moduleSlots.slice()
    next.push(slot)
    moduleSlots = next
  }

  function unregisterModuleSlot(slot) {
    var next = moduleSlots.filter(function(item) { return item !== slot })
    moduleSlots = next
  }

  function debugBarGeometry() {
    var out = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.activeItem) continue
      var point = { x: slot.x, y: slot.y }
      try {
        point = slot.mapToItem(null, 0, 0)
      } catch (e) {
      }
      out.push({
        id: slot.moduleName,
        section: slot.region,
        x: Math.round(point.x),
        y: Math.round(point.y),
        width: Math.round(slot.width),
        height: Math.round(slot.height),
        visible: slot.visible === true && slot.width > 0 && slot.height > 0,
        itemVisible: slot.activeItem.visible === true,
        itemWidth: Math.round(slot.activeItem.implicitWidth || 0),
        itemHeight: Math.round(slot.activeItem.implicitHeight || 0)
      })
    }
    return out
  }

  function targetWindow(target) {
    return target && target.QsWindow ? target.QsWindow.window : null
  }

  function targetBelongsToWindow(target, window) {
    return !!target && !!window && targetWindow(target) === window
  }

  function slotWindow(slot) {
    if (!slot) return null
    return targetWindow(slot.activeItem) || targetWindow(slot)
  }

  function sameWindow(left, right) {
    if (!left || !right) return false
    if (left === right) return true
    return !!left.screen && !!right.screen && !!left.screen.name && !!right.screen.name && left.screen.name === right.screen.name
  }

  function targetTooltipHovered(target) {
    return !!target && target.visible !== false && target.opacity !== 0 && target.tooltipHovered === true
  }

  function clearTooltip() {
    tooltipTimer.stop()
    pendingTooltipTarget = null
    pendingTooltipText = ""
    tooltipTarget = null
    tooltipText = ""
    tooltipShown = false
  }

  function clearBarDrag() {
    barDragSource = null
    barDragWindow = null
    barDragScreen = null
    barDragImageUrl = ""
    barDragTarget = null
    barDragTargetGeometry = null
    barDragAfter = false
    barDragSceneX = 0
    barDragSceneY = 0
    barDragScreenX = 0
    barDragScreenY = 0
    barDragOffsetX = 0
    barDragOffsetY = 0
  }

  function windowScreenPoint(scenePoint, window) {
    var x = scenePoint ? scenePoint.x : 0
    var y = scenePoint ? scenePoint.y : 0
    if (!window || !window.screen) return { x: x, y: y }

    var isLeftWindow = window.WlrLayershell && window.WlrLayershell.namespace === "omarchy-midnight-left-bar"
    if (!isLeftWindow) {
      if (root.position === "bottom")
        y += Math.max(0, window.screen.height - window.height)
      else if (root.position === "right")
        x += Math.max(0, window.screen.width - window.width)
    }

    return { x: x, y: y }
  }

  function slotScreenPoint(slot) {
    if (!slot) return { x: 0, y: 0 }
    var win = root.slotWindow(slot)
    var slotLocal = { x: 0, y: 0 }
    try {
      slotLocal = slot.mapToItem(null, 0, 0)
    } catch (e) {
      slotLocal = { x: slot.x, y: slot.y }
    }
    return windowScreenPoint(slotLocal, win)
  }

  function barDragScreenPoint(scenePoint) {
    return windowScreenPoint(scenePoint, barDragWindow)
  }

  function dropMarkerRect(slot, after) {
    if (!slot) return null

    try {
      var screenPoint = root.slotScreenPoint(slot)
      var thickness = Style.spacing.xs
      var isVertical = root.vertical || (slot.isLeftPanel === true) || (slot.region === "status")
      if (isVertical) {
        return {
          x: screenPoint.x,
          y: screenPoint.y + (after ? slot.height : 0) - thickness / 2,
          width: slot.width,
          height: thickness
        }
      }

      return {
        x: screenPoint.x + (after ? slot.width : 0) - thickness / 2,
        y: screenPoint.y,
        width: thickness,
        height: slot.height
      }
    } catch (e) {
      return null
    }
  }

  // Split the screen along its diagonals (in normalized space, so widescreens
  // don't bias toward left/right): whichever triangle holds the cursor names
  // the candidate edge.
  function nearestScreenEdge(point, screen) {
    var nx = screen.width > 0 ? Util.clamp(point.x / screen.width, 0, 1) : 0.5
    var ny = screen.height > 0 ? Util.clamp(point.y / screen.height, 0, 1) : 0.5

    if (root.isMidnightDoll) {
      return ny < 0.5 ? "top" : "bottom"
    }

    var edge = "top"
    var best = ny
    if (1 - ny < best) { edge = "bottom"; best = 1 - ny }
    if (nx < best) { edge = "left"; best = nx }
    if (1 - nx < best) { edge = "right"; best = 1 - nx }
    return edge
  }

  function beginBarMove(window) {
    barMoveWindow = window
    barMoveScreen = window ? window.screen : null
    barMoveCandidate = position
    barMoveActive = true
  }

  function updateBarMove(screenPoint) {
    if (!barMoveActive || !barMoveScreen) return
    barMoveCandidate = nearestScreenEdge(screenPoint, barMoveScreen)
  }

  function clearBarMove() {
    barMoveActive = false
    barMoveCandidate = ""
    barMoveWindow = null
    barMoveScreen = null
  }

  function finishBarMove() {
    var edge = barMoveCandidate
    if (!barMoveActive || !edge || edge === position) {
      clearBarMove()
      return
    }

    clearBarMove()
    setBarPosition(edge)
  }

  function setBarPosition(value) {
    var next = normalizePosition(value)
    if (root.shell && typeof root.shell.mutateShellConfig === "function") {
      root.shell.mutateShellConfig(function(config) {
        if (!Util.isPlainObject(config.bar)) config.bar = {}
        config.bar.position = next
      })
    } else {
      root.position = next
    }
  }

  function captureBarDragGhost(slot) {
    var item = slot && slot.activeItem ? slot.activeItem : null
    barDragImageUrl = ""
    if (!item || typeof item.grabToImage !== "function") return

    var grabWidth = Math.max(1, Math.ceil(item.width || item.implicitWidth || slot.width || 1))
    var grabHeight = Math.max(1, Math.ceil(item.height || item.implicitHeight || slot.height || 1))
    item.grabToImage(function(result) {
      if (root.barDragSource !== slot || !result || !result.url) return
      root.barDragImageUrl = result.url
    }, Qt.size(grabWidth, grabHeight))
  }

  function requestPopout(owner) {
    if (activePopout === owner) return
    if (activePopout) {
      if ("closeForPopoutSwitch" in activePopout) activePopout.closeForPopoutSwitch()
      else if ("close" in activePopout) activePopout.close()
    }
    activePopout = owner
  }

  function releasePopout(owner) {
    if (activePopout === owner) activePopout = null
  }

  readonly property bool vertical: position === "left" || position === "right"
  readonly property int barSize: vertical ? Style.bar.sizeVertical : (isMidnightDoll ? 30 : Style.bar.sizeHorizontal)

  function normalizePosition(value) {
    return BarModel.normalizePosition(value)
  }

  function isStatusWidget(id) {
    if (!id) return false
    var base = id.replace(/^[a-zA-Z0-9_-]+\./, "")
    var statusBases = [
      "agents", "tray", "audio", "bluetooth", "network", "monitor", "power",
      "battery", "microphone", "tailscale", "dropbox"
    ]
    return statusBases.indexOf(base) !== -1 || id.endsWith(".agents")
  }

  function isMidnightOnlyWidget(id) {
    if (!id) return false
    var base = id.replace(/^[a-zA-Z0-9_-]+\./, "")
    return base === "sys-hud" || base === "system-hud" || base === "hud" ||
           base === "visualizer" || base === "cava" ||
           id === "midnight-doll.sys-hud" || id === "midnight-doll.system-hud" ||
           id === "midnight-doll.hud" || id === "midnight-doll.visualizer" ||
           id === "midnight-doll.cava"
  }

  function deduplicateEntries(entries) {
    if (!Array.isArray(entries)) return []
    var seen = {}
    var out = []
    for (var i = 0; i < entries.length; i++) {
      var id = root.entryId(entries[i])
      if (id) {
        var canon = root.canonicalWidgetId(id)
        if (seen[canon]) continue
        seen[canon] = true
      }
      out.push(entries[i])
    }
    return out
  }

  function filterMidnightWidgets(entries) {
    if (!Array.isArray(entries)) return []
    var out = []
    for (var i = 0; i < entries.length; i++) {
      var id = root.entryId(entries[i])
      if (!isMidnightOnlyWidget(id)) out.push(entries[i])
    }
    return out
  }

  // Apply tray-pinning on top of the shared layout normalization so the
  // bar host and scriptable config helpers can't drift on entry shape.
  function normalizeLayout(layout) {
    var raw = Util.isPlainObject(layout) ? layout : fallbackBarConfig.layout
    var normalized = Util.normalizeLayout(raw)
    var res = {
      left:   pinTrayToInner(normalized.left,   "left"),
      center: pinTrayToInner(normalized.center, "center"),
      right:  pinTrayToInner(normalized.right,  "right"),
      status: []
    }

    if (root.isMidnightDoll) {
      res.status = res.right

      if (Array.isArray(raw.midnightRight) && raw.midnightRight.length > 0) {
        res.right = deduplicateEntries(raw.midnightRight)
      } else {
        res.right = [
          { id: "midnight-doll.sys-hud" },
          { id: "midnight-doll.visualizer" }
        ]
      }

      // In Midnight Doll, sys-hud and visualizer belong exclusively in the
      // right section (midnightRight). Filter them out of left and center to
      // prevent duplicate rendering if shell.json carries stray entries.
      res.left = filterMidnightWidgets(res.left)
      res.center = filterMidnightWidgets(res.center)
    } else {
      res.left = filterMidnightWidgets(res.left)
      res.center = filterMidnightWidgets(res.center)
      res.right = filterMidnightWidgets(res.right)
      res.status = []
    }

    return res
  }

  // The tray drawer reveals inward (away from the bar edge). Place it at the
  // section's inner edge: start of the right section, end of the left/center
  // sections. The drawer's reserved space then sits next to the bar center,
  // not stranded mid-section.
  function pinTrayToInner(entries, section) {
    return BarModel.pinTrayToInner(entries, section)
  }

  function applyBarConfig() {
    var config = Util.isPlainObject(barConfig) ? barConfig : fallbackBarConfig

    position = normalizePosition(config.position)
    setRequestedTransparency(config.transparent === true)
    centerAnchor = Util.canonicalWidgetId(config.centerAnchor || "")

    // layoutEntries feeds plain JS arrays to the module Repeaters, and QML
    // cannot diff those: reassigning layoutConfig rebuilds every widget on
    // every monitor. When a shell.json write only changed inline widget
    // settings, patch the live layout and running widgets in place instead.
    var next = normalizeLayout(config.layout)
    var delta = BarModel.inlineSettingsDelta(layoutConfig, next)
    if (delta) {
      applySettingsDelta(delta)
      return
    }
    layoutConfig = next
    barConfigSerial++
  }

  function applySettingsDelta(delta) {
    for (var i = 0; i < delta.length; i++) {
      var change = delta[i]
      layoutConfig[change.region][change.index] = change.entry
      var settings = entrySettings(change.entry)
      for (var s = 0; s < moduleSlots.length; s++) {
        var slot = moduleSlots[s]
        if (!slot || slot.region !== change.region || slot.moduleName !== entryId(change.entry)) continue
        var item = slot.activeItem
        if (item && "settings" in item) item.settings = settings
      }
    }
  }

  onBarConfigChanged: applyBarConfig()

  function layoutEntries(region) {
    var serial = barConfigSerial
    var entries = layoutConfig ? layoutConfig[region] : null
    return Array.isArray(entries) ? entries : []
  }

  // Tab order for the panels in one bar region. Scoped to a single bar surface
  // so tabbing walks the bar the open panel belongs to instead of hopping the
  // panel to another monitor's copy of the same widget.
  function panelNavigationSlots(region, window) {
    var entries = layoutEntries(region)
    var slots = []
    for (var i = 0; i < entries.length; i++) {
      var id = entryId(entries[i])
      for (var j = 0; j < moduleSlots.length; j++) {
        var slot = moduleSlots[j]
        if (!slot || slot.region !== region || slot.moduleName !== id) continue
        if (window && !sameWindow(slotWindow(slot), window)) continue
        var item = slot.activeItem
        if (!item || item.visible !== true || slot.visible !== true || slot.width <= 0 || slot.height <= 0) continue
        if (typeof item.open !== "function" || typeof item.close !== "function" || item.opened === undefined) continue
        slots.push(slot)
        break
      }
    }
    return slots
  }

  // The Nth panel in a bar region, counted the way the bar reads: layout order,
  // and only the panels actually on screen. A widget with no panel (the tray)
  // and one that is hiding itself are passed over, so the number lands on the
  // Nth panel icon the user can see rather than the Nth layout entry.
  // One-based, because it exists for hotkeys; anything else lands on no slot.
  //
  // Counting any bar surface is enough: every monitor lays its bar out from the
  // one layout, and summoning the id routes through pickPanelSlot, which opens
  // the focused monitor's copy whichever surface was counted.
  function panelWidgetIdAt(region, index) {
    var slots = panelNavigationSlots(String(region || ""), null)
    var slot = slots[Math.round(Number(index)) - 1]
    return slot ? String(slot.moduleName || "") : ""
  }

  function switchPanelFrom(owner, direction) {
    if (!owner) return false

    var currentSlot = null
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.activeItem === owner) {
        currentSlot = slot
        break
      }
    }
    if (!currentSlot) return false

    var slots = panelNavigationSlots(currentSlot.region, slotWindow(currentSlot))
    if (slots.length < 2) return false

    var currentIndex = -1
    for (var j = 0; j < slots.length; j++) {
      if (slots[j] === currentSlot) {
        currentIndex = j
        break
      }
    }
    if (currentIndex < 0) return false

    var step = direction < 0 ? -1 : 1
    var nextSlot = slots[(currentIndex + step + slots.length) % slots.length]
    if (!nextSlot || !nextSlot.activeItem || nextSlot.activeItem === owner) return false

    nextSlot.activeItem.open()
    return true
  }

  // Every live instance of a widget id. A bar surface is built per monitor, so
  // a widget that appears once in the layout is still live once per screen.
  function moduleWidgets(pluginId) {
    var id = String(pluginId || "")
    var items = []
    if (!id) return items
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.activeItem || slot.moduleName !== id) continue
      items.push(slot.activeItem)
    }
    return items
  }

  function slotScreenName(slot) {
    var window = slotWindow(slot)
    return window && window.screen ? String(window.screen.name || "") : ""
  }

  // The output Hyprland has focused, which is where a keyboard-summoned panel
  // belongs. Empty until Hyprland reports one, which leaves panel routing on
  // its per-monitor fallback rather than guessing at an output.
  function focusedScreenName() {
    var monitor = Hyprland.focusedMonitor
    return monitor ? String(monitor.name || "") : ""
  }

  // Resolve the live bar-widget instance for a plugin id (e.g. "omarchy.bluetooth").
  // Only widgets that expose popup open/close methods count; plain indicators
  // (clock, workspaces, tray) return null. Used by shell.summon/toggle so
  // panel hotkeys route through the bar instead of a per-target IPC handler
  // that only reaches whichever per-monitor instance claimed the target.
  function findPanelWidget(pluginId) {
    var id = String(pluginId || "")
    if (!id) return null
    var candidates = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.activeItem) continue
      if (slot.moduleName !== id) continue
      var item = slot.activeItem
      if (typeof item.open !== "function" || typeof item.close !== "function" || item.opened === undefined) continue
      candidates.push({ slot: slot, screenName: slotScreenName(slot), opened: item.opened === true })
    }
    // One copy per monitor, plus a zero-size placeholder for anchored center
    // modules. See BarModel.pickPanelSlot for which one a hotkey acts on.
    var chosen = BarModel.pickPanelSlot(candidates, focusedScreenName())
    return chosen ? chosen.activeItem : null
  }

  function summonBarWidget(pluginId) {
    var item = findPanelWidget(pluginId)
    if (!item || typeof item.open !== "function") return false
    item.open()
    return true
  }

  function hideBarWidget(pluginId) {
    var item = findPanelWidget(pluginId)
    if (!item || typeof item.close !== "function") return false
    item.close()
    return true
  }

  function isBarWidgetOpen(pluginId) {
    var item = findPanelWidget(pluginId)
    return !!item && item.opened === true
  }

  function entrySettings(entry) {
    return BarModel.entrySettings(entry)
  }

  function entryId(entry) {
    return BarModel.entryId(entry)
  }

  function moduleString(entry, key, fallback) {
    return BarModel.moduleString(entry, key, fallback)
  }

  function entryIndex(entries, name) {
    return BarModel.entryIndex(entries, name)
  }

  function entriesBefore(entries, name) {
    return BarModel.entriesBefore(entries, name)
  }

  function entriesAfter(entries, name) {
    return BarModel.entriesAfter(entries, name)
  }

  function canonicalWidgetId(name) {
    return Util.canonicalWidgetId(name)
  }

  function expandPath(path) {
    return BarModel.expandPath(path, home)
  }

  function customModuleSafeName(name) {
    return BarModel.customModuleSafeName(name)
  }

  function customModuleType(entry) {
    return BarModel.customModuleType(entry)
  }

  function customModuleSource(entry) {
    var source = BarModel.customModulePath(entry, home, omarchyConfigDir)
    return source ? Util.fileUrl(source) : ""
  }

  Component.onCompleted: {
    applyBarConfig()
    root.triggerFullscreenSync()
    var currentWs = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
    var initVisited = {}
    initVisited[currentWs] = Date.now()
    root.workspaceVisitedTimes = initVisited
    notifProc.running = true
    hyprBorderSizeProc.running = true
    if (root.isMidnightDoll) {
      Hyprland.refreshToplevels()
      root.updateCornerWindowState()
    }
  }

  // Revealing the indicators widens their section, which can slide a neighbour
  // under a stationary pointer. Collapsing on that un-hover would move it back
  // out and re-open the peek, so hold until the pointer leaves the bar.
  function setCenterSectionHovered(hovered) {
    centerSectionHovered = hovered
    if (hovered) {
      centerSectionRevealTimer.stop()
      centerSectionRevealHeld = true
    } else {
      centerSectionRevealTimer.restart()
    }
  }

  function setBarHovered(hovered) {
    barHoverCount = Math.max(0, barHoverCount + (hovered ? 1 : -1))
    if (barHoverCount === 0) centerSectionRevealTimer.restart()
  }

  Timer {
    id: centerSectionRevealTimer
    interval: 120
    // Collapse only. Opening the peek is the center section's own gesture, done
    // in setCenterSectionHovered, so a timer left pending by a pointer that dipped
    // off the bar and came back cannot reveal indicators it never pointed at.
    onTriggered: if (!root.centerSectionHovered && !root.barHovered) root.centerSectionRevealHeld = false
  }

  function run(command) {
    if (!command) return

    Util.execDetached(command)
  }

  function toggleTransparency() {
    var nextTransparent = !(root.requestedTransparent === true)
    if (root.shell && typeof root.shell.mutateShellConfig === "function") {
      root.shell.mutateShellConfig(function(config) {
        if (!Util.isPlainObject(config.bar)) config.bar = {}
        config.bar.transparent = nextTransparent
      })
    } else {
      root.setRequestedTransparency(nextTransparent)
    }
  }

  function rawLayoutSection(config, region) {
    if (!Util.isPlainObject(config.bar)) config.bar = {}
    if (!Util.isPlainObject(config.bar.layout)) config.bar.layout = {}
    var target = region
    if (root.isMidnightDoll) {
      if (region === "status") target = "right"
      else if (region === "right") {
        target = "midnightRight"
        if (!Array.isArray(config.bar.layout.midnightRight) || config.bar.layout.midnightRight.length === 0) {
          config.bar.layout.midnightRight = [
            { id: "midnight-doll.sys-hud" },
            { id: "midnight-doll.visualizer" }
          ]
        }
      }
    }
    if (!Array.isArray(config.bar.layout[target])) config.bar.layout[target] = []

    return config.bar.layout[target]
  }

  function rawEntryIndex(entries, name) {
    for (var i = 0; i < entries.length; i++) {
      if (root.entryId(entries[i]) === name) return i
    }

    return -1
  }

  function moveModuleInConfig(config, fromRegion, fromName, toRegion, beforeName) {
    var fromEntries = rawLayoutSection(config, fromRegion)
    var toEntries = rawLayoutSection(config, toRegion)
    var fromIndex = rawEntryIndex(fromEntries, fromName)
    if (fromIndex < 0) return false

    var toIndex = beforeName ? rawEntryIndex(toEntries, beforeName) : toEntries.length
    if (toIndex < 0) toIndex = toEntries.length

    if (fromRegion === toRegion && fromIndex === toIndex) return false

    var movedEntry = fromEntries[fromIndex]
    fromEntries.splice(fromIndex, 1)

    if (fromRegion === toRegion && fromIndex < toIndex) toIndex -= 1
    if (toIndex < 0) toIndex = 0
    if (toIndex > toEntries.length) toIndex = toEntries.length
    if (fromRegion === toRegion && fromIndex === toIndex) {
      fromEntries.splice(fromIndex, 0, movedEntry)
      return false
    }

    toEntries.splice(toIndex, 0, movedEntry)
    return true
  }

  function dropBarModule(source, toRegion, beforeName) {
    if (!source || !source.region || !source.moduleName || !toRegion) return false
    if (source.region === toRegion && source.moduleName === beforeName) return false
    if (!root.shell || typeof root.shell.mutateShellConfig !== "function") return false

    var changed = false
    root.shell.mutateShellConfig(function(config) {
      changed = moveModuleInConfig(config, source.region, source.moduleName, toRegion, beforeName)
    })
    return changed
  }

  function moduleDropAtScene(scenePoint, sourceSlot) {
    var sourceWindow = root.slotWindow(sourceSlot) || root.barDragWindow
    var screenPoint = root.windowScreenPoint(scenePoint, sourceWindow)
    return root.moduleDropAtScreen(screenPoint, sourceSlot)
  }

  function moduleDropAtScreen(screenPoint, sourceSlot) {
    if (!screenPoint || !sourceSlot) return null

    var screenH = (root.barDragScreen && root.barDragScreen.height) ? root.barDragScreen.height : 1080
    var inTopBarZone = (root.position === "top") && (screenPoint.y <= (root.barSize + 15))
    var inBottomBarZone = (root.position === "bottom") && (screenPoint.y >= (screenH - root.barSize - 15))
    var inHorizontalBarZone = inTopBarZone || inBottomBarZone
    var overLeftPanel = root.isMidnightDoll && (screenPoint.x <= 55) && !inHorizontalBarZone

    var candidates = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || slot === sourceSlot || !slot.visible || slot.width <= 0 || slot.height <= 0) continue

      var slotIsLeft = (slot.isLeftPanel === true) || (slot.region === "status")

      // sys-hud and visualizer are wide horizontal monitors; prevent dropping them onto the 35px left bar
      if (slotIsLeft && (sourceSlot.isSysHud || sourceSlot.isVisualizer)) continue

      if (overLeftPanel && !slotIsLeft) continue
      if (!overLeftPanel && slotIsLeft) continue

      var slotScreen = root.slotScreenPoint(slot)

      candidates.push({
        slot: slot,
        x: slotScreen.x,
        y: slotScreen.y,
        width: slot.width,
        height: slot.height
      })
    }

    if (candidates.length === 0) {
      for (var j = 0; j < moduleSlots.length; j++) {
        var fSlot = moduleSlots[j]
        if (!fSlot || fSlot === sourceSlot || !fSlot.visible || fSlot.width <= 0 || fSlot.height <= 0) continue
        var fSlotIsLeft = (fSlot.isLeftPanel === true) || (fSlot.region === "status")
        if (fSlotIsLeft && (sourceSlot.isSysHud || sourceSlot.isVisualizer)) continue
        var fScreen = root.slotScreenPoint(fSlot)
        candidates.push({
          slot: fSlot,
          x: fScreen.x,
          y: fScreen.y,
          width: fSlot.width,
          height: fSlot.height
        })
      }
    }

    if (candidates.length === 0) return null

    var isVertical = overLeftPanel || root.vertical
    return BarModel.nearestDropTarget(candidates, screenPoint, isVertical)
  }

  function visibleModuleSlot(region, name, sourceSlot) {
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || slot === sourceSlot || slot.region !== region || slot.moduleName !== name ||
          !slot.visible || slot.width <= 0 || slot.height <= 0) continue
      return slot
    }

    return null
  }

  function nextVisibleModuleName(region, afterName, sourceSlot) {
    var entries = layoutEntries(region)
    var found = false
    for (var i = 0; i < entries.length; i++) {
      var name = entryId(entries[i])
      if (!found) {
        found = name === afterName
        continue
      }

      if (visibleModuleSlot(region, name, sourceSlot)) return name
    }

    return ""
  }

  function dropBarModuleAtTarget(sourceSlot, targetSlot, afterTarget) {
    if (!sourceSlot || !targetSlot) return false

    var beforeName = afterTarget ? nextVisibleModuleName(targetSlot.region, targetSlot.moduleName, sourceSlot) : targetSlot.moduleName
    return dropBarModule(sourceSlot, targetSlot.region, beforeName)
  }

  function moduleTargetClickable(target) {
    return target
      && target.visible !== false
      && target.opacity !== 0
      && target.interactive !== false
      && target.pressable !== false
      && target.concealed !== true
      && typeof target.triggerPress === "function"
  }

  function moduleClickTargetAt(slot, localX, localY) {
    for (var i = clickTargets.length - 1; i >= 0; i--) {
      var target = clickTargets[i]
      if (!moduleTargetClickable(target)) continue

      var targetPoint = { x: localX, y: localY }
      try {
        targetPoint = slot.mapToItem(target, localX, localY)
      } catch (e) {
        continue
      }

      if (targetPoint.x >= 0 && targetPoint.x <= target.width &&
          targetPoint.y >= 0 && targetPoint.y <= target.height) {
        return target
      }
    }

    if (moduleTargetClickable(slot.activeItem)) return slot.activeItem
    return null
  }

  function executeBarAction(slot, button, localX, localY) {
    if (!slot) return false
    var name = slot.moduleName || ""
    var isRight = (button === Qt.RightButton)

    if (name === "midnight-doll.visualizer" || name === "midnight-doll.cava") {
      var vCmd = root.getBarAction("visualizer", isRight ? "rightClick" : "click")
      if (vCmd) {
        root.run(vCmd)
        return true
      }
    }

    if (name === "midnight-doll.sys-hud" || name === "midnight-doll.system-hud" || name === "midnight-doll.hud") {
      var commsTarget = root.moduleClickTargetAt(slot, localX, localY)
      if (commsTarget && (commsTarget.id === "commsGroup" || commsTarget.objectName === "commsGroup")) {
        var cCmd = root.getBarAction("comms", isRight ? "rightClick" : "click")
        if (cCmd) {
          root.run(cCmd)
          return true
        }
      }
      var sCmd = root.getBarAction("sysHud", isRight ? "rightClick" : "click")
      if (sCmd) {
        root.run(sCmd)
        return true
      }
    }

    if (name === "omarchy.menu" && isRight) {
      var mCmd = root.getBarAction("menu", "rightClick")
      if (mCmd) {
        root.run(mCmd)
        return true
      }
    }

    if (name === "omarchy.clock" && isRight) {
      var clkCmd = root.getBarAction("clock", "rightClick")
      if (clkCmd) {
        root.run(clkCmd)
        return true
      }
    }

    return false
  }

  function wheelModuleClickTarget(slot, deltaY, localX, localY) {
    if (!slot) return false
    var name = slot.moduleName || ""
    var isUp = deltaY > 0

    if (name === "midnight-doll.visualizer" || name === "midnight-doll.cava") {
      var vWheelCmd = root.getBarAction("visualizer", isUp ? "scrollUp" : "scrollDown")
      if (vWheelCmd) {
        root.run(vWheelCmd)
        return true
      }
    }

    if (name === "midnight-doll.sys-hud" || name === "midnight-doll.system-hud") {
      var hWheelCmd = root.getBarAction("sysHud", isUp ? "scrollUp" : "scrollDown")
      if (hWheelCmd) {
        root.run(hWheelCmd)
        return true
      }
    }

    return false
  }

  function pressModuleClickTarget(slot, button, localX, localY) {
    if (root.executeBarAction(slot, button, localX, localY)) return true

    var target = moduleClickTargetAt(slot, localX, localY)
    if (!target) return false

    target.triggerPress(button)
    return true
  }

  function colorHex(colorValue) {
    var c = colorValue
    if (typeof c === "string") c = Qt.color(c)
    function hexChannel(value) {
      var s = Math.round(Util.clamp(value, 0, 1) * 255).toString(16)
      return s.length < 2 ? "0" + s : s
    }
    return "#" + hexChannel(c.r) + hexChannel(c.g) + hexChannel(c.b)
  }

  function setRequestedTransparency(value) {
    var nextTransparent = value === true
    requestedTransparent = nextTransparent
    if (root.isMidnightDoll) {
      transparent = nextTransparent
    }
    if (!nextTransparent) {
      foregroundAnimationEnabled = false
      useTransparentForeground = false
      transparent = false
      transparentForeground = themeForeground
      restoreForegroundAnimation()
      return
    }
    scheduleTransparentForegroundRefresh()
  }

  function restoreForegroundAnimation() {
    Qt.callLater(function() {
      Qt.callLater(function() { root.foregroundAnimationEnabled = true })
    })
  }

  function scheduleTransparentForegroundRefresh() {
    if (!requestedTransparent) {
      transparentForeground = themeForeground
      return
    }
    transparentForegroundTimer.restart()
  }

  function refreshTransparentForeground() {
    if (!requestedTransparent || transparentForegroundProc.running) return

    transparentForegroundProc.command = [
      "omarchy-bar-text-color",
      root.position,
      String(root.barSize),
      colorHex(root.themeForeground),
      colorHex(root.themeContrastForeground)
    ]
    transparentForegroundProc.running = true
  }

  onRequestedTransparentChanged: scheduleTransparentForegroundRefresh()
  onPositionChanged: scheduleTransparentForegroundRefresh()
  onThemeForegroundChanged: scheduleTransparentForegroundRefresh()
  onThemeContrastForegroundChanged: scheduleTransparentForegroundRefresh()

  Timer {
    id: transparentForegroundTimer
    interval: 120
    repeat: false
    onTriggered: root.refreshTransparentForeground()
  }

  Process {
    id: transparentForegroundProc
    stdout: SplitParser {
      onRead: function(line) {
        var value = String(line || "").trim()
        if (!/^#[0-9A-Fa-f]{6}$/.test(value)) return

        root.foregroundAnimationEnabled = false
        root.transparentForeground = value
        if (root.requestedTransparent) {
          root.useTransparentForeground = true
          root.transparent = true
        }
        root.restoreForegroundAnimation()
      }
    }
  }

  FileView {
    path: root.stateHome + "/omarchy/current"
    watchChanges: true
    printErrors: false
    onFileChanged: root.scheduleTransparentForegroundRefresh()
  }

  function runProcess(process) {
    if (!process.running)
      process.running = true
  }

  function showTooltip(target, text) {
    clearTooltip()

    if (!targetTooltipHovered(target) || !text) {
      tooltipRequest += 1
      return
    }

    var request = tooltipRequest + 1
    tooltipRequest = request
    pendingTooltipTarget = target
    pendingTooltipText = text

    Qt.callLater(function() {
      if (request !== tooltipRequest) return
      if (!targetTooltipHovered(pendingTooltipTarget)) {
        clearTooltip()
        return
      }
      tooltipTarget = pendingTooltipTarget
      tooltipText = pendingTooltipText
      pendingTooltipTarget = null
      pendingTooltipText = ""
      tooltipTimer.restart()
    })
  }

  function hideTooltip(target) {
    if (tooltipTarget !== target && pendingTooltipTarget !== target) return

    tooltipRequest += 1
    clearTooltip()
  }

  Timer {
    id: tooltipTimer
    interval: 400
    onTriggered: {
      if (root.targetTooltipHovered(root.tooltipTarget)) root.tooltipShown = true
      else root.clearTooltip()
    }
  }

  Timer {
    interval: 100
    running: root.tooltipShown
    repeat: true
    onTriggered: if (!root.targetTooltipHovered(root.tooltipTarget)) root.hideTooltip(root.tooltipTarget)
  }

  // Presence of the `bar-off` flag = bar hidden. Watching the parent toggles
  // directory because FileView can't observe a file that doesn't exist yet,
  // and the flag is created/removed by `omarchy-toggle-bar`.
  Process {
    id: barHiddenProbe
    running: true
    command: ["bash", "-c", "[[ -f $HOME/.local/state/omarchy/toggles/bar-off ]] && echo yes || echo no"]
    stdout: SplitParser {
      onRead: function(line) {
        var hidden = String(line).trim() === "yes"
        root.barHidden = hidden
        if (root.appIsFullscreen) {
          root.fullscreenBarsRevealed = !hidden
        } else {
          root.fullscreenBarsRevealed = false
        }
      }
    }
  }
  FileView {
    path: root.home + "/.local/state/omarchy/toggles"
    watchChanges: true
    printErrors: false
    onFileChanged: barHiddenProbe.running = true
  }

  // The directory watch can permanently stop delivering events after flag
  // changes land in quick succession, stranding the bar off screen until the
  // shell restarts. `omarchy-toggle-bar` nudges this after flipping the flag
  // so the probe re-reads it even when the watch has gone quiet.
  IpcHandler {
    id: omarchyBarIpc
    target: "omarchy.bar"

    Component.onCompleted: {
      try {
        if (typeof Commons !== "undefined" && Commons.IpcRegistry) {
          Commons.IpcRegistry.register(omarchyBarIpc)
        } else if (typeof IpcRegistry !== "undefined") {
          IpcRegistry.register(omarchyBarIpc)
        }
      } catch (e) {}
    }
    Component.onDestruction: {
      try {
        if (typeof Commons !== "undefined" && Commons.IpcRegistry) {
          Commons.IpcRegistry.unregister(omarchyBarIpc)
        } else if (typeof IpcRegistry !== "undefined") {
          IpcRegistry.unregister(omarchyBarIpc)
        }
      } catch (e) {}
    }

    // Start rather than restart: a probe already in flight was launched by the
    // directory watch after the flag flipped, so its answer is current, and
    // killing it here can swallow the result entirely.
    function syncHidden() {
      barHiddenProbe.running = true
    }
  }

  IpcHandler {
    id: midnightDollBarIpc
    target: "midnight-doll.bar"

    Component.onCompleted: {
      try {
        if (typeof Commons !== "undefined" && Commons.IpcRegistry) {
          Commons.IpcRegistry.register(midnightDollBarIpc)
        } else if (typeof IpcRegistry !== "undefined") {
          IpcRegistry.register(midnightDollBarIpc)
        }
      } catch (e) {}
    }
    Component.onDestruction: {
      try {
        if (typeof Commons !== "undefined" && Commons.IpcRegistry) {
          Commons.IpcRegistry.unregister(midnightDollBarIpc)
        } else if (typeof IpcRegistry !== "undefined") {
          IpcRegistry.unregister(midnightDollBarIpc)
        }
      } catch (e) {}
    }

    function toggleTransparency() {
      root.toggleTransparency()
    }

    function triggerWidget(id: string): string {
      for (var i = 0; i < moduleSlots.length; i++) {
        var slot = moduleSlots[i]
        if (slot && slot.moduleName === id) {
          var ai = slot.activeItem
          var hi = slot.hostItem
          var res = "slot: ai=" + (ai ? "yes" : "no") + " hi=" + (hi ? "yes" : "no")
          if (ai) {
            res += " ai.open=" + typeof ai.open + " ai.opened=" + ai.opened + " ai.visible=" + ai.visible
          }
          if (hi) {
            res += " hi.open=" + typeof hi.open + " hi.opened=" + hi.opened
          }
          if (ai && typeof ai.open === "function") {
            ai.open()
            res += " -> called ai.open()"
          } else if (ai && typeof ai.togglePanel === "function") {
            ai.togglePanel()
            res += " -> called ai.togglePanel()"
          } else if (hi && typeof hi.open === "function") {
            hi.open()
            res += " -> called hi.open()"
          }
          return res
        }
      }
      return "not found"
    }

    function closeWidget(id: string): string {
      for (var i = 0; i < moduleSlots.length; i++) {
        var slot = moduleSlots[i]
        if (slot && slot.moduleName === id) {
          var ai = slot.activeItem
          if (ai && typeof ai.close === "function") {
            ai.close()
            return "closed"
          }
        }
      }
      return "not found"
    }

    function toggleWidget(id: string): string {
      for (var i = 0; i < moduleSlots.length; i++) {
        var slot = moduleSlots[i]
        if (slot && slot.moduleName === id) {
          var ai = slot.activeItem
          if (ai) {
            if (ai.opened) {
              if (typeof ai.close === "function") ai.close()
              return "closed"
            } else {
              if (typeof ai.open === "function") ai.open()
              return "opened"
            }
          }
        }
      }
      return "not found"
    }

    function getBarGeometry(): string {
      return JSON.stringify(root.debugBarGeometry())
    }

    function getTransparencyState(): string {
      return "transparent=" + root.transparent + " requested=" + root.requestedTransparent
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      MidnightLeftPanel {
        required property var modelData

        screen: modelData
      }
    }
  }


  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarPanel {
        required property var modelData

        screen: modelData
      }
    }
  }


  Variants {
    model: Quickshell.screens

    delegate: Component {
      MidnightShortcutEditorDialog {
        required property var modelData

        ghostScreen: modelData
      }
    }
  }

  MidnightThemeCenterWindow {
    id: themeCenterFloatingWindow
  }

  Connections {
    target: root
    function onMidnightThemeCenterOpenChanged() {
      if (themeCenterFloatingWindow) {
        themeCenterFloatingWindow.visible = root.isMidnightDoll && root.midnightThemeCenterOpen
      }
    }
  }

  IpcHandler {
    id: controlCenterIpc
    target: "midnight-doll.control-center"

    Component.onCompleted: {
      try {
        if (typeof Commons !== "undefined" && Commons.IpcRegistry) {
          Commons.IpcRegistry.register(controlCenterIpc)
        } else if (typeof IpcRegistry !== "undefined") {
          IpcRegistry.register(controlCenterIpc)
        }
      } catch (e) {}
    }
    Component.onDestruction: {
      try {
        if (typeof Commons !== "undefined" && Commons.IpcRegistry) {
          Commons.IpcRegistry.unregister(controlCenterIpc)
        } else if (typeof IpcRegistry !== "undefined") {
          IpcRegistry.unregister(controlCenterIpc)
        }
      } catch (e) {}
    }
    function toggle() {
      root.midnightThemeCenterOpen = !root.midnightThemeCenterOpen
    }
    function open() {
      root.midnightThemeCenterOpen = true
    }
    function close() {
      root.midnightThemeCenterOpen = false
    }
    function setOpacity(val: real) {
      root.setBarOpacity(Number(val))
    }
    function setTab(idx: int) {
      if (themeCenterFloatingWindow) themeCenterFloatingWindow.activeTab = Number(idx)
    }
    function setIcon(glyph: string) {
      root.saveHudBranding(String(glyph))
    }
    function setIconColor(colorMode: string) {
      root.saveHudBranding(undefined, String(colorMode))
    }
    function setTitle(title: string) {
      root.saveHudBranding(undefined, undefined, String(title))
    }
    function setTitleColor(colorMode: string) {
      root.saveHudBranding(undefined, undefined, undefined, String(colorMode))
    }
    function setSubtitle(sub: string) {
      root.saveHudBranding(undefined, undefined, undefined, undefined, String(sub))
    }
    function setSubtitleColor(colorMode: string) {
      root.saveHudBranding(undefined, undefined, undefined, undefined, undefined, String(colorMode))
    }
    function resetBranding() {
      root.resetHudBrandingDefaults()
    }
    function toggleMeter(meter: string) {
      root.toggleHudMeter(String(meter))
    }
    function setMetersPreset(preset: string) {
      root.setHudMetersPreset(String(preset))
    }
  }

  component MidnightShortcutEditorDialog: PanelWindow {
    id: shortcutModalWindow
    required property var ghostScreen
    screen: ghostScreen

    visible: root.isMidnightDoll && root.midnightShortcutEditorOpen
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-midnight-shortcuts-modal"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.midnightShortcutEditorOpen = false
    }

    Rectangle {
      anchors.centerIn: parent
      width: 480
      height: 520
      color: Commons.Color.popups.background
      border.color: Commons.Color.accent
      border.width: 2
      radius: 0

      MouseArea {
        anchors.fill: parent
      }

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 8

        RowLayout {
          Layout.fillWidth: true
          Text {
            text: "LAUNCHER SHORTCUTS"
            font.family: root.fontFamily
            font.bold: true
            font.pixelSize: Style.font.title
            color: Commons.Color.accent
            Layout.fillWidth: true
          }
          Button {
            text: "✕"
            onClicked: root.midnightShortcutEditorOpen = false
          }
        }

        ListView {
          id: shortcutsView
          Layout.fillWidth: true
          Layout.preferredHeight: 160
          clip: true
          model: root.midnightShortcutsList

          delegate: Rectangle {
            required property var modelData
            required property int index

            width: shortcutsView.width
            height: 32
            color: index % 2 === 0 ? Qt.rgba(1, 1, 1, 0.04) : "transparent"
            radius: 0

            RowLayout {
              anchors.fill: parent
              anchors.margins: 3
              spacing: 4

              Text {
                text: modelData.glyph || "󰣇"
                font.family: root.fontFamily
                font.pixelSize: 14
                color: root.urgent
              }

              Text {
                text: modelData.name || ""
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: Style.font.body
                color: Commons.Color.foreground
                Layout.preferredWidth: 90
                elide: Text.ElideRight
              }

              Text {
                text: modelData.command || ""
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                color: Qt.rgba(1, 1, 1, 0.6)
                Layout.fillWidth: true
                elide: Text.ElideRight
              }

              Button {
                text: "▲"
                enabled: index > 0
                implicitWidth: 22
                implicitHeight: 22
                onClicked: {
                  var copy = root.midnightShortcutsList.slice()
                  var temp = copy[index - 1]
                  copy[index - 1] = copy[index]
                  copy[index] = temp
                  root.saveMidnightShortcuts(copy)
                }
              }

              Button {
                text: "▼"
                enabled: index < root.midnightShortcutsList.length - 1
                implicitWidth: 22
                implicitHeight: 22
                onClicked: {
                  var copy = root.midnightShortcutsList.slice()
                  var temp = copy[index + 1]
                  copy[index + 1] = copy[index]
                  copy[index] = temp
                  root.saveMidnightShortcuts(copy)
                }
              }

              Button {
                text: "🗑"
                implicitWidth: 22
                implicitHeight: 22
                onClicked: {
                  var copy = root.midnightShortcutsList.slice()
                  copy.splice(index, 1)
                  root.saveMidnightShortcuts(copy)
                }
              }
            }
          }
        }

        Rectangle {
          Layout.fillWidth: true
          height: 1
          color: Qt.rgba(1, 1, 1, 0.12)
        }

        RowLayout {
          Layout.fillWidth: true
          Text {
            text: "SELECT ICON PRESET"
            font.family: root.fontFamily
            font.bold: true
            font.pixelSize: Style.font.caption
            color: Commons.Color.accent
            Layout.fillWidth: true
          }
          Button {
            text: "󰌹 NERD FONTS CHEAT SHEET"
            onClicked: root.run("xdg-open 'https://www.nerdfonts.com/cheat-sheet'")
          }
        }

        Flow {
          Layout.fillWidth: true
          spacing: 4

          Repeater {
            model: [
              { name: "Terminal", glyph: "󰞷", cmd: "ghostty" },
              { name: "Browser", glyph: "󰇧", cmd: "google-chrome-stable" },
              { name: "Files", glyph: "󰉋", cmd: "nautilus" },
              { name: "Code", glyph: "󰨞", cmd: "code" },
              { name: "Agent", glyph: "󰧑", cmd: "ghostty" },
              { name: "Discord", glyph: "󰙯", cmd: "discord" },
              { name: "Spotify", glyph: "󰓇", cmd: "spotify" },
              { name: "Steam", glyph: "󰊴", cmd: "steam" },
              { name: "Music", glyph: "󰝚", cmd: "ghostty" },
              { name: "Settings", glyph: "󰒓", cmd: "omarchy-menu" },
              { name: "Omarchy", glyph: "󰣇", cmd: "omarchy-menu" },
              { name: "Video", glyph: "󰕧", cmd: "mpv" },
              { name: "Camera", glyph: "󰄀", cmd: "cheese" },
              { name: "Database", glyph: "󰆼", cmd: "dbeaver" }
            ]

            delegate: Rectangle {
              required property var modelData
              width: 26
              height: 26
              color: iconHover.hovered ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.05)
              border.color: newGlyphField.text === modelData.glyph ? Commons.Color.accent : "transparent"
              border.width: 1
              radius: 0

              HoverHandler { id: iconHover }

              Text {
                anchors.centerIn: parent
                text: modelData.glyph
                font.family: root.fontFamily
                font.pixelSize: 14
                color: root.foreground
              }

              MouseArea {
                anchors.fill: parent
                onClicked: {
                  newGlyphField.text = modelData.glyph
                  if (!newNameField.text) newNameField.text = modelData.name
                  if (!newCmdField.text) newCmdField.text = modelData.cmd
                }
              }
            }
          }
        }

        Rectangle {
          Layout.fillWidth: true
          height: 1
          color: Qt.rgba(1, 1, 1, 0.12)
        }

        RowLayout {
          Layout.fillWidth: true
          Text {
            text: "ADD CUSTOM SHORTCUT"
            font.family: root.fontFamily
            font.bold: true
            font.pixelSize: Style.font.caption
            color: Commons.Color.foreground
            Layout.fillWidth: true
          }
          Text {
            text: "Paste glyphs from nerdfonts.com/cheat-sheet"
            font.family: root.fontFamily
            font.pixelSize: 10
            color: Qt.rgba(1, 1, 1, 0.45)
          }
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 6

          TextField {
            id: newNameField
            placeholderText: "Name"
            font.family: root.fontFamily
            Layout.preferredWidth: 100
            color: Commons.Color.foreground
          }

          TextField {
            id: newGlyphField
            placeholderText: "󰨞 (NF)"
            font.family: root.fontFamily
            Layout.preferredWidth: 60
            color: root.urgent
            horizontalAlignment: Text.AlignHCenter
          }

          TextField {
            id: newCmdField
            placeholderText: "Command (e.g. ghostty -e btop)"
            font.family: root.fontFamily
            Layout.fillWidth: true
            color: Commons.Color.foreground
          }
        }

        Button {
          text: "+ ADD SHORTCUT"
          Layout.fillWidth: true
          onClicked: {
            if (newNameField.text.trim() && newCmdField.text.trim()) {
              var copy = root.midnightShortcutsList.slice()
              copy.push({
                name: newNameField.text.trim(),
                glyph: newGlyphField.text.trim() || "󰣇",
                command: newCmdField.text.trim()
              })
              root.saveMidnightShortcuts(copy)
              newNameField.text = ""
              newGlyphField.text = ""
              newCmdField.text = ""
            }
          }
        }
      }
    }
  }

  component MidnightThemeCenterWindow: FloatingWindow {
    id: themeCenterWindow
    title: "Midnight Doll // Control Center"
    color: "#050505"
    implicitWidth: 800
    implicitHeight: 700
    minimumSize: Qt.size(760, 600)
    visible: root.isMidnightDoll && root.midnightThemeCenterOpen
    property alias activeTab: modalContainer.activeTab

    onVisibleChanged: {
      if (!visible) {
        root.midnightThemeCenterOpen = false
      } else {
        modalFocusScope.forceActiveFocus()
      }
    }

    FocusScope {
      id: modalFocusScope
      anchors.fill: parent
      focus: true

      Keys.priority: Keys.BeforeItem
      Keys.onEscapePressed: function(event) {
        root.midnightThemeCenterOpen = false
        event.accepted = true
      }

      Rectangle {
        id: modalContainer
        anchors.fill: parent
        color: "#050505"
        border.color: Commons.Color.accent
        border.width: 2
        radius: 0

        property int activeTab: 0

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 16
          spacing: 10

          // 1. Header Bar (Draggable window header)
          RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MouseArea {
              Layout.fillWidth: true
              Layout.preferredHeight: 36
              acceptedButtons: Qt.LeftButton
              cursorShape: Qt.SizeAllCursor
              onPressed: {
                if (typeof themeCenterWindow.startSystemMove === "function") {
                  themeCenterWindow.startSystemMove()
                }
              }

              RowLayout {
                anchors.fill: parent
                spacing: 8

                Text {
                  text: "󰒓"
                  font.family: root.fontFamily
                  font.pixelSize: 22
                  color: Commons.Color.accent
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: 1

                  Text {
                    text: "MIDNIGHT-DOLL // CONTROL CENTER"
                    font.family: root.fontFamily
                    font.bold: true
                    font.pixelSize: Style.font.title
                    color: Commons.Color.accent
                  }

                  Text {
                    text: "CYBERDECK THEME ENGINE & CONTENT LOADER"
                    font.family: root.fontFamily
                    font.pixelSize: 10
                    color: Qt.rgba(1, 1, 1, 0.5)
                  }
                }
              }
            }

            Button {
              text: "✕"
              fontFamily: root.fontFamily
              fontSize: 12
              Layout.preferredWidth: 32
              Layout.preferredHeight: 32
              onClicked: root.midnightThemeCenterOpen = false
            }
          }

          // Cyberpunk separator
          Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Qt.rgba(1, 1, 1, 0.15)
          }

          // Persistent Live Preview Strip (Accurate 1:1 HUD & Hardware Telemetry Gauges)
          Rectangle {
            id: liveHudPreviewStrip
            Layout.fillWidth: true
            height: 44
            color: "#08080c"
            border.color: Commons.Color.accent
            border.width: 1

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 10
              anchors.rightMargin: 10
              spacing: 10

              // Left: HUD Menu Icon
              Rectangle {
                width: 26
                height: 26
                color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.15)
                border.color: Commons.Color.accent
                border.width: 1

                Text {
                  anchors.centerIn: parent
                  text: root.effectiveMenuIcon
                  font.family: root.fontFamily
                  font.pixelSize: 17
                  color: root.resolvedMenuIconColor
                }
              }

              // HUD Title // Sub-Text
              Row {
                spacing: 0
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  visible: root.effectiveHudTitle !== ""
                  text: root.effectiveHudTitle
                  font.family: root.fontFamily
                  font.bold: true
                  font.pixelSize: 11
                  color: root.resolvedHudTitleColor
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  visible: root.effectiveHudTitle !== "" && root.effectiveHudSubtitle !== ""
                  text: " // "
                  font.family: root.fontFamily
                  font.bold: true
                  font.pixelSize: 11
                  color: Qt.rgba(1, 1, 1, 0.4)
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  visible: root.effectiveHudSubtitle !== ""
                  text: root.effectiveHudSubtitle
                  font.family: root.fontFamily
                  font.bold: true
                  font.pixelSize: 11
                  color: root.resolvedHudSubtitleColor
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              // Divider
              Text {
                visible: root.hudMeterCpu || root.hudMeterFan || root.hudMeterRam || root.hudMeterDsk || root.hudMeterConns || root.hudMeterNet
                text: "|"
                font.family: root.fontFamily
                font.pixelSize: 9
                color: Qt.rgba(1, 1, 1, 0.22)
                anchors.verticalCenter: parent.verticalCenter
              }

              // Authentic Hardware Telemetry Usage Indicator matching MidnightSystemHud
              Row {
                spacing: 8
                anchors.verticalCenter: parent.verticalCenter

                // CPU Gauge
                Row {
                  visible: root.hudMeterCpu
                  spacing: 4
                  anchors.verticalCenter: parent.verticalCenter
                  Text {
                    text: "CPU"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    font.bold: true
                    color: root.secondaryColor
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Rectangle {
                    width: 22
                    height: 4
                    color: Qt.rgba(1, 1, 1, 0.15)
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                      anchors.left: parent.left
                      height: parent.height
                      width: Math.max(1, Math.round(parent.width * (root.liveCpuVal / 100.0)))
                      color: root.liveCpuVal > 80 ? root.urgent : Commons.Color.accent
                    }
                  }
                  Text {
                    text: root.liveCpuVal + "%"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    color: Commons.Color.foreground
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Text {
                    visible: root.liveCpuTemp > 0
                    text: root.liveCpuTemp + "°C"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    color: root.liveCpuTemp > 80 ? root.urgent : Commons.Color.foreground
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Divider
                Text {
                  visible: root.hudMeterCpu && (root.hudMeterFan || root.hudMeterRam || root.hudMeterDsk || root.hudMeterConns || root.hudMeterNet)
                  text: "|"
                  font.family: root.fontFamily
                  font.pixelSize: 8
                  color: Qt.rgba(1, 1, 1, 0.22)
                  anchors.verticalCenter: parent.verticalCenter
                }

                // FAN Gauge
                Row {
                  visible: root.hudMeterFan
                  spacing: 4
                  anchors.verticalCenter: parent.verticalCenter
                  Text {
                    text: "FAN"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    font.bold: true
                    color: root.secondaryColor
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Row {
                    spacing: 2
                    anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                      model: [35, 38]
                      Rectangle {
                        width: 3
                        height: 10
                        color: Qt.rgba(1, 1, 1, 0.15)
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                          anchors.bottom: parent.bottom
                          anchors.left: parent.left
                          anchors.right: parent.right
                          height: Math.max(1, Math.round(parent.height * (modelData / 100.0)))
                          color: Commons.Color.accent
                        }
                      }
                    }
                  }
                  Text {
                    text: "2.4k"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    color: Commons.Color.foreground
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Divider
                Text {
                  visible: root.hudMeterFan && (root.hudMeterRam || root.hudMeterDsk || root.hudMeterConns || root.hudMeterNet)
                  text: "|"
                  font.family: root.fontFamily
                  font.pixelSize: 8
                  color: Qt.rgba(1, 1, 1, 0.22)
                  anchors.verticalCenter: parent.verticalCenter
                }

                // RAM Gauge
                Row {
                  visible: root.hudMeterRam
                  spacing: 4
                  anchors.verticalCenter: parent.verticalCenter
                  Text {
                    text: "RAM"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    font.bold: true
                    color: root.secondaryColor
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Rectangle {
                    width: 22
                    height: 4
                    color: Qt.rgba(1, 1, 1, 0.15)
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                      anchors.left: parent.left
                      height: parent.height
                      width: Math.max(1, Math.round(parent.width * (root.liveMemVal / 100.0)))
                      color: root.liveMemVal > 85 ? root.urgent : Commons.Color.accent
                    }
                  }
                  Text {
                    text: root.liveMemVal + "%"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    color: Commons.Color.foreground
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Divider
                Text {
                  visible: root.hudMeterRam && (root.hudMeterDsk || root.hudMeterConns || root.hudMeterNet)
                  text: "|"
                  font.family: root.fontFamily
                  font.pixelSize: 8
                  color: Qt.rgba(1, 1, 1, 0.22)
                  anchors.verticalCenter: parent.verticalCenter
                }

                // DSK Gauge
                Row {
                  visible: root.hudMeterDsk
                  spacing: 4
                  anchors.verticalCenter: parent.verticalCenter
                  Text {
                    text: "DSK"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    font.bold: true
                    color: root.secondaryColor
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Rectangle {
                    width: 22
                    height: 4
                    color: Qt.rgba(1, 1, 1, 0.15)
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                      anchors.left: parent.left
                      height: parent.height
                      width: Math.max(1, Math.round(parent.width * (root.liveDskVal / 100.0)))
                      color: root.liveDskVal > 90 ? root.urgent : Commons.Color.accent
                    }
                  }
                  Text {
                    text: root.liveDskVal + "%"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    color: Commons.Color.foreground
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Divider
                Text {
                  visible: root.hudMeterDsk && (root.hudMeterConns || root.hudMeterNet)
                  text: "|"
                  font.family: root.fontFamily
                  font.pixelSize: 8
                  color: Qt.rgba(1, 1, 1, 0.22)
                  anchors.verticalCenter: parent.verticalCenter
                }

                // CONNS Gauge
                Row {
                  visible: root.hudMeterConns
                  spacing: 4
                  anchors.verticalCenter: parent.verticalCenter
                  Text {
                    text: "CONNS"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    font.bold: true
                    color: root.secondaryColor
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Text {
                    text: "14"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    color: Commons.Color.accent
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Divider
                Text {
                  visible: root.hudMeterConns && root.hudMeterNet
                  text: "|"
                  font.family: root.fontFamily
                  font.pixelSize: 8
                  color: Qt.rgba(1, 1, 1, 0.22)
                  anchors.verticalCenter: parent.verticalCenter
                }

                // NET Gauge
                Row {
                  visible: root.hudMeterNet
                  spacing: 4
                  anchors.verticalCenter: parent.verticalCenter
                  Text {
                    text: "NET"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    font.bold: true
                    color: root.secondaryColor
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Text {
                    text: "▲4.2K ▼28K"
                    font.family: root.fontFamily
                    font.pixelSize: 8
                    color: Commons.Color.accent
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }
              }

              Item { Layout.fillWidth: true }
            }
          }

          // Cyberpunk separator
          Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Qt.rgba(1, 1, 1, 0.15)
          }

          // 2. Navigation Tabs
          RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Button {
              text: "󰚌 BRANDING"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: modalContainer.activeTab === 0
              Layout.fillWidth: true
              onClicked: modalContainer.activeTab = 0
            }

            Button {
              text: "󰏘 ACCENTS"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: modalContainer.activeTab === 1
              Layout.fillWidth: true
              onClicked: modalContainer.activeTab = 1
            }

            Button {
              text: "󰍹 LAYOUT"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: modalContainer.activeTab === 2
              Layout.fillWidth: true
              onClicked: modalContainer.activeTab = 2
            }

            Button {
              text: "󰒓 WIDGETS"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: modalContainer.activeTab === 3
              Layout.fillWidth: true
              onClicked: modalContainer.activeTab = 3
            }

            Button {
              text: "󰘚 METERS"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: modalContainer.activeTab === 4
              Layout.fillWidth: true
              onClicked: modalContainer.activeTab = 4
            }

            Button {
              text: "󰈙 QUICK LINKS"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: modalContainer.activeTab === 5
              Layout.fillWidth: true
              onClicked: modalContainer.activeTab = 5
            }

            Button {
              text: "󰌌 SHORTCUTS"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: modalContainer.activeTab === 6
              Layout.fillWidth: true
              onClicked: modalContainer.activeTab = 6
            }
          }

          Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Qt.rgba(1, 1, 1, 0.1)
          }

          // 3. Tab Contents
          Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // TAB 0: HUD BRANDING (ICON, TITLE, SUB-TEXT & COLORS)
            ColumnLayout {
              id: tabHudBranding
              anchors.fill: parent
              visible: modalContainer.activeTab === 0
              spacing: 8

              property string iconColorMode: root.effectiveMenuIconColor
              property string titleColorMode: root.effectiveHudTitleColor
              property string subColorMode: root.effectiveHudSubtitleColor

              Connections {
                target: root
                function onEffectiveMenuIconColorChanged() {
                  tabHudBranding.iconColorMode = root.effectiveMenuIconColor
                }
                function onEffectiveHudTitleColorChanged() {
                  tabHudBranding.titleColorMode = root.effectiveHudTitleColor
                }
                function onEffectiveHudSubtitleColorChanged() {
                  tabHudBranding.subColorMode = root.effectiveHudSubtitleColor
                }
                function onEffectiveMenuIconChanged() {
                  if (!iconInputField.activeFocus) iconInputField.text = root.effectiveMenuIcon
                }
                function onEffectiveHudTitleChanged() {
                  if (!titleInputField.activeFocus) titleInputField.text = root.effectiveHudTitle
                }
                function onEffectiveHudSubtitleChanged() {
                  if (!subInputField.activeFocus) subInputField.text = root.effectiveHudSubtitle
                }
              }

              // 1. HUD MENU ICON
              RowLayout {
                Layout.fillWidth: true
                Text {
                  text: "HUD MENU ICON GLYPH & COLOR"
                  font.family: root.fontFamily
                  font.bold: true
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.accent
                  Layout.fillWidth: true
                }
              }

              Flow {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                  model: [
                    { icon: "󰚌", name: "Skull" },
                    { icon: "󰣇", name: "Arch" },
                    { icon: "󰅟", name: "Ghost" },
                    { icon: "󰈸", name: "Flame" },
                    { icon: "󰓥", name: "Hazard" },
                    { icon: "󰄛", name: "Cat" },
                    { icon: "󰒓", name: "Gear" },
                    { icon: "󱗗", name: "Term" },
                    { icon: "󰊠", name: "Pacman" },
                    { icon: "󰀘", name: "Tux" },
                    { icon: "󰚥", name: "Heart" },
                    { icon: "󰊤", name: "Git" }
                  ]

                  delegate: Rectangle {
                    required property var modelData

                    readonly property bool isSelected: iconInputField.text === modelData.icon

                    width: 54
                    height: 28
                    color: iconHover.hovered ? Qt.rgba(1, 1, 1, 0.12) : (isSelected ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25) : Qt.rgba(1, 1, 1, 0.04))
                    border.color: isSelected ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.2)
                    border.width: isSelected ? 2 : 1

                    HoverHandler { id: iconHover }

                    Text {
                      anchors.centerIn: parent
                      text: modelData.icon
                      font.family: root.fontFamily
                      font.pixelSize: 15
                      color: isSelected ? Commons.Color.accent : Commons.Color.foreground
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        iconInputField.text = modelData.icon
                        root.saveHudBranding(modelData.icon, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                      }
                    }
                  }
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                  text: "CUSTOM GLYPH:"
                  font.family: root.fontFamily
                  font.pixelSize: 11
                  color: Commons.Color.foreground
                  Layout.preferredWidth: 95
                }

                TextField {
                  id: iconInputField
                  text: root.effectiveMenuIcon
                  font.family: root.fontFamily
                  Layout.preferredWidth: 60
                  color: Commons.Color.foreground
                  horizontalAlignment: Text.AlignHCenter
                  onEditingFinished: {
                    root.saveHudBranding(text, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                Rectangle {
                  width: 28
                  height: 28
                  color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.15)
                  border.color: Commons.Color.accent
                  border.width: 1

                  Text {
                    anchors.centerIn: parent
                    text: iconInputField.text
                    font.family: root.fontFamily
                    font.pixelSize: 17
                    color: root.resolveHudColor(tabHudBranding.iconColorMode, Commons.Color.accent)
                  }
                }

                Text {
                  text: "COLOR:"
                  font.family: root.fontFamily
                  font.pixelSize: 11
                  color: Commons.Color.foreground
                  leftPadding: 6
                }

                Button {
                  text: "PRIMARY"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.iconColorMode === "primary"
                  bordered: true
                  accent: Commons.Color.accent
                  onClicked: {
                    tabHudBranding.iconColorMode = "primary"
                    root.saveHudBranding(iconInputField.text, "primary", titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                Button {
                  text: "COMPLIMENT"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.iconColorMode === "secondary"
                  bordered: true
                  accent: root.secondaryColor
                  onClicked: {
                    tabHudBranding.iconColorMode = "secondary"
                    root.saveHudBranding(iconInputField.text, "secondary", titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                Button {
                  text: "WHITE"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.iconColorMode === "white"
                  bordered: true
                  accent: "#ffffff"
                  onClicked: {
                    tabHudBranding.iconColorMode = "white"
                    root.saveHudBranding(iconInputField.text, "white", titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                TextField {
                  id: iconCustomHexField
                  text: tabHudBranding.iconColorMode.charAt(0) === "#" ? tabHudBranding.iconColorMode : ""
                  placeholderText: "#HEX"
                  font.family: root.fontFamily
                  Layout.preferredWidth: 70
                  color: Commons.Color.foreground
                  onEditingFinished: {
                    if (text.match(/^#[0-9a-fA-F]{6}$/)) {
                      tabHudBranding.iconColorMode = text
                      root.saveHudBranding(iconInputField.text, text, titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                    }
                  }
                }

                Rectangle {
                  width: 24
                  height: 24
                  color: root.resolveHudColor(tabHudBranding.iconColorMode, Commons.Color.accent)
                  border.color: Qt.rgba(1, 1, 1, 0.3)
                  border.width: 1
                }
              }

              Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Qt.rgba(1, 1, 1, 0.1)
              }

              // 2. HUD TITLE TEXT
              RowLayout {
                Layout.fillWidth: true
                Text {
                  text: "HUD TITLE TEXT & COLOR"
                  font.family: root.fontFamily
                  font.bold: true
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.accent
                  Layout.fillWidth: true
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                  text: "TITLE STRING:"
                  font.family: root.fontFamily
                  font.pixelSize: 11
                  color: Commons.Color.foreground
                  Layout.preferredWidth: 95
                }

                TextField {
                  id: titleInputField
                  text: root.effectiveHudTitle
                  font.family: root.fontFamily
                  Layout.fillWidth: true
                  color: Commons.Color.foreground
                  onEditingFinished: {
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, text, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                Text {
                  text: "COLOR:"
                  font.family: root.fontFamily
                  font.pixelSize: 11
                  color: Commons.Color.foreground
                  leftPadding: 6
                }

                Button {
                  text: "PRIMARY"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.titleColorMode === "primary"
                  bordered: true
                  accent: Commons.Color.accent
                  onClicked: {
                    tabHudBranding.titleColorMode = "primary"
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, "primary", subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                Button {
                  text: "COMPLIMENT"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.titleColorMode === "secondary"
                  bordered: true
                  accent: root.secondaryColor
                  onClicked: {
                    tabHudBranding.titleColorMode = "secondary"
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, "secondary", subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                Button {
                  text: "WHITE"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.titleColorMode === "white"
                  bordered: true
                  accent: "#ffffff"
                  onClicked: {
                    tabHudBranding.titleColorMode = "white"
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, "white", subInputField.text, tabHudBranding.subColorMode)
                  }
                }

                TextField {
                  id: titleCustomHexField
                  text: tabHudBranding.titleColorMode.charAt(0) === "#" ? tabHudBranding.titleColorMode : ""
                  placeholderText: "#HEX"
                  font.family: root.fontFamily
                  Layout.preferredWidth: 70
                  color: Commons.Color.foreground
                  onEditingFinished: {
                    if (text.match(/^#[0-9a-fA-F]{6}$/)) {
                      tabHudBranding.titleColorMode = text
                      root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, text, subInputField.text, tabHudBranding.subColorMode)
                    }
                  }
                }

                Rectangle {
                  width: 24
                  height: 24
                  color: root.resolveHudColor(tabHudBranding.titleColorMode, root.secondaryColor)
                  border.color: Qt.rgba(1, 1, 1, 0.3)
                  border.width: 1
                }
              }

              // Quick Title Presets
              RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                  text: "PRESETS:"
                  font.family: root.fontFamily
                  font.pixelSize: 10
                  color: Qt.rgba(1, 1, 1, 0.45)
                  Layout.preferredWidth: 95
                }

                Repeater {
                  model: ["MIDNIGHT-DOLL", "CYBERDECK", "ARCH LINUX", "TERMINAL"]
                  Button {
                    text: modelData
                    fontFamily: root.fontFamily
                    fontSize: 9
                    selected: titleInputField.text === modelData
                    onClicked: {
                      titleInputField.text = modelData
                      root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, modelData, tabHudBranding.titleColorMode, subInputField.text, tabHudBranding.subColorMode)
                    }
                  }
                }
              }

              Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Qt.rgba(1, 1, 1, 0.1)
              }

              // 3. HUD SUB-TEXT
              RowLayout {
                Layout.fillWidth: true
                Text {
                  text: "HUD SUB-TEXT & COLOR"
                  font.family: root.fontFamily
                  font.bold: true
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.accent
                  Layout.fillWidth: true
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                  text: "SUB-TEXT:"
                  font.family: root.fontFamily
                  font.pixelSize: 11
                  color: Commons.Color.foreground
                  Layout.preferredWidth: 95
                }

                TextField {
                  id: subInputField
                  text: root.effectiveHudSubtitle
                  font.family: root.fontFamily
                  Layout.fillWidth: true
                  color: Commons.Color.foreground
                  onEditingFinished: {
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, text, tabHudBranding.subColorMode)
                  }
                }

                Text {
                  text: "COLOR:"
                  font.family: root.fontFamily
                  font.pixelSize: 11
                  color: Commons.Color.foreground
                  leftPadding: 6
                }

                Button {
                  text: "PRIMARY"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.subColorMode === "primary"
                  bordered: true
                  accent: Commons.Color.accent
                  onClicked: {
                    tabHudBranding.subColorMode = "primary"
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, "primary")
                  }
                }

                Button {
                  text: "COMPLIMENT"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.subColorMode === "secondary"
                  bordered: true
                  accent: root.secondaryColor
                  onClicked: {
                    tabHudBranding.subColorMode = "secondary"
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, "secondary")
                  }
                }

                Button {
                  text: "WHITE"
                  fontFamily: root.fontFamily
                  fontSize: 10
                  selected: tabHudBranding.subColorMode === "white"
                  bordered: true
                  accent: "#ffffff"
                  onClicked: {
                    tabHudBranding.subColorMode = "white"
                    root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, "white")
                  }
                }

                TextField {
                  id: subCustomHexField
                  text: tabHudBranding.subColorMode.charAt(0) === "#" ? tabHudBranding.subColorMode : ""
                  placeholderText: "#HEX"
                  font.family: root.fontFamily
                  Layout.preferredWidth: 70
                  color: Commons.Color.foreground
                  onEditingFinished: {
                    if (text.match(/^#[0-9a-fA-F]{6}$/)) {
                      tabHudBranding.subColorMode = text
                      root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, subInputField.text, text)
                    }
                  }
                }

                Rectangle {
                  width: 24
                  height: 24
                  color: root.resolveHudColor(tabHudBranding.subColorMode, Commons.Color.accent)
                  border.color: Qt.rgba(1, 1, 1, 0.3)
                  border.width: 1
                }
              }

              // Quick Subtitle Presets
              RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                  text: "PRESETS:"
                  font.family: root.fontFamily
                  font.pixelSize: 10
                  color: Qt.rgba(1, 1, 1, 0.45)
                  Layout.preferredWidth: 95
                }

                Repeater {
                  model: ["HUD", "CORE", "DECK", "ROOT", "SHELL"]
                  Button {
                    text: modelData
                    fontFamily: root.fontFamily
                    fontSize: 9
                    selected: subInputField.text === modelData
                    onClicked: {
                      subInputField.text = modelData
                      root.saveHudBranding(iconInputField.text, tabHudBranding.iconColorMode, titleInputField.text, tabHudBranding.titleColorMode, modelData, tabHudBranding.subColorMode)
                    }
                  }
                }
              }

              Item { Layout.fillHeight: true }

              // Action row at bottom of Tab 0
              RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Button {
                  text: "↺ RESET BRANDING DEFAULTS"
                  fontFamily: root.fontFamily
                  accent: Commons.Color.accent
                  bordered: true
                  Layout.preferredWidth: 230
                  Layout.preferredHeight: 36
                  onClicked: {
                    root.resetHudBrandingDefaults()
                    iconInputField.text = root.menuIcon
                    tabHudBranding.iconColorMode = "primary"
                    titleInputField.text = root.hudTitle
                    tabHudBranding.titleColorMode = "secondary"
                    subInputField.text = root.hudSubtitle
                    tabHudBranding.subColorMode = "primary"
                  }
                }

                Button {
                  text: "⚡ SAVE & APPLY BRANDING LIVE"
                  fontFamily: root.fontFamily
                  accent: Commons.Color.accent
                  bordered: true
                  selected: true
                  Layout.fillWidth: true
                  Layout.preferredHeight: 36
                  onClicked: {
                    root.saveHudBranding(
                      iconInputField.text.trim() || root.menuIcon,
                      tabHudBranding.iconColorMode,
                      titleInputField.text.trim(),
                      tabHudBranding.titleColorMode,
                      subInputField.text.trim(),
                      tabHudBranding.subColorMode
                    )
                  }
                }
              }
            }

            // TAB 1: ACCENTS & PALETTE
            ColumnLayout {
              id: tab1Layout
              anchors.fill: parent
              visible: modalContainer.activeTab === 1
              spacing: 10

              property string priColor: root.midnightConfig.primaryAccent || Commons.Color.accent || "#ff51c5"
              property string secColor: root.midnightConfig.secondaryAccent || root.secondaryColor || "#bb9af7"

              Text {
                text: "CYBERDECK PALETTE PRESETS"
              font.family: root.fontFamily
              font.bold: true
              font.pixelSize: Style.font.caption
              color: Commons.Color.accent
            }

            Flow {
              Layout.fillWidth: true
              spacing: 6

              Repeater {
                model: [
                  { name: "Doll Pink", pri: "#ff51c5", sec: "#bb9af7" },
                  { name: "Matrix Green", pri: "#00ff9f", sec: "#00f0ff" },
                  { name: "Cyber Cyan", pri: "#00f0ff", sec: "#ff51c5" },
                  { name: "Ghost Violet", pri: "#bb9af7", sec: "#00f0ff" },
                  { name: "Crimson Red", pri: "#ff3366", sec: "#00f0ff" },
                  { name: "Volt Yellow", pri: "#ffe600", sec: "#bb9af7" },
                  { name: "Solar Orange", pri: "#ff8800", sec: "#00f0ff" },
                  { name: "Ice Blue", pri: "#7da6ff", sec: "#ff51c5" },
                  { name: "Pure White", pri: "#ffffff", sec: "#767676" }
                ]

                delegate: Rectangle {
                  required property var modelData

                  width: 130
                  height: 32
                  color: presetHover.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.04)
                  border.color: priInputField.text.toLowerCase() === modelData.pri.toLowerCase() ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.2)
                  border.width: priInputField.text.toLowerCase() === modelData.pri.toLowerCase() ? 2 : 1

                  HoverHandler { id: presetHover }

                  RowLayout {
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 6

                    Rectangle {
                      width: 14
                      height: 14
                      color: modelData.pri
                    }

                    Rectangle {
                      width: 14
                      height: 14
                      color: modelData.sec
                    }

                    Text {
                      text: modelData.name
                      font.family: root.fontFamily
                      font.pixelSize: 11
                      color: Commons.Color.foreground
                      Layout.fillWidth: true
                      elide: Text.ElideRight
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      priInputField.text = modelData.pri
                      secInputField.text = modelData.sec
                    }
                  }
                }
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: 1
              color: Qt.rgba(1, 1, 1, 0.1)
            }

            Text {
              text: "CUSTOM HEX CODES"
              font.family: root.fontFamily
              font.bold: true
              font.pixelSize: Style.font.caption
              color: Commons.Color.accent
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 10

              Text {
                text: "PRIMARY:"
                font.family: root.fontFamily
                font.pixelSize: 11
                color: Commons.Color.foreground
                Layout.preferredWidth: 90
              }

              TextField {
                id: priInputField
                text: root.midnightConfig.primaryAccent || Commons.Color.accent || "#ff51c5"
                font.family: root.fontFamily
                Layout.fillWidth: true
                color: Commons.Color.foreground
              }

              Rectangle {
                width: 28
                height: 28
                color: priInputField.text.match(/^#[0-9a-fA-F]{6}$/) ? priInputField.text : "transparent"
                border.color: Qt.rgba(1, 1, 1, 0.3)
                border.width: 1
              }
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 10

              Text {
                text: "COMPLIMENT:"
                font.family: root.fontFamily
                font.pixelSize: 11
                color: Commons.Color.foreground
                Layout.preferredWidth: 90
              }

              TextField {
                id: secInputField
                text: root.midnightConfig.secondaryAccent || root.secondaryColor || "#bb9af7"
                font.family: root.fontFamily
                Layout.fillWidth: true
                color: Commons.Color.foreground
              }

              Rectangle {
                width: 28
                height: 28
                color: secInputField.text.match(/^#[0-9a-fA-F]{6}$/) ? secInputField.text : "transparent"
                border.color: Qt.rgba(1, 1, 1, 0.3)
                border.width: 1
              }
            }

            Item { Layout.fillHeight: true }

            Button {
              text: "⚡ APPLY ACCENTS LIVE ACROSS SYSTEM"
              fontFamily: root.fontFamily
              accent: Commons.Color.accent
              bordered: true
              selected: true
              Layout.fillWidth: true
              Layout.preferredHeight: 38
              onClicked: {
                var pri = priInputField.text.trim()
                var sec = secInputField.text.trim()
                if (pri) {
                  var cfg = Object.assign({}, root.midnightConfig, {
                    primaryAccent: pri,
                    secondaryAccent: sec
                  })
                  root.saveMidnightConfig(cfg)
                  root.run(root.midnightThemeDir + "/bin/set-accent.sh '" + pri + "' '" + sec + "'")
                  root.midnightThemeCenterOpen = false
                }
              }
            }
          }

          // TAB 2: BAR & LAYOUT
          ColumnLayout {
            anchors.fill: parent
            visible: modalContainer.activeTab === 2
            spacing: 12

            Text {
              text: "BAR STRUCTURE"
              font.family: root.fontFamily
              font.bold: true
              font.pixelSize: Style.font.caption
              color: Commons.Color.accent
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 10

              Button {
                text: "󰍹 DUAL BAR (TOP HUD + SIDE RAIL)"
                fontFamily: root.fontFamily
                selected: root.sideBarEnabled
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: {
                  var cfg = Object.assign({}, root.midnightConfig, { sideBarEnabled: true })
                  root.saveMidnightConfig(cfg)
                }
              }

              Button {
                text: "󰍺 SINGLE BAR (TOP HUD ONLY)"
                fontFamily: root.fontFamily
                selected: !root.sideBarEnabled
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: {
                  var cfg = Object.assign({}, root.midnightConfig, { sideBarEnabled: false })
                  root.saveMidnightConfig(cfg)
                }
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: 1
              color: Qt.rgba(1, 1, 1, 0.1)
            }

            Text {
              text: "SIDE RAIL DOCK POSITION"
              font.family: root.fontFamily
              font.bold: true
              font.pixelSize: Style.font.caption
              color: Commons.Color.accent
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 10

              Button {
                text: "󰁍 LEFT RAIL"
                fontFamily: root.fontFamily
                selected: root.sideBarPosition === "left"
                enabled: root.sideBarEnabled
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: {
                  var cfg = Object.assign({}, root.midnightConfig, { sideBarPosition: "left" })
                  root.saveMidnightConfig(cfg)
                }
              }

              Button {
                text: "󰁔 RIGHT RAIL"
                fontFamily: root.fontFamily
                selected: root.sideBarPosition === "right"
                enabled: root.sideBarEnabled
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: {
                  var cfg = Object.assign({}, root.midnightConfig, { sideBarPosition: "right" })
                  root.saveMidnightConfig(cfg)
                }
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: 1
              color: Qt.rgba(1, 1, 1, 0.1)
            }

            Text {
              text: "TOP HUD EDGE POSITION"
              font.family: root.fontFamily
              font.bold: true
              font.pixelSize: Style.font.caption
              color: Commons.Color.accent
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 10

              Button {
                text: "󰁞 TOP EDGE"
                fontFamily: root.fontFamily
                selected: root.position === "top"
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: root.setBarPosition("top")
              }

              Button {
                text: "󰁡 BOTTOM EDGE"
                fontFamily: root.fontFamily
                selected: root.position === "bottom"
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: root.setBarPosition("bottom")
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: 1
              color: Qt.rgba(1, 1, 1, 0.1)
            }

            RowLayout {
              Layout.fillWidth: true

              Text {
                text: "SURFACE BACKGROUND OPACITY"
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: Style.font.caption
                color: Commons.Color.accent
                Layout.fillWidth: true
              }

              Text {
                text: {
                  var pct = Math.round(root.barOpacity * 100)
                  var label = "SOLID"
                  if (pct === 0) label = "GLASS"
                  else if (pct <= 25) label = "TINT"
                  else if (pct <= 50) label = "SMOKE"
                  else if (pct <= 75) label = "SHADE"
                  return pct + "% [" + label + "]"
                }
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: 11
                color: root.barOpacity === 0 ? root.secondaryColor : Commons.Color.accent
              }
            }

            // Slider Track Item
            Item {
              id: opacitySlider
              Layout.fillWidth: true
              height: 32

              // Background rail track
              Rectangle {
                id: sliderTrack
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 8
                radius: 0
                color: "#121218"
                border.color: Qt.rgba(1, 1, 1, 0.2)
                border.width: 1

                // Active fill bar
                Rectangle {
                  anchors.left: parent.left
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  width: Math.max(0, Math.min(parent.width, parent.width * root.barOpacity))
                  color: Commons.Color.accent
                  opacity: 0.85
                }
              }

              // Cyberpunk Knob Handle
              Rectangle {
                id: sliderKnob
                width: 16
                height: 24
                radius: 0
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(opacitySlider.width - width, Math.round((opacitySlider.width - width) * root.barOpacity)))
                color: sliderMouse.containsMouse || sliderMouse.pressed ? "#ffffff" : Commons.Color.accent
                border.color: "#050505"
                border.width: 2

                Rectangle {
                  anchors.centerIn: parent
                  width: 2
                  height: 12
                  color: "#050505"
                }
              }

              MouseArea {
                id: sliderMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                preventStealing: true

                function updateFromPos(mouseX) {
                  var knobW = sliderKnob.width
                  var effectiveW = opacitySlider.width - knobW
                  if (effectiveW <= 0) return
                  var ratio = Math.max(0.0, Math.min(1.0, (mouseX - (knobW / 2)) / effectiveW))
                  root.setBarOpacity(ratio)
                }

                onPressed: function(mouse) {
                  updateFromPos(mouse.x)
                }

                onPositionChanged: function(mouse) {
                  if (pressed) {
                    updateFromPos(mouse.x)
                  }
                }
              }
            }

            // Preset Buttons Row
            RowLayout {
              Layout.fillWidth: true
              spacing: 6

              Button {
                text: "0% GLASS"
                fontFamily: root.fontFamily
                fontSize: 10
                selected: root.barOpacity === 0.0
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: root.setBarOpacity(0.0)
              }

              Button {
                text: "25% TINT"
                fontFamily: root.fontFamily
                fontSize: 10
                selected: Math.abs(root.barOpacity - 0.25) < 0.05
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: root.setBarOpacity(0.25)
              }

              Button {
                text: "50% SMOKE"
                fontFamily: root.fontFamily
                fontSize: 10
                selected: Math.abs(root.barOpacity - 0.50) < 0.05
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: root.setBarOpacity(0.50)
              }

              Button {
                text: "75% SHADE"
                fontFamily: root.fontFamily
                fontSize: 10
                selected: Math.abs(root.barOpacity - 0.75) < 0.05
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: root.setBarOpacity(0.75)
              }

              Button {
                text: "100% SOLID"
                fontFamily: root.fontFamily
                fontSize: 10
                selected: Math.abs(root.barOpacity - 1.0) < 0.05
                bordered: true
                accent: Commons.Color.accent
                Layout.fillWidth: true
                onClicked: root.setBarOpacity(1.0)
              }
            }

            Item { Layout.fillHeight: true }
          }

          // TAB 3: WIDGETS & CONTENT
          ColumnLayout {
            anchors.fill: parent
            visible: modalContainer.activeTab === 3
            spacing: 8

            RowLayout {
              Layout.fillWidth: true
              Text {
                text: "ACTIVE BAR MODULES (CLICK TO TOGGLE)"
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: Style.font.caption
                color: Commons.Color.accent
                Layout.fillWidth: true
              }

              Button {
                text: "↺ RESET DEFAULTS"
                fontFamily: root.fontFamily
                fontSize: 10
                onClicked: root.restoreMidnightDollDefaults()
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: 32
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.08)
              border.color: Commons.Color.accent
              border.width: 1

              RowLayout {
                anchors.fill: parent
                anchors.margins: 4
                spacing: 8
                Text {
                  text: "󰘚 SYSTEM TELEMETRY USAGE METERS & NET MONITORS"
                  font.family: root.fontFamily
                  font.bold: true
                  font.pixelSize: 10
                  color: Commons.Color.accent
                  Layout.fillWidth: true
                }
                Button {
                  text: "MANAGE USAGE METERS & TOOLS →"
                  fontFamily: root.fontFamily
                  fontSize: 9
                  accent: Commons.Color.accent
                  bordered: true
                  onClicked: modalContainer.activeTab = 4
                }
              }
            }

            ListView {
              id: widgetListView
              Layout.fillWidth: true
              Layout.fillHeight: true
              clip: true
              spacing: 4

              model: [
                { id: "midnight-doll.sys-hud", name: "System Telemetry HUD (CPU/GPU/RAM)", region: "midnightRight" },
                { id: "midnight-doll.visualizer", name: "Audio Spectrum Visualizer (CAVA)", region: "midnightRight" },
                { id: "omarchy.indicators", name: "Playback & Media Status", region: "center" },
                { id: "omarchy.clock", name: "Digital Clock & Seconds", region: "center" },
                { id: "omarchy.elsewhen", name: "World Clocks Matrix", region: "center" },
                { id: "omarchy.weather", name: "Weather Conditions Sensor", region: "center" },
                { id: "omarchy.system-update", name: "Pacman / AUR Package Updates", region: "center" },
                { id: "omarchy.workspaces", name: "Cyberdeck Workspaces", region: "left" },
                { id: "midnight-doll.notifications", name: "Notifications Panel", region: "left" },
                { id: "omarchy.keyboard-layout", name: "Keyboard Layout Locale", region: "right" },
                { id: "omarchy.tray", name: "System Tray Minimized Apps", region: "right" },
                { id: "omarchy.agents", name: "AI Agents Monitor", region: "right" },
                { id: "omarchy.audio", name: "Audio Volume Controller", region: "right" },
                { id: "omarchy.bluetooth", name: "Bluetooth Device Link", region: "right" },
                { id: "omarchy.network", name: "Network & Wi-Fi Monitor", region: "right" },
                { id: "omarchy.power", name: "Power & Battery Manager", region: "right" }
              ]

              delegate: Rectangle {
                required property var modelData
                required property int index

                readonly property bool isEnabled: root.isWidgetInLayout(modelData.id)

                width: widgetListView.width
                height: 32
                color: wHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : (index % 2 === 0 ? Qt.rgba(1, 1, 1, 0.03) : "transparent")
                border.color: isEnabled ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.4) : Qt.rgba(1, 1, 1, 0.1)
                border.width: 1

                HoverHandler { id: wHover }

                RowLayout {
                  anchors.fill: parent
                  anchors.margins: 4
                  spacing: 8

                  Rectangle {
                    width: 50
                    height: 18
                    color: isEnabled ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.1)
                    Text {
                      anchors.centerIn: parent
                      text: isEnabled ? "ON" : "OFF"
                      font.family: root.fontFamily
                      font.bold: true
                      font.pixelSize: 9
                      color: isEnabled ? "#010101" : Qt.rgba(1, 1, 1, 0.6)
                    }
                  }

                  Text {
                    text: modelData.name
                    font.family: root.fontFamily
                    font.pixelSize: 11
                    color: isEnabled ? Commons.Color.foreground : Qt.rgba(1, 1, 1, 0.4)
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                  }

                  Text {
                    text: "[" + modelData.region.toUpperCase() + "]"
                    font.family: root.fontFamily
                    font.pixelSize: 9
                    color: root.secondaryColor
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleBarWidget(modelData.id, modelData.region)
                }
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: 1
              color: Qt.rgba(1, 1, 1, 0.1)
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 8

              Text {
                text: "SIDE RAIL LAUNCHERS:"
                font.family: root.fontFamily
                font.pixelSize: 11
                color: Commons.Color.foreground
                Layout.fillWidth: true
              }

              Button {
                text: "󰐕 EDIT SHORTCUT ICONS"
                fontFamily: root.fontFamily
                fontSize: 11
                accent: Commons.Color.accent
                bordered: true
                onClicked: {
                  root.midnightThemeCenterOpen = false
                  root.midnightShortcutEditorOpen = true
                }
              }
            }
          }

          // TAB 4: USAGE METERS & NET TOOLS
          ColumnLayout {
            anchors.fill: parent
            visible: modalContainer.activeTab === 4
            spacing: 8

            // Section 1 Header: Telemetry HUD Meters
            RowLayout {
              Layout.fillWidth: true
              spacing: 8

              Text {
                text: "SYSTEM TELEMETRY USAGE METERS (TOP BAR INDICATOR)"
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: Style.font.caption
                color: Commons.Color.accent
                Layout.fillWidth: true
              }

              // Preset Buttons
              RowLayout {
                spacing: 4

                Button {
                  text: "ALL ON"
                  fontFamily: root.fontFamily
                  fontSize: 9
                  bordered: true
                  onClicked: root.setHudMetersPreset("all")
                }
                Button {
                  text: "HARDWARE"
                  fontFamily: root.fontFamily
                  fontSize: 9
                  bordered: true
                  onClicked: root.setHudMetersPreset("hardware")
                }
                Button {
                  text: "NETWORK"
                  fontFamily: root.fontFamily
                  fontSize: 9
                  bordered: true
                  onClicked: root.setHudMetersPreset("network")
                }
                Button {
                  text: "MINIMAL"
                  fontFamily: root.fontFamily
                  fontSize: 9
                  bordered: true
                  onClicked: root.setHudMetersPreset("minimal")
                }
              }
            }

            Text {
              text: "Configure live telemetry meters rendered in the status bar. Click any card to toggle."
              font.family: root.fontFamily
              font.pixelSize: 10
              color: Qt.rgba(1, 1, 1, 0.5)
            }

            // Grid of 6 Meter Toggles (2 columns x 3 rows)
            GridLayout {
              Layout.fillWidth: true
              columns: 2
              columnSpacing: 8
              rowSpacing: 6

              Repeater {
                model: [
                  {
                    key: "cpu",
                    title: "CPU LOAD & THERMALS",
                    previewText: root.liveCpuVal + "% " + (root.liveCpuTemp > 0 ? (root.liveCpuTemp + "°C") : "")
                  },
                  {
                    key: "fan",
                    title: "COOLING FAN RPM",
                    previewText: "2.4k RPM"
                  },
                  {
                    key: "ram",
                    title: "RAM MEMORY USAGE",
                    previewText: root.liveMemVal + "% (" + root.liveMemGb + ")"
                  },
                  {
                    key: "dsk",
                    title: "ROOT DISK STORAGE",
                    previewText: root.liveDskVal + "%"
                  },
                  {
                    key: "conns",
                    title: "ACTIVE SOCKET CONNS",
                    previewText: "14 CONNS"
                  },
                  {
                    key: "net",
                    title: "NET BANDWIDTH RATES",
                    previewText: "▲4.2K ▼28K"
                  }
                ]

                delegate: Rectangle {
                  required property var modelData
                  readonly property bool isMeterActive: root.isHudMeterEnabled(modelData.key)

                  Layout.fillWidth: true
                  Layout.preferredHeight: 38
                  color: meterHover.hovered
                         ? Qt.rgba(1, 1, 1, 0.08)
                         : (isMeterActive
                            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.08)
                            : Qt.rgba(1, 1, 1, 0.03))
                  border.color: isMeterActive ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.15)
                  border.width: 1

                  HoverHandler { id: meterHover }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleHudMeter(modelData.key)
                  }

                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 8

                    // Tag Badge
                    Rectangle {
                      width: 44
                      height: 22
                      color: isMeterActive ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.1)
                      Text {
                        anchors.centerIn: parent
                        text: modelData.key.toUpperCase()
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: 9
                        color: isMeterActive ? "#010101" : Qt.rgba(1, 1, 1, 0.6)
                      }
                    }

                    // Title
                    Text {
                      text: modelData.title
                      font.family: root.fontFamily
                      font.bold: true
                      font.pixelSize: 10
                      color: isMeterActive ? Commons.Color.foreground : Qt.rgba(1, 1, 1, 0.5)
                      Layout.fillWidth: true
                      elide: Text.ElideRight
                    }

                    // Live preview value
                    Text {
                      text: modelData.previewText
                      font.family: root.fontFamily
                      font.pixelSize: 9
                      color: isMeterActive ? root.secondaryColor : Qt.rgba(1, 1, 1, 0.3)
                    }

                    // Toggle pill
                    Rectangle {
                      width: 38
                      height: 20
                      color: isMeterActive ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25) : Qt.rgba(1, 1, 1, 0.05)
                      border.color: isMeterActive ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.2)
                      border.width: 1

                      Text {
                        anchors.centerIn: parent
                        text: isMeterActive ? "ON" : "OFF"
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: 9
                        color: isMeterActive ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.4)
                      }
                    }
                  }
                }
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: 1
              color: Qt.rgba(1, 1, 1, 0.12)
            }

            // Section 2 Header: Network & Comms Tools
            RowLayout {
              Layout.fillWidth: true
              spacing: 8

              Text {
                text: "NETWORK TRAFFIC MONITORING TOOLS"
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: Style.font.caption
                color: Commons.Color.accent
                Layout.fillWidth: true
              }

              Button {
                text: "󱗗 COMMS INSPECTOR"
                fontFamily: root.fontFamily
                fontSize: 9
                bordered: true
                accent: Commons.Color.accent
                Layout.preferredHeight: 24
                onClicked: root.run("omarchy-launch-or-focus-tui --app-id=TUI.float " + root.midnightThemeDir + "/bin/launch-comms.sh")
              }
            }

            Text {
              text: "Per-process bandwidth and socket inspection utilities (require sudo privileges)."
              font.family: root.fontFamily
              font.pixelSize: 10
              color: Qt.rgba(1, 1, 1, 0.5)
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: 6

              // bandwhich card
              Rectangle {
                Layout.fillWidth: true
                height: 38
                color: Qt.rgba(1, 1, 1, 0.04)
                border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25)
                border.width: 1

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: 10
                  anchors.rightMargin: 10
                  spacing: 10

                  Text {
                    text: "󰛳"
                    font.family: root.fontFamily
                    font.pixelSize: 15
                    color: Commons.Color.accent
                  }

                  Text {
                    text: "bandwhich"
                    font.family: root.fontFamily
                    font.bold: true
                    font.pixelSize: 11
                    color: Commons.Color.foreground
                  }

                  Text {
                    text: "— Real-time bandwidth utilization by process & remote socket"
                    font.family: root.fontFamily
                    font.pixelSize: 9
                    color: Qt.rgba(1, 1, 1, 0.45)
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                  }

                  Button {
                    text: "⚡ INSTALL"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: Commons.Color.accent
                    Layout.preferredHeight: 24
                    onClicked: root.run("omarchy-launch-or-focus-tui --app-id=TUI.float bash -c \"omarchy pkg add bandwhich; echo ''; read -n 1 -s -r -p 'Press any key to close...'\"")
                  }

                  Button {
                    text: "󰍹 LAUNCH"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: root.secondaryColor
                    Layout.preferredHeight: 24
                    onClicked: root.run("omarchy-launch-or-focus-tui --app-id=TUI.float sudo bandwhich")
                  }
                }
              }

              // nethogs card
              Rectangle {
                Layout.fillWidth: true
                height: 38
                color: Qt.rgba(1, 1, 1, 0.04)
                border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25)
                border.width: 1

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: 10
                  anchors.rightMargin: 10
                  spacing: 10

                  Text {
                    text: "󰛳"
                    font.family: root.fontFamily
                    font.pixelSize: 15
                    color: Commons.Color.accent
                  }

                  Text {
                    text: "nethogs"
                    font.family: root.fontFamily
                    font.bold: true
                    font.pixelSize: 11
                    color: Commons.Color.foreground
                  }

                  Text {
                    text: "— Net top tool grouping packet traffic by process name"
                    font.family: root.fontFamily
                    font.pixelSize: 9
                    color: Qt.rgba(1, 1, 1, 0.45)
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                  }

                  Button {
                    text: "⚡ INSTALL"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: Commons.Color.accent
                    Layout.preferredHeight: 24
                    onClicked: root.run("omarchy-launch-or-focus-tui --app-id=TUI.float bash -c \"omarchy pkg add nethogs; echo ''; read -n 1 -s -r -p 'Press any key to close...'\"")
                  }

                  Button {
                    text: "󰍹 LAUNCH"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: root.secondaryColor
                    Layout.preferredHeight: 24
                    onClicked: root.run("omarchy-launch-or-focus-tui --app-id=TUI.float sudo nethogs")
                  }
                }
              }
            }

            Item { Layout.fillHeight: true }
          }

          // TAB 5: QUICK LINKS & CONFIG EDITORS
          ColumnLayout {
            anchors.fill: parent
            visible: modalContainer.activeTab === 5
            spacing: 8

            RowLayout {
              Layout.fillWidth: true
              Text {
                text: "CONFIGURATION FILES & SHORTCUT EDITORS"
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: Style.font.caption
                color: Commons.Color.accent
                Layout.fillWidth: true
              }
            }

            Text {
              text: "Quickly open any theme, shortcut, keybinding, or Omarchy system config file in your default editor."
              font.family: root.fontFamily
              font.pixelSize: 10
              color: Qt.rgba(1, 1, 1, 0.5)
            }

            ListView {
              id: linksListView
              Layout.fillWidth: true
              Layout.fillHeight: true
              clip: true
              spacing: 6

              model: [
                {
                  title: "Side Rail Launcher Shortcuts",
                  desc: "Interactive visual shortcuts and custom app launchers on the vertical dock.",
                  path: root.midnightThemeDir + "/midnight-shortcuts.json",
                  hasVisual: true
                },
                {
                  title: "Midnight Doll Theme Settings",
                  desc: "Theme configuration JSON (branding glyphs, opacity, side rail position).",
                  path: root.midnightThemeDir + "/midnight-config.json"
                },
                {
                  title: "Theme Colors & Palette",
                  desc: "Tokyo Night / Cyberdeck color values, foreground, and accent specifications.",
                  path: root.midnightThemeDir + "/colors.toml"
                },
                {
                  title: "Hyprland Theme Rules & Borders",
                  desc: "Window border colors, gaps, rounding, and theme-specific layer rules.",
                  path: root.midnightThemeDir + "/hyprland.lua"
                },
                {
                  title: "Audio Visualizer (CAVA) Settings",
                  desc: "Bar count, framerate, gradient colors, and audio sensitivity parameters.",
                  path: root.midnightThemeDir + "/cava.conf"
                },
                {
                  title: "System Telemetry Fetcher Script",
                  desc: "Bash script reporting live CPU, Fan RPM, RAM, Disk, and socket connections.",
                  path: root.midnightThemeDir + "/bin/sys-hud.sh"
                },
                {
                  title: "Omarchy Status Bar Layout",
                  desc: "Central shell configuration managing active plugins, widgets, and idle timers.",
                  path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
                },
                {
                  title: "Hyprland User Keybindings",
                  desc: "Custom user hotkeys, application bindings, and workspace navigation rules.",
                  path: Quickshell.env("HOME") + "/.config/hypr/bindings.lua"
                },
                {
                  title: "Omarchy Menu Extensions",
                  desc: "Custom user categories, commands, and launcher shortcuts in the Omarchy menu.",
                  path: Quickshell.env("HOME") + "/.config/omarchy/extensions/omarchy-menu.jsonc"
                },
                {
                  title: "Install Bandwhich Network Monitor",
                  desc: "Terminal bandwidth utilization tool displaying real-time traffic per process and host.",
                  isInstall: true,
                  installCmd: "omarchy-launch-or-focus-tui --app-id=TUI.float bash -c \"omarchy pkg add bandwhich; echo ''; read -n 1 -s -r -p 'Press any key to close...'\"",
                  launchCmd: "omarchy-launch-or-focus-tui --app-id=TUI.float sudo bandwhich"
                },
                {
                  title: "Install Nethogs Traffic Monitor",
                  desc: "Process-based network traffic monitor grouping bandwidth by application.",
                  isInstall: true,
                  installCmd: "omarchy-launch-or-focus-tui --app-id=TUI.float bash -c \"omarchy pkg add nethogs; echo ''; read -n 1 -s -r -p 'Press any key to close...'\"",
                  launchCmd: "omarchy-launch-or-focus-tui --app-id=TUI.float sudo nethogs"
                }
              ]

              delegate: Rectangle {
                required property var modelData
                required property int index

                width: linksListView.width
                height: 48
                color: linkHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : (index % 2 === 0 ? Qt.rgba(1, 1, 1, 0.03) : "transparent")
                border.color: linkHover.hovered ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.12)
                border.width: 1

                HoverHandler { id: linkHover }

                RowLayout {
                  anchors.fill: parent
                  anchors.margins: 8
                  spacing: 10

                  Text {
                    text: modelData.isInstall ? "󰛳" : "󰈙"
                    font.family: root.fontFamily
                    font.pixelSize: 18
                    color: linkHover.hovered ? Commons.Color.accent : root.secondaryColor
                  }

                  ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                      text: modelData.title
                      font.family: root.fontFamily
                      font.bold: true
                      font.pixelSize: 11
                      color: Commons.Color.foreground
                    }

                    Text {
                      text: modelData.desc
                      font.family: root.fontFamily
                      font.pixelSize: 9
                      color: Qt.rgba(1, 1, 1, 0.5)
                      elide: Text.ElideRight
                      Layout.fillWidth: true
                    }
                  }

                  Button {
                    visible: !!modelData.isInstall
                    text: "⚡ INSTALL PKG"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: Commons.Color.accent
                    Layout.preferredHeight: 26
                    onClicked: root.run(modelData.installCmd)
                  }

                  Button {
                    visible: !!modelData.isInstall
                    text: "󰍹 LAUNCH"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: root.secondaryColor
                    Layout.preferredHeight: 26
                    onClicked: root.run(modelData.launchCmd)
                  }

                  Button {
                    visible: !modelData.isInstall && !!modelData.hasVisual
                    text: "󰐕 VISUAL"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: Commons.Color.accent
                    Layout.preferredHeight: 26
                    onClicked: root.midnightShortcutEditorOpen = true
                  }

                  Button {
                    visible: !modelData.isInstall
                    text: "󰏫 EDIT FILE"
                    fontFamily: root.fontFamily
                    fontSize: 9
                    bordered: true
                    accent: root.secondaryColor
                    Layout.preferredHeight: 26
                    onClicked: root.run("omarchy-launch-editor " + modelData.path)
                  }
                }
              }
            }
          }

          // TAB 6: CYBERDECK SHORTCUT ROUTER & INTERACTION MATRIX
          ColumnLayout {
            id: tabShortcuts
            anchors.fill: parent
            visible: modalContainer.activeTab === 6
            spacing: 8

            property var draftActions: ({})
            property string saveStatusMsg: ""

            function initDrafts() {
              var acts = (root.midnightConfig && root.midnightConfig.barActions) ? root.midnightConfig.barActions : ({})
              draftActions = JSON.parse(JSON.stringify(acts))
              saveStatusMsg = ""
            }

            Component.onCompleted: initDrafts()
            Connections {
              target: root
              function onMidnightConfigChanged() {
                tabShortcuts.initDrafts()
              }
            }

            RowLayout {
              Layout.fillWidth: true
              Text {
                text: "CYBERDECK INTERACTION MATRIX & SHORTCUT ROUTER"
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: Style.font.caption
                color: Commons.Color.accent
                Layout.fillWidth: true
              }

              Text {
                visible: tabShortcuts.saveStatusMsg !== ""
                text: tabShortcuts.saveStatusMsg
                font.family: root.fontFamily
                font.bold: true
                font.pixelSize: 10
                color: Commons.Color.accent
              }

              Button {
                text: "󰆓 SAVE & APPLY"
                fontFamily: root.fontFamily
                fontSize: 9
                accent: Commons.Color.accent
                bordered: true
                onClicked: {
                  root.saveBarActionMatrix(tabShortcuts.draftActions)
                  tabShortcuts.saveStatusMsg = "✓ SHORTCUTS SAVED & ACTIVE LIVE"
                  saveFeedbackTimer.restart()
                }
              }

              Button {
                text: "󰦛 RESET ALL"
                fontFamily: root.fontFamily
                fontSize: 9
                accent: root.secondaryColor
                bordered: true
                onClicked: {
                  root.resetBarActionsToDefault()
                  tabShortcuts.initDrafts()
                  tabShortcuts.saveStatusMsg = "✓ RESTORED DEFAULTS"
                  saveFeedbackTimer.restart()
                }
              }

              Timer {
                id: saveFeedbackTimer
                interval: 3500
                onTriggered: tabShortcuts.saveStatusMsg = ""
              }
            }

            Text {
              text: "Configure click, right-click, and scroll events for all deck components. Custom commands take effect immediately upon saving."
              font.family: root.fontFamily
              font.pixelSize: 10
              color: Qt.rgba(1, 1, 1, 0.5)
            }

            ListView {
              id: shortcutsListView
              Layout.fillWidth: true
              Layout.fillHeight: true
              clip: true
              spacing: 8

              model: [
                {
                  key: "visualizer",
                  title: "Audio Spectrum Visualizer",
                  glyph: "󰎈",
                  badge: "midnight-doll.visualizer",
                  desc: "CAVA frequency LED dot matrix and inverted stacked level meters.",
                  hasLeft: true,
                  hasRight: true,
                  hasWheel: true,
                  defaultLeft: root.midnightThemeDir + "/bin/launch-cliamp.sh",
                  defaultRight: root.midnightThemeDir + "/bin/launch-audio-tool.sh",
                  defaultWheelUp: "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+",
                  defaultWheelDown: "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-",
                  leftHint: "CLIAMP retro music player",
                  rightHint: "Equalizer / Audio settings panel",
                  wheelHint: "Master audio volume up / down"
                },
                {
                  key: "sysHud",
                  title: "System Telemetry HUD",
                  glyph: "󰘚",
                  badge: "midnight-doll.sys-hud",
                  desc: "Live hardware telemetry (CPU, Fan RPM, RAM, Disk utilization).",
                  hasLeft: true,
                  hasRight: true,
                  hasWheel: false,
                  defaultLeft: "omarchy-launch-or-focus-tui btop",
                  defaultRight: "omarchy-launch-or-focus-tui --app-id=TUI.float " + root.midnightThemeDir + "/bin/launch-comms.sh",
                  leftHint: "System resource monitor (btop)",
                  rightHint: "Theme Comms & Socket Inspector"
                },
                {
                  key: "comms",
                  title: "Comms & Network Telemetry",
                  glyph: "󰈀",
                  badge: "CONNS / NET",
                  desc: "Active socket connections counter and real-time bandwidth rates.",
                  hasLeft: true,
                  hasRight: true,
                  hasWheel: false,
                  defaultLeft: "omarchy-launch-or-focus-tui --app-id=TUI.float " + root.midnightThemeDir + "/bin/launch-comms.sh",
                  defaultRight: "",
                  leftHint: "Socket & bandwidth inspector",
                  rightHint: "Custom command slot"
                },
                {
                  key: "menu",
                  title: "Omarchy Menu & Launcher",
                  glyph: "󰚌",
                  badge: "omarchy.menu",
                  desc: "Cyberdeck skull launcher button and application menu.",
                  hasLeft: false,
                  isLeftSystem: true,
                  hasRight: true,
                  hasWheel: false,
                  defaultLeft: "[Built-in: Omarchy Application Menu]",
                  defaultRight: "xdg-terminal-exec",
                  leftHint: "Launches Omarchy full application menu",
                  rightHint: "Launches default terminal session"
                },
                {
                  key: "clock",
                  title: "Clock & Temporal Readout",
                  glyph: "󰥔",
                  badge: "omarchy.clock",
                  desc: "Cyberdeck clock with format switching and precision seconds.",
                  hasLeft: false,
                  isLeftSystem: true,
                  hasRight: true,
                  hasWheel: false,
                  isWheelSystem: true,
                  defaultLeft: "[Built-in: Cycle 12h ↔ 24h ↔ Military Format]",
                  defaultRight: "",
                  defaultWheelUp: "[Built-in: Toggle Precision Seconds]",
                  leftHint: "Cycles time display format on click",
                  rightHint: "Custom calendar or world clock command",
                  wheelHint: "Toggles seconds display on/off"
                },
                {
                  key: "notifications",
                  title: "Notification Center",
                  glyph: "󰂚",
                  badge: "midnight-doll.notifications",
                  desc: "Cyberdeck notification drawer with action controls.",
                  hasLeft: false,
                  isLeftSystem: true,
                  hasRight: true,
                  hasWheel: false,
                  defaultLeft: "[Built-in: Toggle Notification Drawer]",
                  defaultRight: "",
                  leftHint: "Toggles notification cyberdeck drawer",
                  rightHint: "Custom command slot"
                },
                {
                  key: "branding",
                  title: "HUD Branding & Deck Status",
                  glyph: "󰒓",
                  badge: "HUD Title / Skull",
                  desc: "Cyberdeck identity text and control center trigger.",
                  hasLeft: false,
                  isLeftSystem: true,
                  hasRight: false,
                  isRightSystem: true,
                  hasWheel: false,
                  defaultLeft: "[Built-in: Toggle Control Center]",
                  defaultRight: "[Built-in: Toggle Control Center]",
                  leftHint: "Toggles Midnight Doll Control Center",
                  rightHint: "Toggles Midnight Doll Control Center"
                },
                {
                  key: "canvas",
                  title: "Bar Background & Canvas",
                  glyph: "󰍹",
                  badge: "Bar Canvas",
                  desc: "Empty space and glass backdrop across the bar surface.",
                  hasLeft: false,
                  isLeftSystem: true,
                  hasRight: false,
                  isRightSystem: true,
                  hasWheel: false,
                  defaultLeft: "[Built-in: Double-click toggles transparency]",
                  defaultRight: "[Built-in: Right-click opens Control Center]",
                  leftHint: "Double-click toggles transparent glass mode",
                  rightHint: "Right-click opens Midnight Doll Control Center"
                }
              ]

              delegate: Rectangle {
                id: cardRoot
                required property var modelData
                required property int index

                width: shortcutsListView.width
                implicitHeight: cardCol.implicitHeight + 16
                color: Qt.rgba(1, 1, 1, 0.03)
                border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25)
                border.width: 1

                ColumnLayout {
                  id: cardCol
                  anchors.fill: parent
                  anchors.margins: 10
                  spacing: 6

                  // Header Row: Glyph + Title + Badge
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                      text: modelData.glyph
                      font.family: root.fontFamily
                      font.pixelSize: 16
                      color: Commons.Color.accent
                    }

                    Text {
                      text: modelData.title
                      font.family: root.fontFamily
                      font.bold: true
                      font.pixelSize: 11
                      color: Commons.Color.foreground
                    }

                    Rectangle {
                      color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.15)
                      border.color: root.secondaryColor
                      border.width: 1
                      height: 18
                      width: badgeText.implicitWidth + 8
                      radius: 2
                      Text {
                        id: badgeText
                        anchors.centerIn: parent
                        text: modelData.badge
                        font.family: root.fontFamily
                        font.pixelSize: 8
                        color: root.secondaryColor
                      }
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                      text: modelData.desc
                      font.family: root.fontFamily
                      font.pixelSize: 9
                      color: Qt.rgba(1, 1, 1, 0.45)
                    }
                  }

                  // Left Click Slot
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                      text: "󰍽 LEFT-CLICK:"
                      font.family: root.fontFamily
                      font.bold: true
                      font.pixelSize: 9
                      color: root.secondaryColor
                      Layout.preferredWidth: 105
                    }

                    TextField {
                      visible: !!modelData.hasLeft
                      id: leftCmdInput
                      Layout.fillWidth: true
                      font.family: root.fontFamily
                      font.pixelSize: 10
                      color: Commons.Color.foreground
                      placeholderText: modelData.defaultLeft || "Leave blank for default"
                      text: {
                        var k = modelData.key
                        if (tabShortcuts.draftActions && tabShortcuts.draftActions[k] && tabShortcuts.draftActions[k].click !== undefined) {
                          return tabShortcuts.draftActions[k].click
                        }
                        return ""
                      }
                      onTextChanged: {
                        var k = modelData.key
                        if (!tabShortcuts.draftActions[k]) tabShortcuts.draftActions[k] = {}
                        tabShortcuts.draftActions[k].click = text
                      }
                    }

                    Rectangle {
                      visible: !modelData.hasLeft && !!modelData.isLeftSystem
                      Layout.fillWidth: true
                      height: 24
                      color: Qt.rgba(1, 1, 1, 0.05)
                      border.color: Qt.rgba(1, 1, 1, 0.15)
                      border.width: 1
                      RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        Text {
                          text: modelData.defaultLeft
                          font.family: root.fontFamily
                          font.pixelSize: 9
                          color: Qt.rgba(1, 1, 1, 0.6)
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                          text: "SYSTEM BUILT-IN"
                          font.family: root.fontFamily
                          font.pixelSize: 8
                          color: root.secondaryColor
                        }
                      }
                    }

                    Text {
                      text: modelData.leftHint
                      font.family: root.fontFamily
                      font.pixelSize: 8
                      color: Qt.rgba(1, 1, 1, 0.4)
                      Layout.preferredWidth: 160
                      elide: Text.ElideRight
                    }
                  }

                  // Right Click Slot
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                      text: "󰍾 RIGHT-CLICK:"
                      font.family: root.fontFamily
                      font.bold: true
                      font.pixelSize: 9
                      color: Commons.Color.accent
                      Layout.preferredWidth: 105
                    }

                    TextField {
                      visible: !!modelData.hasRight
                      id: rightCmdInput
                      Layout.fillWidth: true
                      font.family: root.fontFamily
                      font.pixelSize: 10
                      color: Commons.Color.foreground
                      placeholderText: modelData.defaultRight || "Leave blank for default"
                      text: {
                        var k = modelData.key
                        if (tabShortcuts.draftActions && tabShortcuts.draftActions[k] && tabShortcuts.draftActions[k].rightClick !== undefined) {
                          return tabShortcuts.draftActions[k].rightClick
                        }
                        return ""
                      }
                      onTextChanged: {
                        var k = modelData.key
                        if (!tabShortcuts.draftActions[k]) tabShortcuts.draftActions[k] = {}
                        tabShortcuts.draftActions[k].rightClick = text
                      }
                    }

                    Rectangle {
                      visible: !modelData.hasRight && !!modelData.isRightSystem
                      Layout.fillWidth: true
                      height: 24
                      color: Qt.rgba(1, 1, 1, 0.05)
                      border.color: Qt.rgba(1, 1, 1, 0.15)
                      border.width: 1
                      RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        Text {
                          text: modelData.defaultRight
                          font.family: root.fontFamily
                          font.pixelSize: 9
                          color: Qt.rgba(1, 1, 1, 0.6)
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                          text: "SYSTEM BUILT-IN"
                          font.family: root.fontFamily
                          font.pixelSize: 8
                          color: Commons.Color.accent
                        }
                      }
                    }

                    Text {
                      text: modelData.rightHint
                      font.family: root.fontFamily
                      font.pixelSize: 8
                      color: Qt.rgba(1, 1, 1, 0.4)
                      Layout.preferredWidth: 160
                      elide: Text.ElideRight
                    }
                  }

                  // Scroll Wheel Slot (if component supports wheel)
                  RowLayout {
                    visible: !!modelData.hasWheel || !!modelData.isWheelSystem
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                      text: "󰚌 SCROLL WHEEL:"
                      font.family: root.fontFamily
                      font.bold: true
                      font.pixelSize: 9
                      color: Qt.rgba(1, 1, 1, 0.7)
                      Layout.preferredWidth: 105
                    }

                    TextField {
                      visible: !!modelData.hasWheel
                      id: wheelUpInput
                      Layout.fillWidth: true
                      font.family: root.fontFamily
                      font.pixelSize: 10
                      color: Commons.Color.foreground
                      placeholderText: (modelData.defaultWheelUp ? "UP: " + modelData.defaultWheelUp : "Scroll up command")
                      text: {
                        var k = modelData.key
                        if (tabShortcuts.draftActions && tabShortcuts.draftActions[k] && tabShortcuts.draftActions[k].scrollUp !== undefined) {
                          return tabShortcuts.draftActions[k].scrollUp
                        }
                        return ""
                      }
                      onTextChanged: {
                        var k = modelData.key
                        if (!tabShortcuts.draftActions[k]) tabShortcuts.draftActions[k] = {}
                        tabShortcuts.draftActions[k].scrollUp = text
                      }
                    }

                    TextField {
                      visible: !!modelData.hasWheel
                      id: wheelDownInput
                      Layout.fillWidth: true
                      font.family: root.fontFamily
                      font.pixelSize: 10
                      color: Commons.Color.foreground
                      placeholderText: (modelData.defaultWheelDown ? "DN: " + modelData.defaultWheelDown : "Scroll down command")
                      text: {
                        var k = modelData.key
                        if (tabShortcuts.draftActions && tabShortcuts.draftActions[k] && tabShortcuts.draftActions[k].scrollDown !== undefined) {
                          return tabShortcuts.draftActions[k].scrollDown
                        }
                        return ""
                      }
                      onTextChanged: {
                        var k = modelData.key
                        if (!tabShortcuts.draftActions[k]) tabShortcuts.draftActions[k] = {}
                        tabShortcuts.draftActions[k].scrollDown = text
                      }
                    }

                    Rectangle {
                      visible: !modelData.hasWheel && !!modelData.isWheelSystem
                      Layout.fillWidth: true
                      height: 24
                      color: Qt.rgba(1, 1, 1, 0.05)
                      border.color: Qt.rgba(1, 1, 1, 0.15)
                      border.width: 1
                      RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        Text {
                          text: modelData.defaultWheelUp
                          font.family: root.fontFamily
                          font.pixelSize: 9
                          color: Qt.rgba(1, 1, 1, 0.6)
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                          text: "SYSTEM BUILT-IN"
                          font.family: root.fontFamily
                          font.pixelSize: 8
                          color: Qt.rgba(1, 1, 1, 0.7)
                        }
                      }
                    }

                    Text {
                      text: modelData.wheelHint || ""
                      font.family: root.fontFamily
                      font.pixelSize: 8
                      color: Qt.rgba(1, 1, 1, 0.4)
                      Layout.preferredWidth: 160
                      elide: Text.ElideRight
                    }
                  }
                }
              }
            }
          }
        }

        // 4. Bottom Footer Bar
        Rectangle {
          Layout.fillWidth: true
          height: 1
          color: Qt.rgba(1, 1, 1, 0.15)
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 12

          Text {
            text: "PRESS ESC OR SUPER+W TO CLOSE // DRAG HEADER TO MOVE"
            font.family: root.fontFamily
            font.pixelSize: 10
            color: Qt.rgba(1, 1, 1, 0.45)
            Layout.fillWidth: true
          }

          Button {
            text: "✕ CLOSE WINDOW"
            fontFamily: root.fontFamily
            fontSize: 11
            accent: Commons.Color.accent
            bordered: true
            onClicked: root.midnightThemeCenterOpen = false
          }
        }
      }
    }
  }
  }

  component MidnightLeftPanel: PanelWindow {
    id: leftBarWindow

    visible: root.isMidnightDoll && root.sideBarEnabled && (!root.barHidden || root.barAnimProgress > 0.001)
    exclusionMode: (root.isMidnightDoll && root.sideBarEnabled && !root.barHidden) ? ExclusionMode.Normal : ExclusionMode.Ignore
    exclusiveZone: (root.isMidnightDoll && root.sideBarEnabled && !root.barHidden) ? 36 : 0

    margins {
      top: 0
      bottom: 0
      left: 0
      right: 0
    }

    anchors {
      top: true
      bottom: true
      left: root.sideBarPosition === "left"
      right: root.sideBarPosition === "right"
    }

    implicitWidth: 36
    implicitHeight: 0
    color: "transparent"
    surfaceFormat.opaque: false
    WlrLayershell.namespace: (root.sideBarPosition === "right") ? "omarchy-midnight-right-bar" : "omarchy-midnight-left-bar"
    WlrLayershell.layer: (root.appIsFullscreen && root.fullscreenBarsRevealed) ? WlrLayer.Overlay : WlrLayer.Top

    mask: Region {
      Region {
        x: 0
        y: 0
        width: root.barHidden ? 0 : 36
        height: root.barHidden ? 0 : Math.max(leftBarWindow.height, modelData ? modelData.height : 1080)
      }
    }

    Item {
      id: leftBarContentHolder
      anchors.fill: parent
      transform: Translate {
        x: (root.sideBarPosition === "right")
          ? Math.round(36 * (1.0 - root.barAnimProgress))
          : Math.round(-36 * (1.0 - root.barAnimProgress))
      }
      opacity: root.barAnimProgress

      Item {
        id: leftBarBody
        anchors {
          top: parent.top
          bottom: parent.bottom
          left: parent.left
          right: parent.right
        }
        opacity: root.transparent ? 0.0 : 1.0
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.InOutCubic } }

        Rectangle {
          id: leftBarBackground
          x: root.sideBarPosition === "right" ? 2 : 0
          width: parent.width - 2
          anchors {
            top: parent.top
            bottom: parent.bottom
          }
          color: "#010101"
          opacity: root.barOpacity
          Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.InOutCubic } }
        }

        Rectangle {
          id: leftBarRightBorder
          x: root.sideBarPosition === "right" ? 0 : (parent.width - 2)
          width: 2
          anchors {
            top: parent.top
            topMargin: (root.barsMeet && root.position === "top") ? (root.midnightCornerRadius - 1.0) : 0
            bottomMargin: (root.barsMeet && root.position === "bottom") ? (root.midnightCornerRadius - 1.0) : 0
            bottom: parent.bottom
          }
          color: Commons.Color.accent
        }
      }

      MouseArea {
        id: leftBarMouseArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            root.midnightThemeCenterOpen = !root.midnightThemeCenterOpen
          }
        }
        onDoubleClicked: function(mouse) {
          if (mouse.button === Qt.LeftButton) {
            root.toggleTransparency()
            mouse.accepted = true
          }
        }
      }

      Column {
        id: launcherColumn
        anchors {
          top: parent.top
          topMargin: 6
          left: root.sideBarPosition === "right" ? parent.left + 1 : parent.left
        }
        width: 35
        spacing: 2

        Repeater {
          model: root.midnightShortcutsList

          delegate: Rectangle {
            required property var modelData
            required property int index

            width: 35
            height: 35
            radius: 0
            color: itemHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"

            HoverHandler {
              id: itemHover
              onHoveredChanged: {
                if (hovered) {
                  root.showTooltip(parent, (modelData.name || "Shortcut") + " (Right-click: edit)")
                } else {
                  root.hideTooltip(parent)
                }
              }
            }

            Text {
              anchors.centerIn: parent
              text: modelData.glyph || "󰣇"
              font.family: root.fontFamily
              font.pixelSize: 18
              color: itemHover.hovered ? root.urgent : root.foreground
            }

            MouseArea {
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              onClicked: function(mouse) {
                if (mouse.button === Qt.LeftButton) {
                  root.run(modelData.command)
                } else if (mouse.button === Qt.RightButton) {
                  root.midnightShortcutEditorOpen = !root.midnightShortcutEditorOpen
                }
              }
            }
          }
        }

        Rectangle {
          width: 35
          height: 24
          radius: 0
          color: addBtnHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"

          HoverHandler {
            id: addBtnHover
            onHoveredChanged: {
              if (hovered) {
                root.showTooltip(parent, "Edit Shortcuts (Nerd Fonts)")
              } else {
                root.hideTooltip(parent)
              }
            }
          }

          Text {
            anchors.centerIn: parent
            text: "󰐕"
            font.family: root.fontFamily
            font.pixelSize: 13
            color: addBtnHover.hovered ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.25)
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: root.midnightShortcutEditorOpen = !root.midnightShortcutEditorOpen
          }
        }
      }

      Column {
        id: statusColumn
        anchors {
          bottom: parent.bottom
          bottomMargin: (root.isMidnightDoll && root.position === "bottom") ? (root.barSize + 6) : 6
          left: root.sideBarPosition === "right" ? parent.left + 1 : parent.left
        }
        width: 35
        spacing: 2

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: 18
          height: 1
          color: Qt.rgba(1, 1, 1, 0.2)
        }

        Column {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 0

          Repeater {
            model: root.layoutEntries("status")

            ModuleSlot {
              required property var modelData
              entry: modelData
              region: "status"
              isLeftPanel: true
            }
          }
        }
      }

    }

    PopupWindow {
      id: leftTooltipWindow

      visible: root.tooltipShown && root.tooltipTarget !== null && root.tooltipText !== "" && root.targetBelongsToWindow(root.tooltipTarget, leftBarWindow)
      color: "transparent"
      implicitWidth: Math.ceil(leftTooltipBubble.implicitWidth)
      implicitHeight: Math.ceil(leftTooltipBubble.implicitHeight)

      anchor {
        id: leftTooltipAnchor
        window: leftBarWindow
        adjustment: PopupAdjustment.Slide
        edges: Edges.Top | Edges.Left
        gravity: Edges.Bottom | Edges.Right
        rect.width: 1
        rect.height: 1

        onAnchoring: {
          var target = root.tooltipTarget
          if (!root.targetBelongsToWindow(target, leftBarWindow)) return

          var popupWidth = leftTooltipWindow.implicitWidth
          var popupHeight = leftTooltipWindow.implicitHeight
          var localX = (root.sideBarPosition === "right") ? (-popupWidth - 6) : (target.width + 6)
          var localY = target.height / 2 - popupHeight / 2

          var point = leftBarWindow.contentItem.mapFromItem(target, localX, localY)
          leftTooltipAnchor.rect.x = Math.round(point.x)
          leftTooltipAnchor.rect.y = Math.round(point.y)
        }
      }

      BorderSurface {
        id: leftTooltipBubble
        implicitWidth: leftTooltipLabel.implicitWidth + 20
        implicitHeight: leftTooltipLabel.implicitHeight + 14
        color: Commons.Color.tooltip.background
        borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
        radius: Style.cornerRadius

        Text {
          id: leftTooltipLabel
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: root.tooltipText
          color: Commons.Color.tooltip.text
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DragGhostPanel {
        required property var modelData

        screen: modelData
        ghostScreen: modelData
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarMoveGhostPanel {
        required property var modelData

        screen: modelData
        ghostScreen: modelData
      }
    }
  }

  component BarPanel: PanelWindow {
    id: barWindow

    // Unmap the layer surface while hidden so that revealing it (via
    // Super+Shift+Space) remaps a fresh surface that draws over active
    // fullscreen windows in Hyprland, matching the sidebar behavior.
    visible: (!root.barHidden || root.barAnimProgress > 0.001)
    exclusionMode: root.barHidden ? ExclusionMode.Ignore : ExclusionMode.Normal
    exclusiveZone: root.barHidden ? 0 : root.barSize

    margins {
      top: 0
      bottom: 0
      left: 0
      right: 0
    }

    anchors {
      top: root.position === "top" || root.vertical
      bottom: root.position === "bottom" || root.vertical
      left: root.position === "left" || !root.vertical
      right: root.position === "right" || !root.vertical
    }

    implicitWidth: root.vertical ? root.barSize : 0
    implicitHeight: root.vertical ? 0 : (root.barsMeet ? (root.barSize + root.midnightCornerRadius + 4) : root.barSize)
    color: "transparent"
    surfaceFormat.opaque: false
    WlrLayershell.namespace: "omarchy-bar"
    WlrLayershell.layer: (root.appIsFullscreen && root.fullscreenBarsRevealed) ? WlrLayer.Overlay : WlrLayer.Top

    mask: Region {
      Region {
        x: 0
        y: root.position === "bottom" ? (barWindow.height - root.barSize) : 0
        width: root.barHidden ? 0 : Math.max(barWindow.width, modelData ? modelData.width : 1920)
        height: root.barHidden ? 0 : root.barSize
      }
      Region {
        item: (root.barsMeet && !root.transparent && root.barOpacity > 0.0) ? midnightCornerFillet : null
      }
      Region {
        item: (root.isMidnightDoll && root.position === "top" && midnightWorkspacesChamferStrip.visible && !root.barHidden) ? midnightWorkspacesChamferStrip : null
      }
    }

    Item {
      id: barContentHolder
      anchors.fill: parent
      transform: Translate {
        y: root.position === "bottom"
          ? Math.round((root.barSize + (root.barsMeet ? root.midnightCornerRadius + 4 : 0)) * (1.0 - root.barAnimProgress))
          : Math.round(-(root.barSize + (root.barsMeet ? root.midnightCornerRadius + 4 : 0)) * (1.0 - root.barAnimProgress))
      }
      opacity: root.barAnimProgress

      Rectangle {
        id: barBackgroundRect
        y: root.position === "bottom" ? (parent.height - root.barSize) : 0
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.barSize
        color: root.isMidnightDoll ? "#010101" : root.background
        opacity: root.barOpacity
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.InOutCubic } }
        z: -1
      }

      Item {
        id: midnightCornerFillet
        x: (root.sideBarPosition === "right") ? (barWindow.width - 34 - (root.midnightCornerRadius + 6)) : 34
        y: root.position === "bottom" ? (barWindow.height - root.barSize - (root.midnightCornerRadius + 4)) : root.barSize
        width: root.midnightCornerRadius + 6
        height: root.midnightCornerRadius + 6
        visible: root.barsMeet && !root.transparent && root.barOpacity > 0.0
      }

      Item {
        id: midnightWorkspacesChamferStrip
        x: (root.sideBarPosition === "right") ? (barWindow.width - 34 - 400) : 34
        y: root.barSize
        width: 400
        height: 16
        visible: root.isMidnightDoll && root.sideBarEnabled && root.sideBarPosition === "left" && !root.barHidden && root.position === "top" && root.hasUrgentWorkspaceNotification
      }

      Shape {
        id: midnightBorderShape
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.barSize + (root.barsMeet ? (root.midnightCornerRadius + 4) : 0)
        visible: root.isMidnightDoll && !root.barHidden && root.position === "top"
        opacity: root.transparent ? 0.0 : root.barAnimProgress
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.InOutCubic } }
        asynchronous: false
        preferredRendererType: Shape.CurveRenderer
        z: 999

        // Left fillet fill
        ShapePath {
          strokeWidth: 0
          strokeColor: "transparent"
          fillColor: (root.barsMeet && root.sideBarPosition === "left") ? Qt.rgba(1/255, 1/255, 1/255, root.barOpacity) : "transparent"

          startX: 34
          startY: root.barSize
          PathLine { x: 35.0 + root.midnightCornerRadius; y: root.barSize }
          PathLine { x: 35.0 + root.midnightCornerRadius; y: root.barSize - 1.0 + root.cornerStrokeOffset }
          PathCubic {
            control1X: 35.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            control1Y: root.barSize - 1.0 + root.cornerStrokeOffset
            control2X: 35.0 + root.cornerStrokeOffset
            control2Y: root.barSize - 1.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            x: 35.0 + root.cornerStrokeOffset
            y: root.barSize - 1.0 + root.midnightCornerRadius
          }
          PathLine { x: 34; y: root.barSize + root.midnightCornerRadius }
          PathLine { x: 34; y: root.barSize }
        }

        // Left fillet outline
        ShapePath {
          strokeWidth: (root.barsMeet && root.sideBarPosition === "left") ? root.cornerStrokeWidth : 0
          strokeColor: (root.barsMeet && root.sideBarPosition === "left") ? Commons.Color.accent : "transparent"
          fillColor: "transparent"
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.FlatCap

          startX: 35.0 + root.cornerStrokeOffset
          startY: root.barSize - 1.0 + root.midnightCornerRadius

          PathCubic {
            control1X: 35.0 + root.cornerStrokeOffset
            control1Y: root.barSize - 1.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            control2X: 35.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            control2Y: root.barSize - 1.0 + root.cornerStrokeOffset
            x: 35.0 + root.midnightCornerRadius
            y: root.barSize - 1.0 + root.cornerStrokeOffset
          }
        }

        // Right fillet fill
        ShapePath {
          strokeWidth: 0
          strokeColor: "transparent"
          fillColor: (root.barsMeet && root.sideBarPosition === "right") ? Qt.rgba(1/255, 1/255, 1/255, root.barOpacity) : "transparent"

          startX: barWindow.width - 34
          startY: root.barSize
          PathLine { x: barWindow.width - 35.0 - root.midnightCornerRadius; y: root.barSize }
          PathLine { x: barWindow.width - 35.0 - root.midnightCornerRadius; y: root.barSize - 1.0 + root.cornerStrokeOffset }
          PathCubic {
            control1X: barWindow.width - 35.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            control1Y: root.barSize - 1.0 + root.cornerStrokeOffset
            control2X: barWindow.width - 35.0 - root.cornerStrokeOffset
            control2Y: root.barSize - 1.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            x: barWindow.width - 35.0 - root.cornerStrokeOffset
            y: root.barSize - 1.0 + root.midnightCornerRadius
          }
          PathLine { x: barWindow.width - 34; y: root.barSize + root.midnightCornerRadius }
          PathLine { x: barWindow.width - 34; y: root.barSize }
        }

        // Right fillet outline
        ShapePath {
          strokeWidth: (root.barsMeet && root.sideBarPosition === "right") ? root.cornerStrokeWidth : 0
          strokeColor: (root.barsMeet && root.sideBarPosition === "right") ? Commons.Color.accent : "transparent"
          fillColor: "transparent"
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.FlatCap

          startX: barWindow.width - 35.0 - root.midnightCornerRadius
          startY: root.barSize - 1.0 + root.cornerStrokeOffset

          PathCubic {
            control1X: barWindow.width - 35.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            control1Y: root.barSize - 1.0 + root.cornerStrokeOffset
            control2X: barWindow.width - 35.0 - root.cornerStrokeOffset
            control2Y: root.barSize - 1.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            x: barWindow.width - 35.0 - root.cornerStrokeOffset
            y: root.barSize - 1.0 + root.midnightCornerRadius
          }
        }

        // Top bar bottom border
        ShapePath {
          strokeWidth: 2.0
          strokeColor: Commons.Color.accent
          fillColor: "transparent"
          joinStyle: ShapePath.MiterJoin
          capStyle: ShapePath.FlatCap

          startX: (root.barsMeet && root.sideBarPosition === "left") ? (35.0 + root.midnightCornerRadius) : 0
          startY: root.barSize - 1.0
          PathLine {
            x: (root.barsMeet && root.sideBarPosition === "right") ? (barWindow.width - 35.0 - root.midnightCornerRadius) : barWindow.width
            y: root.barSize - 1.0
          }
        }
      }

      Shape {
        id: midnightBottomBorderShape
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.barSize + (root.barsMeet ? (root.midnightCornerRadius + 4) : 0)
        visible: root.isMidnightDoll && !root.barHidden && root.position === "bottom"
        opacity: root.transparent ? 0.0 : root.barAnimProgress
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.InOutCubic } }
        asynchronous: false
        preferredRendererType: Shape.CurveRenderer
        z: 999

        // Bottom-Left corner fillet fill
        ShapePath {
          strokeWidth: 0
          strokeColor: "transparent"
          fillColor: (root.barsMeet && root.sideBarPosition === "left") ? Qt.rgba(1/255, 1/255, 1/255, root.barOpacity) : "transparent"

          startX: 34
          startY: midnightBottomBorderShape.height - root.barSize
          PathLine { x: 35.0 + root.midnightCornerRadius; y: midnightBottomBorderShape.height - root.barSize }
          PathLine { x: 35.0 + root.midnightCornerRadius; y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset }
          PathCubic {
            control1X: 35.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            control1Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset
            control2X: 35.0 + root.cornerStrokeOffset
            control2Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            x: 35.0 + root.cornerStrokeOffset
            y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius
          }
          PathLine { x: 34; y: midnightBottomBorderShape.height - root.barSize - root.midnightCornerRadius }
          PathLine { x: 34; y: midnightBottomBorderShape.height - root.barSize }
        }

        // Bottom-Left corner fillet outline
        ShapePath {
          strokeWidth: (root.barsMeet && root.sideBarPosition === "left") ? root.cornerStrokeWidth : 0
          strokeColor: (root.barsMeet && root.sideBarPosition === "left") ? Commons.Color.accent : "transparent"
          fillColor: "transparent"
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.FlatCap

          startX: 35.0 + root.cornerStrokeOffset
          startY: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius

          PathCubic {
            control1X: 35.0 + root.cornerStrokeOffset
            control1Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            control2X: 35.0 + root.midnightCornerRadius - (root.cornerEffectiveRadius * 0.55228475)
            control2Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset
            x: 35.0 + root.midnightCornerRadius
            y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset
          }
        }

        // Bottom-Right corner fillet fill
        ShapePath {
          strokeWidth: 0
          strokeColor: "transparent"
          fillColor: (root.barsMeet && root.sideBarPosition === "right") ? Qt.rgba(1/255, 1/255, 1/255, root.barOpacity) : "transparent"

          startX: barWindow.width - 34
          startY: midnightBottomBorderShape.height - root.barSize
          PathLine { x: barWindow.width - 35.0 - root.midnightCornerRadius; y: midnightBottomBorderShape.height - root.barSize }
          PathLine { x: barWindow.width - 35.0 - root.midnightCornerRadius; y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset }
          PathCubic {
            control1X: barWindow.width - 35.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            control1Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset
            control2X: barWindow.width - 35.0 - root.cornerStrokeOffset
            control2Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            x: barWindow.width - 35.0 - root.cornerStrokeOffset
            y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius
          }
          PathLine { x: barWindow.width - 34; y: midnightBottomBorderShape.height - root.barSize - root.midnightCornerRadius }
          PathLine { x: barWindow.width - 34; y: midnightBottomBorderShape.height - root.barSize }
        }

        // Bottom-Right corner fillet outline
        ShapePath {
          strokeWidth: (root.barsMeet && root.sideBarPosition === "right") ? root.cornerStrokeWidth : 0
          strokeColor: (root.barsMeet && root.sideBarPosition === "right") ? Commons.Color.accent : "transparent"
          fillColor: "transparent"
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.FlatCap

          startX: barWindow.width - 35.0 - root.midnightCornerRadius
          startY: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset

          PathCubic {
            control1X: barWindow.width - 35.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            control1Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.cornerStrokeOffset
            control2X: barWindow.width - 35.0 - root.cornerStrokeOffset
            control2Y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius + (root.cornerEffectiveRadius * 0.55228475)
            x: barWindow.width - 35.0 - root.cornerStrokeOffset
            y: midnightBottomBorderShape.height - root.barSize + 1.0 - root.midnightCornerRadius
          }
        }

        // Bottom bar top border
        ShapePath {
          strokeWidth: 2.0
          strokeColor: Commons.Color.accent
          fillColor: "transparent"
          joinStyle: ShapePath.MiterJoin
          capStyle: ShapePath.FlatCap

          startX: (root.barsMeet && root.sideBarPosition === "left") ? (35.0 + root.midnightCornerRadius) : 0
          startY: midnightBottomBorderShape.height - root.barSize + 1.0
          PathLine {
            x: (root.barsMeet && root.sideBarPosition === "right") ? (barWindow.width - 35.0 - root.midnightCornerRadius) : barWindow.width
            y: midnightBottomBorderShape.height - root.barSize + 1.0
          }
        }
      }

    Loader {
      id: barLoader
      y: root.position === "bottom" ? (parent.height - root.barSize) : 0
      anchors.left: parent.left
      anchors.right: parent.right
      height: root.barSize
      sourceComponent: root.vertical ? verticalBar : horizontalBar
      z: 1000

      // A child of the loader, not a sibling of the sections: an ancestor stays
      // hovered while the pointer is over a widget, where a sibling would lose
      // hover to the section the pointer entered.
      HoverHandler {
        onHoveredChanged: root.setBarHovered(hovered)
        // Unplugging a monitor destroys its bar without a leave event, which
        // would strand this surface's tally and hold the peek open for good.
        Component.onDestruction: if (hovered) root.setBarHovered(false)
      }
    }

    MouseArea {
      id: topBarRightClickArea
      anchors.fill: barLoader
      acceptedButtons: Qt.RightButton
      z: 1001
      cursorShape: Qt.ArrowCursor
      propagateComposedEvents: true

      function isOverModuleSlot(px, py) {
        if (root.moduleSlots) {
          for (var i = 0; i < root.moduleSlots.length; i++) {
            var slot = root.moduleSlots[i]
            if (!slot || !slot.visible || slot.width <= 0 || slot.height <= 0) continue
            try {
              var pt = slot.mapFromItem(topBarRightClickArea, px, py)
              if (pt.x >= 0 && pt.x <= slot.width && pt.y >= 0 && pt.y <= slot.height) {
                return true
              }
            } catch (e) {}
          }
        }
        if (root.clickTargets) {
          for (var j = 0; j < root.clickTargets.length; j++) {
            var ct = root.clickTargets[j]
            if (!ct || !ct.visible || ct.width <= 0 || ct.height <= 0) continue
            try {
              var cpt = ct.mapFromItem(topBarRightClickArea, px, py)
              if (cpt.x >= 0 && cpt.x <= ct.width && cpt.y >= 0 && cpt.y <= ct.height) {
                return true
              }
            } catch (e) {}
          }
        }
        return false
      }

      onPressed: function(mouse) {
        if (mouse.button === Qt.RightButton && isOverModuleSlot(mouse.x, mouse.y)) {
          mouse.accepted = false
          return
        }
      }

      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          if (isOverModuleSlot(mouse.x, mouse.y)) {
            mouse.accepted = false
            return
          }
          root.midnightThemeCenterOpen = !root.midnightThemeCenterOpen
          mouse.accepted = true
        }
      }
    }
  }

    PopupWindow {
      id: tooltipWindow

      visible: root.tooltipShown && root.tooltipTarget !== null && root.tooltipText !== "" && root.targetBelongsToWindow(root.tooltipTarget, barWindow)
      color: "transparent"
      implicitWidth: Math.ceil(tooltipBubble.implicitWidth)
      implicitHeight: Math.ceil(tooltipBubble.implicitHeight)

      anchor {
        id: tooltipAnchor
        window: barWindow
        adjustment: PopupAdjustment.Slide
        edges: Edges.Top | Edges.Left
        gravity: Edges.Bottom | Edges.Right
        rect.width: 1
        rect.height: 1

        onAnchoring: {
          var target = root.tooltipTarget
          if (!root.targetBelongsToWindow(target, barWindow)) return

          var popupWidth = tooltipWindow.implicitWidth
          var popupHeight = tooltipWindow.implicitHeight
          var localX = target.width / 2 - popupWidth / 2
          var localY = target.height + 6

          if (root.position === "bottom") {
            localY = -popupHeight - 6
          } else if (root.position === "left") {
            localX = target.width + 6
            localY = target.height / 2 - popupHeight / 2
          } else if (root.position === "right") {
            localX = -popupWidth - 6
            localY = target.height / 2 - popupHeight / 2
          }

          var point = barWindow.contentItem.mapFromItem(target, localX, localY)
          tooltipAnchor.rect.x = Math.round(point.x)
          tooltipAnchor.rect.y = Math.round(point.y)
        }
      }

      BorderSurface {
        id: tooltipBubble
        implicitWidth: tooltipLabel.implicitWidth + 20
        implicitHeight: tooltipLabel.implicitHeight + 14
        color: Commons.Color.tooltip.background
        borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
        radius: Style.cornerRadius

        Text {
          id: tooltipLabel
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: root.tooltipText
          color: Commons.Color.tooltip.text
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }
    }

    Component {
      id: horizontalBar

      Item {
        anchors.fill: parent

        CenterModules { anchors.fill: parent }

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          LeftModules {}

          FullscreenModeBadge {}
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: 6

          RightModules {}
        }
      }
    }

    Component {
      id: verticalBar

      Item {
        anchors.fill: parent

        CenterModules { anchors.fill: parent }

        Column {
          anchors.top: parent.top
          anchors.topMargin: Style.space(8)
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(8)

          LeftModules {}

          FullscreenModeBadge {}
        }

        RightModules {
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(8)
          anchors.horizontalCenter: parent.horizontalCenter
        }
      }
    }
  }

  Component { id: emptyModuleComponent; Item { implicitWidth: 0; implicitHeight: 0; visible: false } }

  component DragGhostPanel: PanelWindow {
    id: ghostWindow

    required property var ghostScreen
    readonly property bool screenMatches: root.barDragScreen === ghostScreen ||
      (root.barDragScreen && ghostScreen && root.barDragScreen.name && ghostScreen.name && root.barDragScreen.name === ghostScreen.name)
    readonly property bool active: root.barDragSource && root.barDragScreen && screenMatches
    readonly property var sourceItem: root.barDragSource ? root.barDragSource.activeItem : null
    readonly property int ghostPadding: Style.space(1)
    readonly property int ghostWidth: sourceItem ? Math.max(1, Math.ceil(sourceItem.width)) : 1
    readonly property int ghostHeight: sourceItem ? Math.max(1, Math.ceil(sourceItem.height)) : 1

    visible: active && sourceItem !== null
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-bar-drag-ghost"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Visual-only drag feedback. Keep the input region empty so the ghost can
    // sit under the cursor without stealing the MouseArea's active pointer grab.
    mask: Region {}

    Item {
      visible: ghostWindow.visible
      x: Math.round(root.barDragScreenX - root.barDragOffsetX - ghostWindow.ghostPadding)
      y: Math.round(root.barDragScreenY - root.barDragOffsetY - ghostWindow.ghostPadding)
      width: ghostWindow.ghostWidth + ghostWindow.ghostPadding * 2
      height: ghostWindow.ghostHeight + ghostWindow.ghostPadding * 2

      BorderSurface {
        anchors.fill: parent
        color: root.transparent ? "transparent" : root.background
        borderSpec: Border.flat(root.barForeground, 1)
        radius: Math.min(Style.cornerRadius, height / 2)
        opacity: root.transparent ? 0.45 : 0.94
      }

      Image {
        anchors.fill: parent
        anchors.margins: ghostWindow.ghostPadding
        source: root.barDragImageUrl
        fillMode: Image.Stretch
        smooth: true
        opacity: 0.84
      }
    }

    Rectangle {
      readonly property var targetRect: root.barDragTargetGeometry

      visible: ghostWindow.active && targetRect !== null
      x: targetRect ? Math.round(targetRect.x) : 0
      y: targetRect ? Math.round(targetRect.y) : 0
      width: targetRect ? targetRect.width : 0
      height: targetRect ? targetRect.height : 0
      color: Commons.Color.accent
      radius: Math.min(width, height) / 2
    }
  }

  component BarMoveGhostPanel: PanelWindow {
    id: moveGhostWindow

    required property var ghostScreen
    readonly property bool screenMatches: root.barMoveScreen === ghostScreen ||
      (root.barMoveScreen && ghostScreen && root.barMoveScreen.name && ghostScreen.name && root.barMoveScreen.name === ghostScreen.name)
    visible: root.barMoveActive && screenMatches
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-bar-move-ghost"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Visual-only preview of the candidate edge. Keep the input region empty
    // so the overlay never steals the gesture area's active pointer grab.
    mask: Region {}

    // One fixed-geometry slab per edge, crossfaded on candidate changes.
    // Resizing a single slab between edges repaints mid-transition and
    // flickers; fading between static ones does not.
    Repeater {
      model: ["top", "bottom", "left", "right"]

      BorderSurface {
        id: edgeSlab

        required property string modelData
        readonly property bool edgeVertical: modelData === "left" || modelData === "right"
        readonly property int edgeSize: edgeVertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal

        x: modelData === "right" ? parent.width - edgeSize : 0
        y: modelData === "bottom" ? parent.height - edgeSize : 0
        width: edgeVertical ? edgeSize : parent.width
        height: edgeVertical ? parent.height : edgeSize
        color: root.transparent ? "transparent" : root.background
        borderSpec: Border.flat(root.barForeground, 1)
        visible: opacity > 0
        opacity: root.barMoveCandidate === modelData ? (root.transparent ? 0.45 : 0.7) : 0

        Behavior on opacity {
          NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }
      }
    }
  }

  function findCenterAnchorEntry() {
    var entries = root.layoutEntries("center")
    var idx = root.entryIndex(entries, root.centerAnchor)
    return idx === -1 ? null : entries[idx]
  }

  component LeftModules: ModuleList {
    entries: root.layoutEntries("left")
    region: "left"
  }

  component FullscreenModeBadge: Rectangle {
    id: badgeRoot
    visible: root.fullscreenIndicatorVisible
    height: 20
    width: visible ? (badgeRow.implicitWidth + 14) : 0
    radius: 3
    color: badgeMouse.containsMouse ? Qt.rgba(1, 0.32, 0.77, 0.28) : Qt.rgba(1, 0.32, 0.77, 0.14)
    border.color: Commons.Color.accent
    border.width: 1
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.InOutCubic } }

    Row {
      id: badgeRow
      anchors.centerIn: parent
      spacing: 5

      Text {
        text: "󰊓"
        font.family: root.fontFamily
        font.pixelSize: 11
        color: Commons.Color.accent
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: "FULLSCREEN"
        font.family: root.fontFamily
        font.pixelSize: 9
        font.bold: true
        font.letterSpacing: 1.0
        color: Commons.Color.accent
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    MouseArea {
      id: badgeMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.run("hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"unset\" })'; hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"unset\" })'")
    }

    HoverHandler {
      onHoveredChanged: {
        if (hovered) {
          root.showTooltip(badgeRoot, "Fullscreen Mode Active (Click to restore window)")
        } else {
          root.hideTooltip(badgeRoot)
        }
      }
    }
  }

  component RightModules: ModuleList {
    entries: root.layoutEntries("right")
    region: "right"
    visible: true
  }

  component CenterModules: Item {
    id: centerRoot

    property var entries: root.layoutEntries("center")
    readonly property bool hasAnchor: root.entryIndex(entries, root.centerAnchor) !== -1
    readonly property var anchorEntry: root.findCenterAnchorEntry()
    visible: true

    Loader {
      anchors.fill: parent
      sourceComponent: root.vertical ? verticalCenterModules : horizontalCenterModules
    }

    Component {
      id: horizontalCenterModules

      Item {
        anchors.fill: parent

        CenterGestureArea { anchors.fill: parent }

        HoverHandler {
          onHoveredChanged: root.setCenterSectionHovered(hovered)
        }

        ModuleList {
          visible: !centerRoot.hasAnchor
          entries: centerRoot.entries
          region: "center"
          anchors.centerIn: parent
        }

        ModuleList {
          visible: centerRoot.hasAnchor
          entries: root.entriesBefore(centerRoot.entries, root.centerAnchor)
          region: "center"
          anchors.right: centerAnchorModule.left
          anchors.verticalCenter: centerAnchorModule.verticalCenter
        }

        ModuleSlot {
          id: centerAnchorModule
          visible: centerRoot.hasAnchor
          entry: centerRoot.anchorEntry
          region: "center"
          anchors.centerIn: parent
        }

        ModuleList {
          visible: centerRoot.hasAnchor
          entries: root.entriesAfter(centerRoot.entries, root.centerAnchor)
          region: "center"
          anchors.left: centerAnchorModule.right
          anchors.verticalCenter: centerAnchorModule.verticalCenter
        }
      }
    }

    Component {
      id: verticalCenterModules

      Item {
        anchors.fill: parent

        CenterGestureArea { anchors.fill: parent }

        HoverHandler {
          onHoveredChanged: root.setCenterSectionHovered(hovered)
        }

        ModuleList {
          visible: !centerRoot.hasAnchor
          entries: centerRoot.entries
          region: "center"
          anchors.centerIn: parent
        }

        ModuleList {
          visible: centerRoot.hasAnchor
          entries: root.entriesBefore(centerRoot.entries, root.centerAnchor)
          region: "center"
          anchors.bottom: centerAnchorModule.top
          anchors.horizontalCenter: centerAnchorModule.horizontalCenter
        }

        ModuleSlot {
          id: centerAnchorModule
          visible: centerRoot.hasAnchor
          entry: centerRoot.anchorEntry
          region: "center"
          anchors.centerIn: parent
        }

        ModuleList {
          visible: centerRoot.hasAnchor
          entries: root.entriesAfter(centerRoot.entries, root.centerAnchor)
          region: "center"
          anchors.top: centerAnchorModule.bottom
          anchors.horizontalCenter: centerAnchorModule.horizontalCenter
        }
      }
    }
  }

  component CenterGestureArea: MouseArea {
    id: gestureArea

    property bool dragging: false
    property bool suppressClick: false
    property real pressedX: 0
    property real pressedY: 0
    readonly property real dragThreshold: Style.space(4)

    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
    pressAndHoldInterval: 200

    function isOverInteractive(px, py) {
      if (root.moduleSlots) {
        for (var i = 0; i < root.moduleSlots.length; i++) {
          var slot = root.moduleSlots[i]
          if (!slot || !slot.visible || slot.width <= 0 || slot.height <= 0) continue
          try {
            var pt = slot.mapFromItem(gestureArea, px, py)
            if (pt.x >= 0 && pt.x <= slot.width && pt.y >= 0 && pt.y <= slot.height) {
              return true
            }
          } catch (e) {}
        }
      }
      if (root.clickTargets) {
        for (var j = 0; j < root.clickTargets.length; j++) {
          var ct = root.clickTargets[j]
          if (!ct || !ct.visible || ct.width <= 0 || ct.height <= 0) continue
          try {
            var cpt = ct.mapFromItem(gestureArea, px, py)
            if (cpt.x >= 0 && cpt.x <= ct.width && cpt.y >= 0 && cpt.y <= ct.height) {
              return true
            }
          } catch (e) {}
        }
      }
      return false
    }

    function startDrag(x, y) {
      if (dragging) return
      dragging = true
      root.beginBarMove(root.targetWindow(gestureArea))
      var scenePoint = gestureArea.mapToItem(null, x, y)
      root.updateBarMove(root.windowScreenPoint(scenePoint, root.barMoveWindow))
    }

    onPressed: function(mouse) {
      if (mouse.button === Qt.RightButton && isOverInteractive(mouse.x, mouse.y)) {
        mouse.accepted = false
        return
      }
      if (mouse.button === Qt.LeftButton) {
        dragging = false
        suppressClick = false
        pressedX = mouse.x
        pressedY = mouse.y
      }
    }

    onPressAndHold: function(mouse) {
      // A widget above us propagates its composed press-and-hold down here without
      // ever handing over the grab, so we'd get no release or cancel to end the move.
      if (mouse.button !== Qt.LeftButton) return
      if (!gestureArea.pressed) return
      startDrag(mouse.x, mouse.y)
    }

    onPositionChanged: function(mouse) {
      if (!(mouse.buttons & Qt.LeftButton)) return

      if (!dragging) {
        var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
        if (distance < dragThreshold) return
        startDrag(mouse.x, mouse.y)
        return
      }

      var scenePoint = gestureArea.mapToItem(null, mouse.x, mouse.y)
      root.updateBarMove(root.windowScreenPoint(scenePoint, root.barMoveWindow))
    }

    onReleased: function(mouse) {
      if (mouse.button === Qt.LeftButton) {
        if (!dragging) return
        dragging = false
        suppressClick = true
        root.finishBarMove()
        mouse.accepted = true
      }
    }

    onCanceled: {
      dragging = false
      suppressClick = false
      root.clearBarMove()
    }

    onClicked: function(mouse) {
      if (suppressClick) {
        suppressClick = false
        mouse.accepted = true
        return
      }
      if (mouse.button === Qt.RightButton) {
        if (isOverInteractive(mouse.x, mouse.y)) {
          mouse.accepted = false
          return
        }
        root.midnightThemeCenterOpen = !root.midnightThemeCenterOpen
        mouse.accepted = true
      }
    }

    onDoubleClicked: function(mouse) {
      if (suppressClick) {
        suppressClick = false
        return
      }
      if (mouse.button === Qt.LeftButton) {
        root.toggleTransparency()
        mouse.accepted = true
      }
    }
  }

  component ModuleList: Loader {
    id: moduleListRoot

    property var entries: []
    property string region: ""

    visible: entries.length > 0
    // A hidden list must not build its modules. The center section declares
    // both an anchored and an unanchored arrangement and shows whichever
    // fits, so leaving the other one loaded mounts every center module
    // twice — two IPC handlers registered for the same target, two clocks
    // ticking, two of every timer and fetch behind them.
    active: visible && entries.length > 0
    sourceComponent: root.vertical ? verticalModuleList : horizontalModuleList
    width: item ? item.implicitWidth : 0
    height: item ? item.implicitHeight : 0

    Component {
      id: horizontalModuleList

      Row {
        spacing: 0

        Repeater {
          model: moduleListRoot.entries

          ModuleSlot {
            required property var modelData
            entry: modelData
            region: moduleListRoot.region
          }
        }
      }
    }

    Component {
      id: verticalModuleList

      Column {
        spacing: 0

        Repeater {
          model: moduleListRoot.entries

          ModuleSlot {
            required property var modelData
            entry: modelData
            region: moduleListRoot.region
          }
        }
      }
    }
  }

  component ModuleSlot: Item {
    id: slot

    required property var entry
    property string region: ""
    property bool isLeftPanel: false
    readonly property string moduleName: root.entryId(entry)
    readonly property var moduleSettings: root.entrySettings(entry)
    readonly property string customType: root.customModuleType(entry)
    // Re-evaluate when the registry mutates (Component reference changes,
    readonly property bool isSysHud: root.isMidnightDoll && (moduleName === "midnight-doll.sys-hud" || moduleName === "midnight-doll.system-hud" || moduleName === "midnight-doll.hud")
    readonly property bool isVisualizer: root.isMidnightDoll && (moduleName === "midnight-doll.visualizer" || moduleName === "midnight-doll.cava")
    readonly property bool isBlockedInOtherTheme: !root.isMidnightDoll && (root.isMidnightOnlyWidget(moduleName) || isSysHud || isVisualizer)
    readonly property bool isAgents: moduleName === "omarchy.agents" || moduleName.endsWith(".agents")
    readonly property bool isMenu: root.isMidnightDoll && (moduleName === "omarchy.menu" || moduleName === "omarchy-menu")
    readonly property bool isWorkspaces: root.isMidnightDoll && (moduleName === "omarchy.workspaces" || moduleName === "omarchy-workspaces")
    readonly property bool isClock: root.isMidnightDoll && (moduleName === "omarchy.clock" || moduleName === "omarchy-clock")
    readonly property bool qmlCustom: customType === "qml"
    readonly property bool commandCustom: customType === "command"

    // Re-evaluate when the registry mutates (Component reference changes,
    // plugin enabled/disabled, etc.). Reading the `widgets` property creates
    // the binding dependency — the wrapped function call alone wouldn't.
    readonly property var registryComponent: {
      if (isBlockedInOtherTheme) return null
      if (isMenu) return null
      if (!root.barWidgetRegistry || !root.barWidgetRegistry.widgets) return null
      var w = root.barWidgetRegistry.widgets
      if (customType) return null
      var registryName = root.canonicalWidgetId(moduleName)
      if (w[registryName]) return w[registryName].component
      if (moduleName.endsWith(".agents") || moduleName === "omarchy.agents") {
        for (var k in w) {
          if ((k.endsWith(".agents") || k === "omarchy.agents") && w[k] && w[k].component)
            return w[k].component
        }
      }
      return null
    }
    readonly property bool registered: registryComponent !== null
    readonly property var activeItem: {
      if (isBlockedInOtherTheme) return null
      if (isMenu && menuLoader.item) return menuLoader.item
      if (isWorkspaces && workspacesOverlayLoader.item) return workspacesOverlayLoader.item
      if (isClock && clockOverlayLoader.item) return clockOverlayLoader.item
      if (registered) return registryLoader.item
      if (isAgents && agentsFallbackLoader.item) return agentsFallbackLoader.item
      if (isSysHud && sysHudLoader.item) return sysHudLoader.item
      if (isVisualizer && visualizerLoader.item) return visualizerLoader.item
      if (qmlCustom) return qmlLoader.item
      return componentLoader.item
    }
    readonly property bool hovered: moduleHover.hovered
    readonly property bool dragSource: root.barDragSource === slot
    readonly property var hostItem: registryLoader ? registryLoader.item : null
    readonly property bool panelOpen: root.activePopout === slot.activeItem || (hostItem && root.activePopout === hostItem)
    // Modules bigger than the mark they want (a text label in a padded slot,
    // a multi-line stack on a vertical bar) can say how long the open-panel
    // dot should be along the bar, so it tracks what the module paints
    // instead of a fraction of whatever slot it happens to fill.
    readonly property real panelIndicatorExtent: {
      var key = (root.vertical || isLeftPanel) ? "openPanelIndicatorHeight" : "openPanelIndicatorWidth"
      var hint = activeItem && key in activeItem ? activeItem[key] : undefined
      if (hint !== undefined && hint !== null && hint > 0) return Math.round(hint)
      return Math.max(Style.space(10), Math.round(((root.vertical || isLeftPanel) ? slot.height : slot.width) * 0.55))
    }
    implicitWidth: (!isBlockedInOtherTheme && activeItem && activeItem.visible) ? ((root.vertical || isLeftPanel) ? (isLeftPanel ? 35 : root.barSize) : activeItem.implicitWidth) : 0
    implicitHeight: (!isBlockedInOtherTheme && activeItem && activeItem.visible) ? activeItem.implicitHeight : 0
    width: implicitWidth
    height: implicitHeight
    visible: !isBlockedInOtherTheme
    z: modulePointer.dragging ? 100 : 0

    Component.onCompleted: root.registerModuleSlot(slot)
    Component.onDestruction: {
      if (root.barDragSource === slot) root.clearBarDrag()
      root.unregisterModuleSlot(slot)
    }

    HoverHandler { id: moduleHover }

    BorderSurface {
      visible: slot.dragSource
      anchors.fill: parent
      anchors.margins: Style.space(1)
      color: root.transparent ? "transparent" : root.background
      borderSpec: Border.flat(root.barForeground, 1)
      radius: Math.min(Style.cornerRadius, height / 2)
      opacity: root.transparent ? 0.22 : 0.32
    }

    Loader {
      id: componentLoader
      active: !slot.isBlockedInOtherTheme && !slot.qmlCustom && !slot.registered
      sourceComponent: slot.isBlockedInOtherTheme ? emptyModuleComponent : (slot.commandCustom ? customCommandModuleComponent : emptyModuleComponent)
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: registryLoader
      active: !slot.isBlockedInOtherTheme && slot.registered
      sourceComponent: (!slot.isBlockedInOtherTheme && slot.registered) ? slot.registryComponent : null
      anchors.fill: parent
      visible: true
      opacity: (slot.isWorkspaces || slot.isClock) ? 0 : (slot.dragSource ? 0.22 : 1.0)
      enabled: !slot.isWorkspaces && !slot.isClock
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: qmlLoader
      active: !slot.isBlockedInOtherTheme && slot.qmlCustom
      source: (!slot.isBlockedInOtherTheme && slot.qmlCustom) ? root.customModuleSource(slot.entry) : ""
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: sysHudLoader
      active: root.isMidnightDoll && slot.isSysHud && !slot.registered
      sourceComponent: root.isMidnightDoll ? midnightSystemHudComponent : null
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: visualizerLoader
      active: root.isMidnightDoll && slot.isVisualizer && !slot.registered
      sourceComponent: root.isMidnightDoll ? midnightVisualizerComponent : null
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: agentsFallbackLoader
      active: slot.isAgents && !slot.registered
      source: {
        if (!slot.isAgents || slot.registered) return ""
        var targetId = slot.moduleName || "omarchy.agents"
        if (targetId.indexOf(".") !== -1 && targetId !== "omarchy.agents") {
          return Qt.resolvedUrl("file://" + root.home + "/.config/omarchy/plugins/" + targetId + "/Panel.qml")
        }
        return Qt.resolvedUrl("file:///usr/share/omarchy/shell/plugins/agents/Panel.qml")
      }
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: menuLoader
      active: slot.isMenu
      sourceComponent: midnightMenuComponent
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: workspacesOverlayLoader
      active: slot.isWorkspaces
      sourceComponent: midnightWorkspacesOverlayComponent
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Loader {
      id: clockOverlayLoader
      active: slot.isClock
      sourceComponent: midnightClockOverlayComponent
      anchors.fill: parent
      opacity: slot.dragSource ? 0.22 : 1.0
      onLoaded: {
        slot.injectProps()
        Qt.callLater(slot.injectProps)
      }
    }

    Rectangle {
      id: openPanelIndicator

      readonly property int inset: Style.space(2)

      visible: !root.isMidnightDoll && opacity > 0
      opacity: !root.isMidnightDoll && slot.panelOpen && !slot.dragSource ? 0.9 : 0
      color: Commons.Color.accent
      radius: Math.min(width, height) / 2
      width: (root.vertical || slot.isLeftPanel) ? Style.space(2) : slot.panelIndicatorExtent
      height: (root.vertical || slot.isLeftPanel) ? slot.panelIndicatorExtent : Style.space(2)
      // The mark sits on the module's inner edge — the one facing the
      // desktop — so it underlines a top bar, overlines a bottom one, and
      // points inward from a left or right one. It reads as pointing at the
      // panel that opens on that side.
      x: (root.vertical || slot.isLeftPanel)
        ? ((root.position === "left" || slot.isLeftPanel) ? parent.width - width - inset : inset)
        : Math.round((parent.width - width) / 2)
      y: (root.vertical || slot.isLeftPanel)
        ? Math.round((parent.height - height) / 2)
        : (root.position === "top" ? parent.height - height - inset : inset)
      z: 50

      Behavior on opacity {
        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
      }
    }

    MouseArea {
      id: modulePointer

      property bool dragging: false
      property bool suppressClick: false
      property real pressedX: 0
      property real pressedY: 0
      readonly property bool canReorder: root.shell && typeof root.shell.mutateShellConfig === "function"
      readonly property real dragThreshold: Style.space(4)

      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      enabled: slot.visible && slot.width > 0 && slot.height > 0
      propagateComposedEvents: true
      cursorShape: root.moduleClickTargetAt(slot, mouseX, mouseY) ? Qt.PointingHandCursor : Qt.ArrowCursor
      // Do not assign drag.target here: ModuleSlot is owned by Row/Column
      // positioners, and mutating slot.x/slot.y can leave stale offsets that
      // make neighboring modules overlap after a small aborted drag.

      onPressed: function(mouse) {
        dragging = false
        suppressClick = false
        pressedX = mouse.x
        pressedY = mouse.y
        if (mouse.button === Qt.LeftButton) {
          root.clearBarDrag()
        }
        mouse.accepted = true
      }

      onPositionChanged: function(mouse) {
        if (!canReorder || !(mouse.buttons & Qt.LeftButton)) return

        var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
        if (distance >= dragThreshold) {
          if (!dragging) {
            root.barDragWindow = root.targetWindow(slot.activeItem) || root.targetWindow(slot)
            root.barDragScreen = root.barDragWindow ? root.barDragWindow.screen : null
            root.barDragOffsetX = pressedX
            root.barDragOffsetY = pressedY
            root.captureBarDragGhost(slot)
            root.barDragSource = slot
          }
          dragging = true
          root.hideTooltip(slot.activeItem)
        }

        if (dragging) {
          var scenePoint = slot.mapToItem(null, mouse.x, mouse.y)
          var screenPoint = root.barDragScreenPoint(scenePoint)
          root.barDragSceneX = scenePoint.x
          root.barDragSceneY = scenePoint.y
          root.barDragScreenX = screenPoint.x
          root.barDragScreenY = screenPoint.y

          var drop = root.moduleDropAtScene(scenePoint, slot)
          root.barDragTarget = drop ? drop.slot : null
          root.barDragAfter = drop ? drop.after : false
          root.barDragTargetGeometry = drop ? root.dropMarkerRect(drop.slot, drop.after) : null
        }
      }

      onReleased: function(mouse) {
        var wasDragging = dragging
        var targetSlot = root.barDragTarget
        var afterTarget = root.barDragAfter

        if (wasDragging) suppressClick = true

        dragging = false
        root.clearBarDrag()

        if (wasDragging && targetSlot && mouse.button === Qt.LeftButton) {
          root.dropBarModuleAtTarget(slot, targetSlot, afterTarget)
          mouse.accepted = true
        } else {
          mouse.accepted = true
        }
      }

      onCanceled: {
        dragging = false
        suppressClick = false
        root.clearBarDrag()
      }

      onClicked: function(mouse) {
        if (suppressClick) {
          suppressClick = false
          mouse.accepted = true
          return
        }

        if (root.pressModuleClickTarget(slot, mouse.button, mouse.x, mouse.y)) {
          mouse.accepted = true
          return
        }

        if (mouse.button === Qt.RightButton) {
          root.midnightThemeCenterOpen = !root.midnightThemeCenterOpen
          mouse.accepted = true
          return
        }

        mouse.accepted = false
      }

      onWheel: function(wheel) {
        if (root.wheelModuleClickTarget(slot, wheel.angleDelta.y, wheel.x, wheel.y)) {
          wheel.accepted = true
          return
        }
        wheel.accepted = false
      }
    }

    onActiveItemChanged: Qt.callLater(injectProps)
    onModuleSettingsChanged: injectProps()

    function injectProps() {
      if (typeof root === "undefined" || !root) return
      var barCtx = (slot.isLeftPanel ? (root.leftBarContext || root) : root)
      var target = activeItem
      if (target) {
        if ("bar" in target) target.bar = barCtx
        if ("moduleName" in target) target.moduleName = moduleName
        if ("settings" in target) target.settings = moduleSettings
      }
      if (hostItem && hostItem !== target) {
        if ("bar" in hostItem) hostItem.bar = barCtx
        if ("moduleName" in hostItem) hostItem.moduleName = moduleName
        if ("settings" in hostItem) hostItem.settings = moduleSettings
      }
    }

    Component {
      id: customCommandModuleComponent
      CustomCommandModule { entry: slot.entry }
    }

    Component {
      id: midnightSystemHudComponent
      MidnightSystemHud {}
    }

    Component {
      id: midnightVisualizerComponent
      MidnightCavaVisualizer {}
    }

    Component {
      id: midnightClockOverlayComponent

      Item {
        id: clockOverlayRoot
        property var bar: (slot.isLeftPanel ? (root.leftBarContext || root) : root)
        readonly property var hostItem: slot.hostItem
        readonly property bool opened: hostItem ? hostItem.opened === true : false
        readonly property bool isVertical: root.vertical || slot.isLeftPanel
        readonly property real openPanelIndicatorWidth: isVertical ? Style.bar.iconSlot : Math.max(20, clockContentRow.implicitWidth + 8)
        readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))
        readonly property bool popoutSwitchClosing: hostItem ? hostItem.popoutSwitchClosing === true : false

        function open() {
          if (hostItem && typeof hostItem.open === "function") hostItem.open()
        }
        function close() {
          if (hostItem && typeof hostItem.close === "function") hostItem.close()
        }
        function togglePanel() {
          if (hostItem && typeof hostItem.togglePanel === "function") hostItem.togglePanel()
        }
        function toggleWeekStart() {
          if (hostItem && typeof hostItem.toggleWeekStart === "function") hostItem.toggleWeekStart()
        }
        function closeForPopoutSwitch() {
          if (hostItem && typeof hostItem.closeForPopoutSwitch === "function") hostItem.closeForPopoutSwitch()
        }

        // Settings resolution from hostItem or slot
        property var clockSettings: (hostItem && hostItem.settings) ? hostItem.settings : (slot.moduleSettings || ({}))

        property string dateFormat: {
          if (clockSettings && clockSettings.dateFormat) return clockSettings.dateFormat
          return "full"
        }

        property string timeFormatMode: {
          if (clockSettings && clockSettings.timeFormat) {
            var tf = String(clockSettings.timeFormat)
            if (tf === "12h" || tf === "24h" || tf === "military") return tf
          }
          if (clockSettings && clockSettings.format) {
            var f = String(clockSettings.format)
            if (f.indexOf("AP") !== -1 || f.indexOf("ap") !== -1 || f.indexOf("h:") !== -1) return "12h"
            if (f.indexOf("HHmm") !== -1) return "military"
            if (f.indexOf("HH:mm") !== -1) return "24h"
          }
          return "military"
        }

        property bool precision: {
          if (clockSettings && clockSettings.precision !== undefined) return clockSettings.precision === true
          if (clockSettings && clockSettings.format) {
            var f2 = String(clockSettings.format)
            if (f2.indexOf(":ss") !== -1 || f2.indexOf("ss") !== -1) return true
          }
          return false
        }

        onClockSettingsChanged: {
          if (clockSettings) {
            if (clockSettings.dateFormat) dateFormat = clockSettings.dateFormat
            if (clockSettings.timeFormat) {
              timeFormatMode = clockSettings.timeFormat
            } else if (clockSettings.format) {
              var f = String(clockSettings.format)
              if (f.indexOf("AP") !== -1 || f.indexOf("ap") !== -1 || f.indexOf("h:") !== -1) timeFormatMode = "12h"
              else if (f.indexOf("HHmm") !== -1) timeFormatMode = "military"
              else if (f.indexOf("HH:mm") !== -1) timeFormatMode = "24h"
            }
            if (clockSettings.precision !== undefined) precision = (clockSettings.precision === true)
          }
        }

        function saveSettings(newDateFormat, newTimeFormatMode, newPrecision) {
          dateFormat = newDateFormat
          timeFormatMode = newTimeFormatMode
          precision = newPrecision

          var entry = { id: "omarchy.clock" }
          if (clockSettings) {
            for (var k in clockSettings) if (k !== "id") entry[k] = clockSettings[k]
          }
          entry.dateFormat = newDateFormat
          entry.timeFormat = newTimeFormatMode
          entry.precision = newPrecision

          // Keep format synced with canonical omarchy.clock presets
          if (newTimeFormatMode === "12h") {
            entry.format = newPrecision ? "dddd h:mm:ss AP" : "dddd h:mm AP"
            entry.verticalFormat = "h\n—\nmm\nAP"
          } else if (newTimeFormatMode === "military") {
            entry.format = newPrecision ? "dddd HHmmss" : "dddd HHmm"
            entry.verticalFormat = "HHmm"
          } else {
            entry.format = newPrecision ? "dddd HH:mm:ss" : "dddd HH:mm"
            entry.verticalFormat = "HH\n—\nmm"
          }

          if (hostItem) hostItem.settings = entry
          if (root.shell && typeof root.shell.updateEntryInline === "function") {
            root.shell.updateEntryInline("omarchy.clock", entry)
          }
        }

        function cycleDateFormat() {
          var formats = ["full", "compact", "iso", "dayDate"]
          var idx = formats.indexOf(dateFormat)
          var next = formats[(idx + 1) % formats.length]
          saveSettings(next, timeFormatMode, precision)
        }

        function cycleTimeFormat() {
          var modes = ["12h", "24h", "military"]
          var idx = modes.indexOf(timeFormatMode)
          var next = modes[(idx + 1) % modes.length]
          saveSettings(dateFormat, next, precision)
        }

        function togglePrecision() {
          saveSettings(dateFormat, timeFormatMode, !precision)
        }

        function dateFormatName() {
          if (dateFormat === "compact") return "Compact"
          if (dateFormat === "iso") return "YYYY-MM-DD"
          if (dateFormat === "dayDate") return "Day & Date"
          return "Full"
        }

        function timeFormatName() {
          if (timeFormatMode === "12h") return "12-hr"
          if (timeFormatMode === "24h") return "24-hr"
          return "Military"
        }

        property date currentDate: new Date()
        Timer {
          interval: clockOverlayRoot.precision ? 250 : 1000
          running: true
          repeat: true
          onTriggered: clockOverlayRoot.currentDate = new Date()
        }

        readonly property string dateString: {
          var d = clockOverlayRoot.currentDate
          var months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
          var days = ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]
          var shortDays = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]

          var mon = months[d.getMonth()]
          var dayNum = String(d.getDate()).padStart(2, "0")
          var yr = d.getFullYear()
          var dayName = days[d.getDay()]
          var shortDayName = shortDays[d.getDay()]

          if (dateFormat === "compact") {
            return shortDayName + " " + dayNum + " " + mon
          } else if (dateFormat === "iso") {
            var mNum = String(d.getMonth() + 1).padStart(2, "0")
            return yr + "-" + mNum + "-" + dayNum
          } else if (dateFormat === "dayDate") {
            return dayName + ", " + mon + " " + dayNum
          } else {
            return mon + " " + dayNum + " " + yr + " / " + dayName
          }
        }

        readonly property string timeString: {
          var d = clockOverlayRoot.currentDate
          var h = d.getHours()
          var m = String(d.getMinutes()).padStart(2, "0")
          var s = String(d.getSeconds()).padStart(2, "0")

          if (timeFormatMode === "12h") {
            var ap = h >= 12 ? "PM" : "AM"
            var h12 = h % 12
            if (h12 === 0) h12 = 12
            var hStr = String(h12)
            return precision ? (hStr + ":" + m + ":" + s + " " + ap) : (hStr + ":" + m + " " + ap)
          } else if (timeFormatMode === "24h") {
            var hh = String(h).padStart(2, "0")
            return precision ? (hh + ":" + m + ":" + s) : (hh + ":" + m)
          } else {
            var hh2 = String(h).padStart(2, "0")
            return precision ? (hh2 + m + s) : (hh2 + m)
          }
        }

        readonly property var verticalLines: {
          var d = clockOverlayRoot.currentDate
          var h = d.getHours()
          var m = String(d.getMinutes()).padStart(2, "0")
          var s = String(d.getSeconds()).padStart(2, "0")

          if (timeFormatMode === "12h") {
            var ap = h >= 12 ? "PM" : "AM"
            var h12 = h % 12
            if (h12 === 0) h12 = 12
            return precision ? [String(h12), m, s, ap] : [String(h12), "—", m, ap]
          } else if (timeFormatMode === "24h") {
            var hh = String(h).padStart(2, "0")
            return precision ? [hh, m, s] : [hh, "—", m]
          } else {
            var hh2 = String(h).padStart(2, "0")
            return precision ? [hh2, m, s] : [hh2, m]
          }
        }

        implicitWidth: isVertical ? root.barSize : (clockContentRow.implicitWidth + 18)
        implicitHeight: isVertical ? (verticalLines.length * Style.bar.iconSlot) : root.barSize

        Item {
          id: horizontalContainer
          visible: !clockOverlayRoot.isVertical
          anchors.fill: parent

          MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onEntered: root.showTooltip(horizontalContainer, "Left-click: Calendar · Middle-click: Timezone")
            onExited: root.hideTooltip(horizontalContainer)
            onClicked: function(mouse) {
              if (mouse.button === Qt.MiddleButton) {
                root.run("omarchy-menu-timezone")
              } else {
                clockOverlayRoot.togglePanel()
              }
            }
          }

          Row {
            id: clockContentRow
            anchors.centerIn: parent
            spacing: 5

            Text {
              text: "["
              color: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              renderType: Text.NativeRendering
              anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
              id: dateBox
              height: 22
              width: dateLabel.implicitWidth + 8
              radius: 3
              color: dateMouse.containsMouse ? Qt.rgba(1, 0.32, 0.77, 0.16) : "transparent"
              anchors.verticalCenter: parent.verticalCenter

              Behavior on color { ColorAnimation { duration: 120 } }

              Text {
                id: dateLabel
                anchors.centerIn: parent
                text: clockOverlayRoot.dateString
                color: Commons.Color.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }

              MouseArea {
                id: dateMouse
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: {
                  root.showTooltip(dateBox, "Date (" + clockOverlayRoot.dateFormatName() + ") · Right-click / Scroll: Cycle format")
                }
                onExited: root.hideTooltip(dateBox)
                onClicked: function(mouse) {
                  if (mouse.button === Qt.RightButton) {
                    clockOverlayRoot.cycleDateFormat()
                  } else if (mouse.button === Qt.MiddleButton) {
                    root.run("omarchy-menu-timezone")
                  } else {
                    clockOverlayRoot.togglePanel()
                  }
                }
                onWheel: function(wheel) {
                  clockOverlayRoot.cycleDateFormat()
                }
              }
            }

            Text {
              text: "/"
              color: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              renderType: Text.NativeRendering
              anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
              id: timeBox
              height: 22
              width: timeLabel.implicitWidth + 8
              radius: 3
              color: timeMouse.containsMouse ? Qt.rgba(1, 0.32, 0.77, 0.16) : "transparent"
              anchors.verticalCenter: parent.verticalCenter

              Behavior on color { ColorAnimation { duration: 120 } }

              Text {
                id: timeLabel
                anchors.centerIn: parent
                text: clockOverlayRoot.timeString
                color: Commons.Color.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }

              MouseArea {
                id: timeMouse
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: {
                  var modeStr = clockOverlayRoot.timeFormatName()
                  var secStr = clockOverlayRoot.precision ? "Seconds: ON" : "Seconds: OFF"
                  root.showTooltip(timeBox, "Time (" + modeStr + ") · Right-click: Cycle format (12h/24h/Military) · Scroll / Double-click: Toggle seconds (" + secStr + ")")
                }
                onExited: root.hideTooltip(timeBox)
                onDoubleClicked: function(mouse) {
                  if (mouse.button === Qt.LeftButton) {
                    clockOverlayRoot.togglePrecision()
                  }
                }
                onClicked: function(mouse) {
                  if (mouse.button === Qt.RightButton) {
                    clockOverlayRoot.cycleTimeFormat()
                  } else if (mouse.button === Qt.MiddleButton) {
                    clockOverlayRoot.togglePrecision()
                  } else {
                    clockOverlayRoot.togglePanel()
                  }
                }
                onWheel: function(wheel) {
                  clockOverlayRoot.togglePrecision()
                }
              }
            }

            Text {
              text: "]"
              color: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              renderType: Text.NativeRendering
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }

        Item {
          id: verticalContent
          visible: clockOverlayRoot.isVertical
          anchors.fill: parent

          MouseArea {
            id: vertMouse
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: {
              var modeStr = clockOverlayRoot.timeFormatName()
              var secStr = clockOverlayRoot.precision ? "Seconds: ON" : "Seconds: OFF"
              root.showTooltip(verticalContent, "Left-click: Calendar · Right-click: Cycle format (" + modeStr + ") · Scroll / Double-click: Toggle seconds (" + secStr + ")")
            }
            onExited: root.hideTooltip(verticalContent)
            onClicked: function(mouse) {
              if (mouse.button === Qt.RightButton) {
                clockOverlayRoot.cycleTimeFormat()
              } else if (mouse.button === Qt.MiddleButton) {
                clockOverlayRoot.togglePrecision()
              } else {
                clockOverlayRoot.togglePanel()
              }
            }
            onDoubleClicked: function(mouse) {
              if (mouse.button === Qt.LeftButton) {
                clockOverlayRoot.togglePrecision()
              }
            }
            onWheel: function(wheel) {
              clockOverlayRoot.togglePrecision()
            }
          }

          Column {
            anchors.centerIn: parent
            spacing: 0

            Repeater {
              model: clockOverlayRoot.verticalLines

              Text {
                required property string modelData
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData
                color: Commons.Color.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }
            }
          }
        }
      }
    }

    Component {
      id: midnightWorkspacesOverlayComponent

      Item {
        id: overlayRoot
        property var bar: (slot.isLeftPanel ? (root.leftBarContext || root) : root)
        readonly property var hostItem: registryLoader ? registryLoader.item : null
        readonly property var workspaceIds: {
          if (hostItem && typeof hostItem.workspaceIds === "function") {
            return hostItem.workspaceIds()
          }
          var ids = [1, 2, 3, 4, 5]
          var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
          for (var i = 0; i < values.length; i++) {
            var id = values[i].id
            if (id > 0 && id <= 10 && ids.indexOf(id) === -1) ids.push(id)
          }
          ids.sort(function(a, b) { return a - b })
          return ids
        }

        readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)
        implicitWidth: grid.implicitWidth + trailingGap
        implicitHeight: grid.implicitHeight

        GridLayout {
          id: grid
          anchors.fill: parent
          anchors.rightMargin: overlayRoot.trailingGap
          columns: root.vertical ? 1 : overlayRoot.workspaceIds.length
          columnSpacing: 2
          rowSpacing: root.vertical ? Style.space(2) : 0

          Repeater {
            model: overlayRoot.workspaceIds

            Item {
              required property int modelData

              readonly property var workspace: {
                if (hostItem && typeof hostItem.workspaceById === "function") {
                  return hostItem.workspaceById(modelData)
                }
                var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
                for (var i = 0; i < values.length; i++) {
                  if (values[i].id === modelData) return values[i]
                }
                return null
              }
              readonly property bool occupied: workspace !== null && workspace.toplevels && workspace.toplevels.values.length > 0
              readonly property bool focused: Hyprland.focusedWorkspace !== null && Hyprland.focusedWorkspace.id === modelData
              readonly property int notificationCount: {
                var _ = root.urgentTick
                return root.workspaceNotificationCount(modelData, workspace)
              }
              readonly property bool hasNotification: notificationCount > 0

              implicitWidth: btn.labelWidth + 8
              implicitHeight: root.barSize

              // Accent background fill for focused workspace
              Rectangle {
                visible: focused
                anchors.centerIn: parent
                width: parent.width
                height: root.barSize - 6
                color: Commons.Color.accent
                radius: 0
              }

              // Cyber chamfer notification tab hanging just below the bar border (visible in normal non-transparent mode)
              Item {
                id: chamferTab
                visible: hasNotification && !focused && !root.vertical && !root.transparent
                z: 1000
                anchors.top: parent.bottom
                anchors.topMargin: -1
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(20, chamferCountText.implicitWidth + 10)
                height: 10

                readonly property real chamfer: 3.5

                Shape {
                  anchors.fill: parent
                  asynchronous: false
                  preferredRendererType: Shape.CurveRenderer

                  // 1. Dark fill matching the bar background, extending slightly upward to seamlessly mask the bar's bottom border
                  ShapePath {
                    strokeWidth: 0
                    strokeColor: "transparent"
                    fillColor: Qt.rgba(1/255, 1/255, 1/255, root.barOpacity)

                    startX: 0
                    startY: -2
                    PathLine { x: chamferTab.width; y: -2 }
                    PathLine { x: chamferTab.width; y: 0.5 }
                    PathLine { x: chamferTab.width - chamferTab.chamfer; y: chamferTab.height }
                    PathLine { x: chamferTab.chamfer; y: chamferTab.height }
                    PathLine { x: 0; y: 0.5 }
                    PathLine { x: 0; y: -2 }
                  }

                  // 2. Accent border outline on angled sides and bottom (top remains open to flow seamlessly from the bar)
                  ShapePath {
                    strokeWidth: 1.0
                    strokeColor: Commons.Color.accent
                    fillColor: "transparent"
                    capStyle: ShapePath.FlatCap
                    joinStyle: ShapePath.MiterJoin

                    startX: 0
                    startY: 0.5
                    PathLine { x: chamferTab.chamfer; y: chamferTab.height }
                    PathLine { x: chamferTab.width - chamferTab.chamfer; y: chamferTab.height }
                    PathLine { x: chamferTab.width; y: 0.5 }
                  }
                }

                Text {
                  id: chamferCountText
                  anchors.horizontalCenter: parent.horizontalCenter
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.verticalCenterOffset: 0.5
                  text: notificationCount > 99 ? "99+" : String(notificationCount)
                  font.family: root.fontFamily
                  font.pixelSize: 8
                  font.bold: true
                  color: Commons.Color.accent
                  renderType: Text.NativeRendering
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.markWorkspaceVisited(modelData)
                    if (hostItem && typeof hostItem.focusWorkspace === "function") {
                      hostItem.focusWorkspace(modelData)
                    } else {
                      root.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + modelData + "\" })"))
                    }
                  }
                }

                HoverHandler {
                  onHoveredChanged: {
                    if (hovered && root.bar) {
                      root.bar.showTooltip(chamferTab, "Workspace " + modelData + " (" + notificationCount + (notificationCount === 1 ? " notification)" : " notifications)") + " — click to focus")
                    } else if (!hovered && root.bar) {
                      root.bar.hideTooltip(chamferTab)
                    }
                  }
                }
              }

              // Notification count badge directly under workspace with a small 1-px bordered circle (visible when bar background is transparent)
              Rectangle {
                id: circleBadge
                visible: hasNotification && !focused && !root.vertical && root.transparent
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.bottom
                anchors.topMargin: 1
                height: 12
                width: Math.max(height, circleCountText.implicitWidth + 6)
                radius: height / 2
                color: "#010101"
                border.width: 1
                border.color: Commons.Color.accent
                z: 1000

                Text {
                  id: circleCountText
                  anchors.centerIn: parent
                  text: notificationCount > 99 ? "99+" : String(notificationCount)
                  font.family: root.fontFamily
                  font.pixelSize: 8
                  font.bold: true
                  color: Commons.Color.accent
                  renderType: Text.NativeRendering
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.markWorkspaceVisited(modelData)
                    if (hostItem && typeof hostItem.focusWorkspace === "function") {
                      hostItem.focusWorkspace(modelData)
                    } else {
                      root.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + modelData + "\" })"))
                    }
                  }
                }

                HoverHandler {
                  onHoveredChanged: {
                    if (hovered && root.bar) {
                      root.bar.showTooltip(circleBadge, "Workspace " + modelData + " (" + notificationCount + (notificationCount === 1 ? " notification)" : " notifications)") + " — click to focus")
                    } else if (!hovered && root.bar) {
                      root.bar.hideTooltip(circleBadge)
                    }
                  }
                }
              }

              WidgetButton {
                id: btn
                anchors.fill: parent
                bar: overlayRoot.bar
                text: "[" + (modelData === 10 ? "0" : String(modelData)) + "]"
                foreground: focused ? "#010101" : Commons.Color.accent
                active: false
                useActiveColor: false
                fontFamily: root.fontFamily
                opacity: 1.0
                horizontalMargin: 2
                verticalPadding: 2
                fixedWidth: -1
                fixedHeight: root.barSize
                onPressed: function() {
                  root.markWorkspaceVisited(modelData)
                  if (hostItem && typeof hostItem.focusWorkspace === "function") {
                    hostItem.focusWorkspace(modelData)
                  } else {
                    root.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + modelData + "\" })"))
                  }
                }
              }

              HoverHandler {
                onHoveredChanged: {
                  if (hovered && hasNotification && root.bar) {
                    root.bar.showTooltip(parent, "Workspace " + modelData + " (" + notificationCount + (notificationCount === 1 ? " notification)" : " notifications)"))
                  } else if (!hovered && root.bar) {
                    root.bar.hideTooltip(parent)
                  }
                }
              }
            }
          }
        }
      }
    }

    Component {
      id: midnightMenuComponent

      Item {
        id: menuContainer
        implicitHeight: root.barSize
        implicitWidth: menuRow.implicitWidth
        height: root.barSize
        width: implicitWidth

        Row {
          id: menuRow
          spacing: 0
          anchors.verticalCenter: parent.verticalCenter
          height: root.barSize

        Item {
          id: menuBtn
          width: (root.vertical || slot.isLeftPanel) ? root.barSize : 28
          height: (root.vertical || slot.isLeftPanel) ? 28 : root.barSize
          anchors.verticalCenter: parent.verticalCenter

          Text {
            anchors.centerIn: parent
            text: root.effectiveMenuIcon
            font.family: root.fontFamily
            font.pixelSize: 19
            color: menuMouse.containsMouse ? root.urgent : root.resolvedMenuIconColor

            Behavior on color {
              ColorAnimation { duration: 120 }
            }
          }

          MouseArea {
            id: menuMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onEntered: root.showTooltip(menuBtn, "Menu (Right-click: terminal)")
            onExited: root.hideTooltip(menuBtn)
            onClicked: function(mouse) {
              if (mouse.button === Qt.RightButton) root.run("xdg-terminal-exec")
              else root.run("omarchy-shell shell toggle omarchy.menu '{\"menu\":\"root\"}'")
            }
          }
        }

        Row {
          id: hudTitleRow
          visible: !root.vertical && !slot.isLeftPanel && slot.region === "left"
          spacing: 0
          anchors.verticalCenter: parent.verticalCenter
          leftPadding: 6
          rightPadding: 8

          Item {
            visible: root.effectiveHudTitle !== ""
            width: hudTitleText.implicitWidth
            height: hudTitleText.implicitHeight
            anchors.verticalCenter: parent.verticalCenter

            Text {
              id: hudTitleText
              anchors.fill: parent
              text: root.effectiveHudTitle
              font.family: root.fontFamily
              font.bold: true
              font.pixelSize: 12
              color: hudTitleMouse.containsMouse ? Commons.Color.accent : root.resolvedHudTitleColor
              anchors.verticalCenter: parent.verticalCenter
            }

            MouseArea {
              id: hudTitleMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              onEntered: root.showTooltip(hudTitleMouse, "Midnight Doll Control Center (Right-click bar)")
              onExited: root.hideTooltip(hudTitleMouse)
              onClicked: root.midnightThemeCenterOpen = !root.midnightThemeCenterOpen
            }
          }
          Text {
            visible: root.effectiveHudTitle !== "" && root.effectiveHudSubtitle !== ""
            text: " // "
            font.family: root.fontFamily
            font.bold: true
            font.pixelSize: 12
            color: Qt.rgba(1, 1, 1, 0.4)
            anchors.verticalCenter: parent.verticalCenter
          }
          Item {
            visible: root.effectiveHudSubtitle !== ""
            width: hudSubtitleText.implicitWidth
            height: hudSubtitleText.implicitHeight
            anchors.verticalCenter: parent.verticalCenter

            Text {
              id: hudSubtitleText
              anchors.fill: parent
              text: root.effectiveHudSubtitle
              font.family: root.fontFamily
              font.bold: true
              font.pixelSize: 12
              color: (hudSubMouse.enabled && hudSubMouse.containsMouse) ? "#ffffff" : root.resolvedHudSubtitleColor

              Behavior on color {
                ColorAnimation { duration: 120 }
              }
            }

            MouseArea {
              id: hudSubMouse
              anchors.centerIn: parent
              width: parent.width + 8
              height: root.barSize
              enabled: root.effectiveHudCommand !== ""
              hoverEnabled: enabled
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              property bool tooltipHovered: containsMouse
              onEntered: {
                var tip = root.hudTooltipText()
                if (tip) root.showTooltip(hudSubMouse, tip)
              }
              onExited: root.hideTooltip(hudSubMouse)
              onClicked: {
                if (root.effectiveHudCommand) root.run(root.effectiveHudCommand)
              }
            }
          }
        }
      }
    }
    }
  }

  component CustomCommandModule: WidgetButton {
    id: customRoot

    required property var entry
    readonly property string moduleName: root.entryId(entry)
    readonly property var settings: root.entrySettings(entry)
    property string outputText: ""
    property string outputTooltip: ""
    property bool outputActive: false

    function setting(name, fallback) {
      var value = settings ? settings[name] : undefined
      return value === undefined || value === null ? fallback : value
    }

    function update(raw) {
      var data = Util.parseModuleJson(raw)
      var klass = data.class || data.alt || ""

      outputText = data.text || String(raw || "").trim()
      outputTooltip = data.tooltip || String(setting("tooltip", ""))
      outputActive = klass === "active" || (Array.isArray(klass) && klass.indexOf("active") !== -1)
    }

    bar: root
    text: outputText || String(setting("text", ""))
    tooltipText: outputTooltip || String(setting("tooltip", ""))
    active: outputActive
    keepSpace: setting("keepSpace", false) === true
    horizontalMargin: Number(setting("horizontalMargin", 7.5))
    verticalPadding: Number(setting("verticalPadding", 6))
    fontSize: Number(setting("fontSize", 12))

    onPressed: function(button) {
      var command = ""
      if (button === Qt.RightButton)
        command = String(setting("onRightClick", ""))
      else if (button === Qt.MiddleButton)
        command = String(setting("onMiddleClick", ""))
      else
        command = String(setting("onClick", ""))

      if (command) root.run(command)
    }

    Process {
      id: customProc
      command: ["bash", "-lc", String(customRoot.setting("exec", ""))]
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: customRoot.update(text)
      }
    }

    Timer {
      interval: Math.max(1, Number(customRoot.setting("interval", 5))) * 1000
      running: String(customRoot.setting("exec", "")) !== ""
      repeat: true
      triggeredOnStart: true
      onTriggered: root.runProcess(customProc)
    }
  }

  component MidnightSystemHud: Item {
    id: sysHudRoot
    visible: root.isMidnightDoll && !root.barHidden
    height: root.barSize
    implicitWidth: sysHudRow.implicitWidth
    implicitHeight: root.barSize
    width: implicitWidth

    property bool pressable: true
    function triggerPress(button) {
      if (root.effectiveHudCommand) root.run(root.effectiveHudCommand)
    }

    property int cpuVal: 0
    property int cpuTemp: 0
    property int fanVal: 0
    property int fanPct: 0
    property var fanList: [0]
    property int memVal: 0
    property string memGb: "0G"
    property int dskVal: 0
    property string rxRate: "0B"
    property string txRate: "0B"
    property int connsVal: 0

    function updateMetrics(raw) {
      if (!raw) return
      var parts = String(raw).trim().split(";")
      for (var i = 0; i < parts.length; i++) {
        var kv = parts[i].split(":")
        if (kv.length === 2) {
          var k = kv[0]
          var v = kv[1]
          if (k === "CPU") cpuVal = parseInt(v, 10) || 0
          else if (k === "CPUTEMP" || k === "CPU_TEMP" || k === "TEMP") cpuTemp = parseInt(v, 10) || 0
          else if (k === "FAN" || k === "FAN_RPM") fanVal = parseInt(v, 10) || 0
          else if (k === "FAN_PCT") {
            fanPct = parseInt(v, 10) || 0
            if (fanList.length <= 1) fanList = [fanPct]
          }
          else if (k === "FAN_PCTS") {
            var arr = v.split(",")
            var pcts = []
            for (var j = 0; j < arr.length; j++) {
              var n = parseInt(arr[j], 10)
              if (!isNaN(n)) pcts.push(n)
            }
            if (pcts.length > 0) fanList = pcts
          }
          else if (k === "MEM") memVal = parseInt(v, 10) || 0
          else if (k === "MEM_GB") memGb = v
          else if (k === "DSK") dskVal = parseInt(v, 10) || 0
          else if (k === "RX") rxRate = v
          else if (k === "TX") txRate = v
          else if (k === "CONNS") connsVal = parseInt(v, 10) || 0
        }
      }
      root.liveCpuVal = cpuVal
      root.liveCpuTemp = cpuTemp
      root.liveMemVal = memVal
      root.liveMemGb = memGb
      root.liveDskVal = dskVal
    }

    Process {
      id: sysProc
      command: ["/bin/bash", root.midnightThemeDir + "/bin/sys-hud.sh"]
      stdout: SplitParser {
        onRead: function(line) {
          sysHudRoot.updateMetrics(line)
        }
      }
    }

    Timer {
      interval: 1500
      running: sysHudRoot.visible
      repeat: true
      triggeredOnStart: true
      onTriggered: sysProc.running = true
    }

    Row {
      id: sysHudRow
      anchors.verticalCenter: parent.verticalCenter
      spacing: 6

      // Hardware Telemetry Group (CPU, FAN, RAM, DSK) -> Launches btop
      Row {
        id: hwGroup
        visible: root.hudMeterCpu || root.hudMeterFan || root.hudMeterRam || root.hudMeterDsk
        spacing: 6
        width: implicitWidth
        height: root.barSize
        anchors.verticalCenter: parent.verticalCenter
        property bool pressable: true
        function triggerPress(button) {
          if (root.effectiveHudCommand) root.run(root.effectiveHudCommand)
        }
        Component.onCompleted: if (typeof root.registerClickTarget === "function") root.registerClickTarget(this)
        Component.onDestruction: if (typeof root.unregisterClickTarget === "function") root.unregisterClickTarget(this)

        HoverHandler {
          onHoveredChanged: {
            if (hovered) root.showTooltip(hwGroup, root.hudTooltipText() || "Activity Monitor (btop)")
            else root.hideTooltip(hwGroup)
          }
        }

        // CPU Gauge
        Row {
          visible: root.hudMeterCpu
          spacing: 4
          anchors.verticalCenter: parent.verticalCenter
          Text {
            text: "CPU"
            font.family: root.fontFamily
            font.pixelSize: 8
            font.bold: true
            color: root.secondaryColor
            rightPadding: 2
            anchors.verticalCenter: parent.verticalCenter
          }
          Rectangle {
            width: 20
            height: 4
            color: Qt.rgba(1, 1, 1, 0.15)
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
              anchors.left: parent.left
              height: parent.height
              width: Math.max(1, Math.round(parent.width * (sysHudRoot.cpuVal / 100.0)))
              color: sysHudRoot.cpuVal > 80 ? root.urgent : Commons.Color.accent
            }
          }
          Text {
            text: sysHudRoot.cpuVal + "%"
            font.family: root.fontFamily
            font.pixelSize: 8
            color: Commons.Color.foreground
            width: 22
            horizontalAlignment: Text.AlignLeft
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            visible: sysHudRoot.cpuTemp > 0
            text: sysHudRoot.cpuTemp + "°C"
            font.family: root.fontFamily
            font.pixelSize: 8
            color: sysHudRoot.cpuTemp > 80 ? root.urgent : Commons.Color.foreground
            width: visible ? 24 : 0
            horizontalAlignment: Text.AlignLeft
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // Divider
        Text {
          visible: root.hudMeterCpu && (root.hudMeterFan || root.hudMeterRam || root.hudMeterDsk)
          text: "|"
          font.family: root.fontFamily
          font.pixelSize: 8
          color: Qt.rgba(1, 1, 1, 0.22)
          anchors.verticalCenter: parent.verticalCenter
        }

        // FAN Gauge (Vertical Bars per Fan)
        Row {
          visible: root.hudMeterFan
          spacing: 4
          anchors.verticalCenter: parent.verticalCenter
          Text {
            text: "FAN"
            font.family: root.fontFamily
            font.pixelSize: 8
            font.bold: true
            color: root.secondaryColor
            rightPadding: 2
            anchors.verticalCenter: parent.verticalCenter
          }
          Row {
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
              model: sysHudRoot.fanList
              Rectangle {
                width: 3
                height: 10
                color: Qt.rgba(1, 1, 1, 0.15)
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                  anchors.bottom: parent.bottom
                  anchors.left: parent.left
                  anchors.right: parent.right
                  height: Math.max(modelData > 0 ? 1 : 0, Math.round(parent.height * (Math.min(100, modelData) / 100.0)))
                  color: modelData > 80 ? root.urgent : Commons.Color.accent
                }
              }
            }
          }
          Text {
            text: sysHudRoot.fanVal > 0 ? (sysHudRoot.fanVal >= 10000 ? (sysHudRoot.fanVal / 1000).toFixed(1) + "k" : String(sysHudRoot.fanVal)) : "OFF"
            font.family: root.fontFamily
            font.pixelSize: 8
            color: sysHudRoot.fanPct > 80 ? root.urgent : Commons.Color.foreground
            width: 24
            horizontalAlignment: Text.AlignLeft
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // Divider
        Text {
          visible: root.hudMeterFan && (root.hudMeterRam || root.hudMeterDsk)
          text: "|"
          font.family: root.fontFamily
          font.pixelSize: 8
          color: Qt.rgba(1, 1, 1, 0.22)
          anchors.verticalCenter: parent.verticalCenter
        }

        // RAM / MEM Gauge
        Row {
          visible: root.hudMeterRam
          spacing: 4
          anchors.verticalCenter: parent.verticalCenter
          Text {
            text: "RAM"
            font.family: root.fontFamily
            font.pixelSize: 8
            font.bold: true
            color: root.secondaryColor
            rightPadding: 2
            anchors.verticalCenter: parent.verticalCenter
          }
          Rectangle {
            width: 20
            height: 4
            color: Qt.rgba(1, 1, 1, 0.15)
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
              anchors.left: parent.left
              height: parent.height
              width: Math.max(1, Math.round(parent.width * (sysHudRoot.memVal / 100.0)))
              color: sysHudRoot.memVal > 85 ? root.urgent : Commons.Color.accent
            }
          }
          Text {
            text: sysHudRoot.memVal + "%"
            font.family: root.fontFamily
            font.pixelSize: 8
            color: Commons.Color.foreground
            width: 22
            horizontalAlignment: Text.AlignLeft
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // Divider
        Text {
          visible: root.hudMeterRam && root.hudMeterDsk
          text: "|"
          font.family: root.fontFamily
          font.pixelSize: 8
          color: Qt.rgba(1, 1, 1, 0.22)
          anchors.verticalCenter: parent.verticalCenter
        }

        // DISK Gauge
        Row {
          visible: root.hudMeterDsk
          spacing: 4
          anchors.verticalCenter: parent.verticalCenter
          Text {
            text: "DSK"
            font.family: root.fontFamily
            font.pixelSize: 8
            font.bold: true
            color: root.secondaryColor
            rightPadding: 2
            anchors.verticalCenter: parent.verticalCenter
          }
          Rectangle {
            width: 20
            height: 4
            color: Qt.rgba(1, 1, 1, 0.15)
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
              anchors.left: parent.left
              height: parent.height
              width: Math.max(1, Math.round(parent.width * (sysHudRoot.dskVal / 100.0)))
              color: sysHudRoot.dskVal > 90 ? root.urgent : Commons.Color.accent
            }
          }
          Text {
            text: sysHudRoot.dskVal + "%"
            font.family: root.fontFamily
            font.pixelSize: 8
            color: Commons.Color.foreground
            width: 22
            horizontalAlignment: Text.AlignLeft
            anchors.verticalCenter: parent.verticalCenter
          }
        }
      }

      // Divider
      Text {
        visible: hwGroup.visible && commsGroup.visible
        text: "|"
        font.family: root.fontFamily
        font.pixelSize: 8
        color: Qt.rgba(1, 1, 1, 0.22)
        anchors.verticalCenter: parent.verticalCenter
      }

      // Comms Telemetry Group (CONNS, NET) -> Launches smart comms inspector
      Row {
        id: commsGroup
        visible: root.hudMeterConns || root.hudMeterNet
        spacing: 6
        width: implicitWidth
        height: root.barSize
        anchors.verticalCenter: parent.verticalCenter
        property bool pressable: true
        function triggerPress(button) {
          root.run("omarchy-launch-or-focus-tui --app-id=TUI.float " + root.midnightThemeDir + "/bin/launch-comms.sh")
        }
        Component.onCompleted: if (typeof root.registerClickTarget === "function") root.registerClickTarget(this)
        Component.onDestruction: if (typeof root.unregisterClickTarget === "function") root.unregisterClickTarget(this)

        HoverHandler {
          onHoveredChanged: {
            if (hovered) root.showTooltip(commsGroup, "Comms & Network Inspector")
            else root.hideTooltip(commsGroup)
          }
        }

        // Connections Indicator
        Row {
          visible: root.hudMeterConns
          spacing: 4
          anchors.verticalCenter: parent.verticalCenter
          Text {
            text: "CONNS"
            font.family: root.fontFamily
            font.pixelSize: 8
            font.bold: true
            color: root.secondaryColor
            rightPadding: 2
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: String(sysHudRoot.connsVal)
            font.family: root.fontFamily
            font.pixelSize: 8
            color: sysHudRoot.connsVal > 100 ? root.urgent : Commons.Color.accent
            width: 18
            horizontalAlignment: Text.AlignLeft
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // Divider
        Text {
          visible: root.hudMeterConns && root.hudMeterNet
          text: "|"
          font.family: root.fontFamily
          font.pixelSize: 8
          color: Qt.rgba(1, 1, 1, 0.22)
          anchors.verticalCenter: parent.verticalCenter
        }

        // NET Rates
        Row {
          visible: root.hudMeterNet
          spacing: 4
          anchors.verticalCenter: parent.verticalCenter
          Text {
            text: "NET"
            font.family: root.fontFamily
            font.pixelSize: 8
            font.bold: true
            color: root.secondaryColor
            rightPadding: 2
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: "▲" + sysHudRoot.txRate + " ▼" + sysHudRoot.rxRate
            font.family: root.fontFamily
            font.pixelSize: 8
            color: Commons.Color.accent
            width: 78
            horizontalAlignment: Text.AlignLeft
            anchors.verticalCenter: parent.verticalCenter
          }
        }
      }
    }
  }

  component MidnightCavaVisualizer: Item {
    id: cavaRoot
    visible: root.isMidnightDoll && !root.barHidden
    height: root.barSize
    implicitWidth: cavaRow.implicitWidth
    implicitHeight: root.barSize
    width: implicitWidth

    property bool pressable: true
    function triggerPress(button) {
      var isRight = (button === Qt.RightButton)
      var customCmd = root.getBarAction("visualizer", isRight ? "rightClick" : "click")
      if (customCmd) {
        root.run(customCmd)
        return
      }
      if (isRight) {
        cavaRoot.launchEqualizerOrAudioSettings()
      } else {
        cavaRoot.launchCliamp()
      }
    }

    function launchCliamp() {
      var script = root.midnightThemeDir + "/bin/launch-cliamp.sh"
      var fallbackCmd = "omarchy-launch-tui --app-id=TUI.cliamp cliamp 2>/dev/null || xdg-terminal-exec cliamp 2>/dev/null || ghostty -e cliamp 2>/dev/null || foot -e cliamp 2>/dev/null || cliamp"
      var cmd = "test -x \"" + script + "\" && \"" + script + "\" || (" + fallbackCmd + ")"
      root.run(cmd)
    }

    function launchEqualizerOrAudioSettings() {
      var script = root.midnightThemeDir + "/bin/launch-audio-tool.sh"
      var fallbackCmd = 'if command -v easyeffects >/dev/null 2>&1; then (omarchy-launch-or-focus easyeffects easyeffects 2>/dev/null || easyeffects); elif command -v jamesdsp >/dev/null 2>&1; then (omarchy-launch-or-focus jamesdsp jamesdsp 2>/dev/null || jamesdsp); elif command -v pulseaudio-equalizer-gtk >/dev/null 2>&1; then (omarchy-launch-or-focus pulseaudio-equalizer-gtk pulseaudio-equalizer-gtk 2>/dev/null || pulseaudio-equalizer-gtk); elif command -v qpaeq >/dev/null 2>&1; then (omarchy-launch-or-focus qpaeq qpaeq 2>/dev/null || qpaeq); elif command -v pavucontrol >/dev/null 2>&1; then (omarchy-launch-or-focus pavucontrol pavucontrol 2>/dev/null || pavucontrol); elif command -v pavucontrol-qt >/dev/null 2>&1; then (omarchy-launch-or-focus pavucontrol-qt pavucontrol-qt 2>/dev/null || pavucontrol-qt); else omarchy-shell shell toggle omarchy.audio; fi'
      var cmd = "test -x \"" + script + "\" && \"" + script + "\" || (" + fallbackCmd + ")"
      root.run(cmd)
    }

    Component.onCompleted: if (typeof root.registerClickTarget === "function") root.registerClickTarget(cavaRoot)
    Component.onDestruction: if (typeof root.unregisterClickTarget === "function") root.unregisterClickTarget(cavaRoot)

    property var spectrum: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property real bassLevel: 0
    property real midLevel: 0
    property real airLevel: 0

    function updateValues(vals) {
      spectrum = vals
      var b = 0, m = 0, a = 0
      for (var i = 0; i < 4; i++) b += (vals[i] || 0)
      for (var j = 4; j < 10; j++) m += (vals[j] || 0)
      for (var k = 10; k < 16; k++) a += (vals[k] || 0)
      bassLevel = Math.min(1.0, (b / 4) / 100.0)
      midLevel = Math.min(1.0, (m / 6) / 100.0)
      airLevel = Math.min(1.0, (a / 6) / 100.0)
      waveCanvas.requestPaint()
    }

    property Timer cavaRestartTimer: Timer {
      interval: 1000
      onTriggered: {
        if (cavaRoot.visible) cavaProc.running = true
      }
    }

    Process {
      id: cavaProc
      command: ["cava", "-p", root.midnightThemeDir + "/cava.conf"]
      running: cavaRoot.visible
      onExited: function(exitCode, exitStatus) {
        cavaRoot.spectrum = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        cavaRoot.bassLevel = 0
        cavaRoot.midLevel = 0
        cavaRoot.airLevel = 0
        waveCanvas.requestPaint()
        cavaRestartTimer.restart()
      }
      stdout: SplitParser {
        onRead: function(line) {
          if (!line) return
          var parts = line.trim().split(";")
          var vals = []
          for (var i = 0; i < parts.length; i++) {
            if (parts[i] !== "") vals.push(parseInt(parts[i], 10) || 0)
          }
          if (vals.length >= 12) {
            cavaRoot.updateValues(vals)
          }
        }
      }
    }

    Row {
      id: cavaRow
      anchors.verticalCenter: parent.verticalCenter
      spacing: 2

    // Inverted Stacked Meters: AIR (top), MID (middle), BASS (bottom)
    Column {
      anchors.verticalCenter: parent.verticalCenter
      anchors.verticalCenterOffset: root.position === "bottom" ? 1 : -1
      spacing: 1

      // AIR (Top)
      Row {
        height: 7
        spacing: 3
        Text {
          text: "AIR"
          font.family: root.fontFamily
          font.pixelSize: 7
          font.bold: true
          color: cavaRoot.airLevel > 0.6 ? root.urgent : root.secondaryColor
          anchors.verticalCenter: parent.verticalCenter
          width: 18
          horizontalAlignment: Text.AlignRight
        }
        Rectangle {
          width: 24
          height: 2
          color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.22)
          anchors.verticalCenter: parent.verticalCenter
          Rectangle {
            anchors.left: parent.left
            height: parent.height
            width: Math.max(1, Math.round(parent.width * cavaRoot.airLevel))
            color: Commons.Color.accent
          }
        }
      }

      // MID (Middle)
      Row {
        height: 7
        spacing: 3
        Text {
          text: "MID"
          font.family: root.fontFamily
          font.pixelSize: 7
          font.bold: true
          color: cavaRoot.midLevel > 0.6 ? root.urgent : root.secondaryColor
          anchors.verticalCenter: parent.verticalCenter
          width: 18
          horizontalAlignment: Text.AlignRight
        }
        Rectangle {
          width: 24
          height: 2
          color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.22)
          anchors.verticalCenter: parent.verticalCenter
          Rectangle {
            anchors.left: parent.left
            height: parent.height
            width: Math.max(1, Math.round(parent.width * cavaRoot.midLevel))
            color: Commons.Color.accent
          }
        }
      }

      // BASS (Bottom)
      Row {
        height: 7
        spacing: 3
        Text {
          text: "BASS"
          font.family: root.fontFamily
          font.pixelSize: 7
          font.bold: true
          color: cavaRoot.bassLevel > 0.6 ? root.urgent : root.secondaryColor
          anchors.verticalCenter: parent.verticalCenter
          width: 18
          horizontalAlignment: Text.AlignRight
        }
        Rectangle {
          width: 24
          height: 2
          color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.22)
          anchors.verticalCenter: parent.verticalCenter
          Rectangle {
            anchors.left: parent.left
            height: parent.height
            width: Math.max(1, Math.round(parent.width * cavaRoot.bassLevel))
            color: Commons.Color.accent
          }
        }
      }
    }

    // Dynamic LED Dot Matrix Visualizer
    Canvas {
      id: waveCanvas
      width: 140
      height: 16
      anchors.verticalCenter: parent.verticalCenter
      renderTarget: Canvas.FramebufferObject

      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var w = width
        var h = height
        var s = cavaRoot.spectrum
        if (!s || s.length < 12) return

        var numCols = 22
        var colStep = (w - 8) / (numCols - 1)

        for (var c = 0; c < numCols; c++) {
          var specIdx = Math.floor(c * (s.length - 1) / (numCols - 1))
          var val = Math.min(100, Math.max(0, s[specIdx]))
          var numDots = val > 0 ? Math.max(1, Math.min(5, Math.ceil((val / 100.0) * 5))) : 0
          var cx = 4 + c * colStep

          for (var d = 0; d < 5; d++) {
            var cy = (h - 3) - d * 2.6
            ctx.beginPath()
            ctx.arc(cx, cy, 1.3, 0, 2 * Math.PI)
            if (d < numDots) {
              if (d === numDots - 1) {
                ctx.fillStyle = Commons.Color.accent ? Commons.Color.accent : "#ff51c5" // Vibrant neon accent peak
              } else {
                ctx.fillStyle = root.secondaryColor // Complimentary accent active LED
              }
            } else {
              ctx.fillStyle = Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.28) // Base glowing LED
            }
            ctx.fill()
          }
        }
      }
    }

    MouseArea {
      id: visualizerMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onEntered: {
        if (typeof root.showTooltip === "function") {
          root.showTooltip(visualizerMouse, "Audio Visualizer (CAVA) · Left: CLIAMP · Right: Equalizer · Scroll: Volume")
        }
      }
      onExited: {
        if (typeof root.hideTooltip === "function") {
          root.hideTooltip(visualizerMouse)
        }
      }
      onClicked: function(mouse) {
        cavaRoot.triggerPress(mouse.button)
      }
      onWheel: function(wheel) {
        if (root.wheelModuleClickTarget(cavaRoot.parent, wheel.angleDelta.y, wheel.x, wheel.y)) {
          wheel.accepted = true
        }
      }
    }
  }
}
}
