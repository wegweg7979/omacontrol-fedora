import QtQuick
import "../ui" as Ui

// Injected by the window when the page is loaded: the state every
// row reads, and the calls every control makes.
//
// OmaControl is an application now rather than a bar widget, so this page is
// about the app itself: which version is running, where it runs from, and how
// it is kept up to date. The gear's own switches went with the gear — there is
// no bar entry left to hold them.
Ui.SectionBody {
  id: page
  property var app: null

  // Where the app's own tree is. Every call the window makes runs a script
  // from beside it, so the helper's path is what answers where the app lives.
  readonly property string sourceDir: {
    if (app === null || app.helperPath === undefined) return ""
    return String(app.helperPath).replace(/\/bin\/omacontrol-cli$/, "")
  }

  // Behind by a count, or by one of the two failures a fetch can have. An
  // installed copy has no history to compare against and says so rather than
  // claiming to be up to date.
  readonly property string updateState: {
    var behind = app !== null && app.selfBehind !== undefined ? Number(app.selfBehind) : 0
    if (behind > 0) return behind === 1 ? "1 commit behind" : behind + " commits behind"
    if (behind === -2) return "Could not reach the remote"
    if (behind === -3) return "The remote needs a sign-in"
    return app !== null && app.selfVersion !== "" ? "Up to date" : "Not a checkout"
  }

  readonly property bool updateAvailable: app !== null && app.selfBehind > 0

  Ui.SettingGroup {
    title: "Application"
    framed: true

    Ui.FactGrid {
      columns: 4
      layout: [
        { key: "version", label: "Version" },
        { key: "state", label: "Updates" },
        { key: "started", label: "Opened from", span: 2 },
        { rule: true },
        { key: "source", label: "Installed at", span: 4 }
      ]
      values: ({
        "version": page.app.selfVersion !== "" ? page.app.selfVersion : "—",
        "state": page.updateState,
        "started": "The launcher, a keybinding of your own, or `omacontrol`",
        "source": page.sourceDir !== "" ? page.sourceDir : "—"
      })
    }
  }

  Ui.SettingGroup {
    visible: !searchEmpty
    title: "Updates"

    Ui.ActionRow {
      visible: !searchHidden
      label: "Update OmaControl"
      description: page.updateAvailable
        ? "Pull the checkout this window is running from. Quickshell reloads it when the files change."
        : "A copy installed from the image is updated with the image; a checkout pulls here."
      buttonText: "Update"
      actionEnabled: page.updateAvailable
      onTriggered: page.app.run(["plugin", "self-update"])
    }
  }
}
