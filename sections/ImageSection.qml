pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import "../ui" as Ui

// The image this machine runs, the rebase a newer one needs, and the config
// payload a replay puts back into $HOME.
//
// Every answer here is the image's own tool answering — `hurubase --check` for
// the rebase plan, `omarchy-hurunagus-configs --plan` for the replay — and this
// page only lays them out. It changes nothing: a rebase is a reboot and a
// replay rewrites files the reader may have edited, so both stay where they
// already are, in the menu and in the terminal where their prompts can ask.
Ui.SectionBody {
  id: root
  property var app: null

  // Lists are capped: a machine whose $HOME has never been seeded drifts on the
  // whole payload, and a repeater of eighty rows that rebuilds every ten
  // seconds is jank plus eighty keyboard stops for a list nobody reads to the
  // end. The count above says how many there are.
  readonly property int changeCap: 25
  readonly property int offerCap: 12

  readonly property var image: app.image
  readonly property var plan: app.imagePlan

  readonly property var deployment: image.deployment !== undefined ? image.deployment : ({})
  readonly property var replay: image.replay !== undefined ? image.replay : ({})
  readonly property var flatpakState: image.flatpaks !== undefined ? image.flatpaks : ({})
  readonly property var rebaseState: image.rebase !== undefined ? image.rebase : ({})

  readonly property var changed: replay.changes !== undefined ? replay.changes : []
  readonly property int changedCount: changed.length
  readonly property var changedShown: changed.slice(0, changeCap)
  readonly property int changedMore: Math.max(0, changedCount - changeCap)
  readonly property var pluginsOff: replay.pluginsOff !== undefined ? replay.pluginsOff : []
  readonly property var offers: flatpakState.offered !== undefined ? flatpakState.offered : []
  readonly property var offersShown: offers.slice(0, offerCap)
  readonly property int offersMore: Math.max(0, offers.length - offerCap)
  readonly property int refusedEntries: Number(replay.refused || 0)
  readonly property bool replayIncomplete: replay.available === true && replay.complete === false
  readonly property string ref: image.ref !== undefined ? String(image.ref) : ""

  readonly property var planSections: plan.sections !== undefined ? plan.sections : []
  readonly property int refusals: Number(plan.refusals || 0)
  readonly property int warnings: Number(plan.warnings || 0)
  readonly property bool planChecked: plan.available === true
  readonly property bool planSkipped: plan.skipped !== undefined && String(plan.skipped) !== ""
  readonly property bool planIncomplete: planChecked && !planSkipped && plan.completed === false
  readonly property string planError: plan.error !== undefined ? String(plan.error) : ""

  readonly property bool staged: deployment.staged === true
  readonly property bool replayDue: changedCount > 0
  readonly property bool rebaseRecorded: rebaseState.recorded === true
  readonly property bool rebaseKnown: rebaseRecorded && root.known(rebaseState.step)

  // The plan as one list of rows, each carrying the heading it introduces. The
  // sections are hurubase's own — Plan, Running system, Target, Warnings — and
  // keeping their order and their words is the point of quoting it at all.
  readonly property var planRows: {
    let out = []
    for (let s = 0; s < planSections.length; s++) {
      let section = planSections[s]
      let items = section.items !== undefined ? section.items : []
      for (let i = 0; i < items.length; i++)
        out.push({ heading: i === 0 ? String(section.title || "") : "",
                   kind: String(items[i].kind || "note"),
                   text: String(items[i].text || "") })
    }
    return out
  }

  function known(v) { return v !== null && v !== undefined && v !== "" }

  // Most of the plan's lines are "label   value" — two or more spaces apart,
  // the way the tool prints its own lists. Anything else is prose, and goes
  // where it can wrap.
  function pairsOn(text) { return String(text).match(/^(\S.*?)\s{2,}(\S.*)$/) !== null }
  function labelOf(text) {
    let m = String(text).match(/^(\S.*?)\s{2,}(\S.*)$/)
    return m ? m[1] : ""
  }
  function valueOf(text) {
    let m = String(text).match(/^(\S.*?)\s{2,}(\S.*)$/)
    return m ? m[2] : String(text)
  }

  // Both readings once when the page opens, then only the cheap one on the
  // timer: the preflight asks the registry for the target's digest, and nothing
  // in this window waits on the network every ten seconds.
  Component.onCompleted: {
    app.pollImage()
    app.pollImagePlan()
  }

  Timer {
    interval: 10000
    running: root.app.shown
    repeat: true
    onTriggered: root.app.pollImage()
  }

  // ------------------------------------------------------------------ banner
  //
  // The order that matters: a rebase under way, a new image staged, configs
  // drifted from the one running. One box, because each is a fact about the
  // whole machine rather than a line of it.
  Ui.CalloutCard {
    visible: !searchHidden && root.rebaseRecorded
    glyph: "\uf021"
    label: root.rebaseKnown
      ? "A rebase to " + (root.known(root.rebaseState.target) ? String(root.rebaseState.target) : "another image") + " is half done"
      : "A rebase is under way"
    // hurubase keeps its record root-only, so the step and the address are only
    // there when the file happens to be readable. Not knowing which step is no
    // reason to say nothing: the preflight is skipped while it is there.
    detail: root.rebaseKnown
      ? "Step " + root.rebaseState.step + " was started"
        + (root.known(root.rebaseState.started) ? " " + root.rebaseState.started : "")
        + ". Reboot, then run the same rebase again: hurubase completes it and walks the fixes."
      : "hurubase recorded one in /var/lib/hurubase/state. Reboot, then run the same rebase again: it completes and walks the fixes. The plan below is not asked until it is finished."
  }

  Ui.CalloutCard {
    visible: !searchHidden && !root.rebaseRecorded && root.staged
    glyph: "\uf0a9"
    label: "A new image is staged"
    detail: (root.known(root.deployment.stagedVersion) ? String(root.deployment.stagedVersion) : "It")
      + " boots on the next restart, and the config payload it carries is replayed after that."
  }

  Ui.CalloutCard {
    visible: !searchHidden && !root.rebaseRecorded && !root.staged && root.replayDue
    glyph: "\uf0c5"
    label: root.changedCount + (root.changedCount === 1 ? " config file drifts" : " config files drift") + " from the image"
    detail: "A replay copies each one beside itself and writes the image's copy. They are listed under Files a replay would change."
  }

  // ------------------------------------------------------------- this image
  Ui.SettingGroup {
    title: "This image"
    framed: true
    rowSpacing: Style.space(10)

    Ui.SpecRow {
      label: "Version"
      value: root.known(root.deployment.version) ? String(root.deployment.version) : ""
    }

    Ui.Divider {}

    Ui.SpecRow {
      label: "Image"
      value: root.known(root.deployment.ref) ? String(root.deployment.ref) : root.ref
    }

    Ui.Divider { visible: !searchHidden && Number(root.deployment.at || 0) > 0 }

    Ui.SpecRow {
      visible: !searchHidden && Number(root.deployment.at || 0) > 0
      label: "Installed"
      value: root.app.formatWhen(root.deployment.at)
    }

    // Where hurubase records the rebase it started — its own file, so the page
    // knows one is under way rather than inferring it from the deployments.
    Ui.Divider { visible: !searchHidden && root.rebaseKnown }

    Ui.SpecRow {
      visible: !searchHidden && root.rebaseKnown
      label: "Rebase"
      value: "step " + root.rebaseState.step
        + (root.known(root.rebaseState.started) ? " · " + root.rebaseState.started : "")
    }
  }

  // ------------------------------------------------------------- update plan
  Ui.SettingGroup {
    title: "Update plan"
    note: root.planChecked && !root.planSkipped && root.known(root.plan.ref)
      ? "hurubase's preflight for " + root.plan.ref + ". Nothing here runs it."
      : "The preflight a rebase runs, in hurubase's own words."
    framed: true
    rowSpacing: Style.space(10)

    Ui.ReadingRow {
      label: "Preflight"
      description: !root.planChecked
        ? "hurubase is not on this machine yet. The menu's Rebase row fetches it, and this page reads it from there."
        : root.planNote()

      // Offered whatever the last answer was: a machine that had no hurubase
      // when the page opened can have one a minute later, and nothing else on
      // the page would ask again.
      Ui.Chip {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: "Check again"
        onClicked: root.app.pollImagePlan()
      }
    }

    // A run that did not finish is not a verdict. A timeout or a usage error
    // prints no plan lines at all, which would otherwise read as a clean
    // preflight with zero refusals and zero warnings.
    Ui.NoticeRow {
      width: parent.width
      visible: !searchHidden && root.planIncomplete
      glyph: "\uf071"
      urgent: true
      label: "The preflight did not finish (exit " + root.plan.exit + ")"
      description: "Nothing below it is a verdict on this rebase."
    }

    // Counted beside the plan rather than described: a refusal is exactly why
    // hurubase's own Apply is off, so it is the number to see first.
    Ui.Divider { visible: !searchHidden && root.planChecked && !root.planSkipped }

    Ui.ReadingRow {
      visible: !searchHidden && root.planChecked && !root.planSkipped
      label: "Refusals"
      value: String(root.refusals)
    }

    Ui.Divider { visible: !searchHidden && root.planChecked && !root.planSkipped }

    Ui.ReadingRow {
      visible: !searchHidden && root.planChecked && !root.planSkipped
      label: "Warnings"
      value: String(root.warnings)
    }
  }

  function planNote() {
    if (root.planSkipped) return "Not asked: a rebase is recorded. hurubase --check is not read-only while one is — it continues it — so the plan waits until that rebase is finished."
    return root.planError
  }

  // The plan itself, under hurubase's own headings.
  Ui.SettingGroup {
    id: planRowsGroup
    visible: !planRowsGroup.searchEmpty && root.planRows.length > 0
    title: "What hurubase says"
    framed: false
    rowSpacing: Style.space(8)

    Repeater {
      model: root.planRows

      delegate: Column {
        id: planRow
        required property var modelData
        readonly property string heading: modelData.heading !== undefined ? String(modelData.heading) : ""
        readonly property string kind: modelData.kind !== undefined ? String(modelData.kind) : "note"
        readonly property string text: modelData.text !== undefined ? String(modelData.text) : ""
        readonly property bool problem: kind === "warning" || kind === "error"
        readonly property bool paired: root.pairsOn(text)

        width: parent.width

        Text {
          // A plain Text has no search binding of its own to compose with, so
          // it asks the window. Headings go entirely while a term is in play:
          // the rows under them are what the search is about, and a heading
          // over two surviving rows of twelve says nothing true.
          visible: planRow.heading !== "" && root.app.searching !== true
          width: parent.width
          text: planRow.heading.toUpperCase()
          color: Ui.Palette.muted
          font.family: Ui.Palette.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 1
        }

        Ui.NoticeRow {
          width: parent.width
          visible: !searchHidden && planRow.problem
          glyph: planRow.kind === "error" ? "\uf06a" : "\uf071"
          urgent: planRow.kind === "error"
          label: planRow.text
        }

        Ui.ReadingRow {
          width: parent.width
          visible: !searchHidden && !planRow.problem
          label: planRow.paired ? root.labelOf(planRow.text) : ""
          description: planRow.paired ? "" : planRow.text
          value: planRow.paired ? root.valueOf(planRow.text) : ""
        }
      }
    }
  }

  // --------------------------------------------------------- config payload
  Ui.SettingGroup {
    title: "Config payload"
    note: root.image.payload !== undefined && root.known(root.image.payload)
      ? "Compared against " + root.image.payload + "." : ""
    framed: true
    rowSpacing: Style.space(10)

    Ui.ReadingRow {
      label: "Files in the payload"
      value: String(Number(root.replay.files || 0))
    }

    Ui.Divider {}

    Ui.ReadingRow {
      label: "Unchanged"
      value: String(Number(root.replay.identical || 0))
    }

    Ui.Divider {}

    Ui.ReadingRow {
      label: "Would be created"
      value: String(Number(root.replay.create || 0))
    }

    Ui.Divider {}

    Ui.ReadingRow {
      label: "Would be backed up"
      value: String(Number(root.replay.backup || 0))
    }

    // A plan that stopped early is a prefix, and a prefix of a payload plan is
    // not a small one: the tool's own summary line is what says it finished.
    Ui.NoticeRow {
      width: parent.width
      visible: !searchHidden && root.replayIncomplete
      glyph: "\uf071"
      urgent: true
      label: "The payload plan did not finish"
      description: "The counts above are what was read before it stopped."
    }

    // The payload entries a replay would refuse to touch. The tool says so on
    // its own error stream, which the reader does not carry — so it is counted
    // separately rather than letting the totals above quietly understate.
    Ui.Divider { visible: !searchHidden && root.refusedEntries > 0 }

    Ui.ReadingRow {
      visible: !searchHidden && root.refusedEntries > 0
      label: "Refused"
      description: "A replay would leave these alone; the tool says why when it runs."
      value: String(root.refusedEntries)
    }
  }

  Ui.SettingGroup {
    id: changedGroup
    visible: !changedGroup.searchEmpty && root.changedCount > 0
    title: "Files a replay would change"
    note: "Each is copied to <name>.pre-hurunagus-<timestamp> before the image's version is written."
    framed: true
    rowSpacing: Style.space(10)

    Repeater {
      model: root.changedShown

      delegate: Column {
        id: changedRow
        required property var modelData
        required property int index
        readonly property string path: String(modelData.path || "")
        readonly property string action: String(modelData.action || "")

        width: parent.width

        Ui.ReadingRow {
          width: parent.width
          label: changedRow.path
          value: changedRow.action === "create" ? "create" : "back up"
        }

        Ui.Divider { visible: !searchHidden && changedRow.index < root.changedShown.length - 1 }
      }
    }

    Ui.ReadingRow {
      visible: !searchHidden && root.changedMore > 0
      label: "…"
      value: root.changedMore + (root.changedMore === 1 ? " more file" : " more files")
    }
  }

  // The replay writes shell.json whole, and "enabled" is a reference in that
  // file — so a plugin of the reader's the image's copy does not name loses its
  // slot, and the row carries the command that puts it back.
  Ui.SettingGroup {
    id: pluginsGroup
    visible: !pluginsGroup.searchEmpty && root.pluginsOff.length > 0
    title: "Plugins a replay would switch off"
    framed: true
    rowSpacing: Style.space(10)

    Repeater {
      model: root.pluginsOff

      delegate: Column {
        id: pluginRow
        required property var modelData
        required property int index
        readonly property string pluginId: String(modelData)

        width: parent.width

        Ui.ReadingRow {
          width: parent.width
          label: pluginRow.pluginId
          description: "Bring it back with omarchy plugin enable " + pluginRow.pluginId
        }

        Ui.Divider { visible: !searchHidden && pluginRow.index < root.pluginsOff.length - 1 }
      }
    }
  }

  // -------------------------------------------------------------- flatpaks
  Ui.SettingGroup {
    id: flatpaksGroup
    visible: !flatpaksGroup.searchEmpty && root.offers.length > 0
    title: "Flatpaks the image suggests"
    note: "From the image's own list; nothing is installed from here."
    framed: true
    rowSpacing: Style.space(10)

    Repeater {
      model: root.offersShown

      delegate: Column {
        id: offerRow
        required property var modelData
        required property int index
        readonly property string appId: String(modelData.id || "")
        readonly property string summary: modelData.summary !== undefined ? String(modelData.summary) : ""

        width: parent.width

        Ui.ReadingRow {
          width: parent.width
          label: offerRow.appId
          description: offerRow.summary
          value: "not installed"
        }

        Ui.Divider { visible: !searchHidden && offerRow.index < root.offersShown.length - 1 }
      }
    }

    Ui.ReadingRow {
      visible: !searchHidden && root.offersMore > 0
      label: "…"
      value: root.offersMore + (root.offersMore === 1 ? " more flatpak" : " more flatpaks")
    }
  }
}
