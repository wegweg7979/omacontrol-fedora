// OmaControl as a standalone application.
//
// The plugin build handed its window to Omarchy's shell, which owned the
// open/close state and the IPC target `omarchy-shell omacontrol …` reached.
// Here the process owns both: this config is the app's entry point, the window
// opens on start, and closing it ends the process instead of leaving an
// invisible settings window behind.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

ShellRoot {
  id: app

  IpcHandler {
    target: "omacontrol"

    // A launch while the window is already open brings it forward rather than
    // opening a second one; bin/omacontrol asks first, and this is what it
    // asks.
    function show(): void {
      settings.show()
    }

    function open(): void {
      settings.show()
    }

    function showPage(page: string): void {
      settings.show()
      settings.pageId = page
    }

    // Closing the window is the only sensible meaning of hiding it now: there
    // is nothing behind it to go back to.
    function hide(): void {
      settings.dismiss()
    }

    function close(): void {
      settings.dismiss()
    }

    function toggle(): void {
      if (settings.shown) settings.dismiss()
      else settings.show()
    }

    function quit(): void {
      Qt.quit()
    }

    // One JSON line of what the window is showing, so the app can be checked
    // (and driven) without looking at a screen.
    function status(): string {
      return JSON.stringify({
        running: true,
        window: settings.shown,
        visible: settings.window.visible,
        mapped: settings.window.backingWindowVisible,
        page: settings.pageId,
        loaded: settings.loaded,
        busy: settings.busy,
        changed: settings.changedSettings.length
      })
    }
  }

  SettingsWindow {
    id: settings
    Component.onCompleted: settings.show()
  }
}
