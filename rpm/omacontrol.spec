# omacontrol.spec — one window for every Omarchy and Hyprland setting.
#
# omacontrol (https://github.com/wegweg7979/omacontrol-fedora, MIT) is a fork of
# the Omarchy plugin of the same name, run as a standalone Quickshell
# application instead of a bar widget inside omarchy-shell. There is nothing to
# compile: the package installs the QML, the shell helpers and a launcher, and
# Quickshell renders the window.
#
# The window draws itself with the running Omarchy shell's UI kit (qs.Ui and
# qs.Commons), which Quickshell resolves against the config root. /usr is
# read-only at runtime, so the two module links are created here, at install
# time, pointing at the shell omedora ships.

%global debug_package %{nil}

Name:           omacontrol
Version:        2.1.0
Release:        1%{?dist}
Summary:        One window for every Omarchy and Hyprland setting

License:        MIT
URL:            https://github.com/wegweg7979/omacontrol-fedora

# GitHub's tag archive unpacks to omacontrol-fedora-<version>/ — the repository
# name, not the package name, which is why the prefix below is spelled out.
# bin/spec-sources fetches it and rewrites omacontrol.spec.sources with its
# sha256 — a step of its own, because the hash cannot exist before the tag does.
Source0:        %{url}/archive/refs/tags/v%{version}/omacontrol-fedora-%{version}.tar.gz

# Pure QML and shell scripts.
BuildArch:      noarch

BuildRequires:  desktop-file-utils

# The window is a Quickshell config, not a Qt binary.
Requires:       quickshell
# qs.Ui and qs.Commons come from the shell the desktop ships (symlinked below);
# without omedora the app has no UI kit to draw with.
Requires:       omedora
# hyprctl is what most of the pages set and read.
Requires:       hyprland-no-session
Requires:       jq
Requires:       bash
Requires:       coreutils
Requires:       util-linux
Requires:       iproute
Requires:       curl
Requires:       git
Requires:       NetworkManager
Requires:       bluez
Requires:       upower
Requires:       wireplumber

%description
OmaControl puts every Omarchy setting in one window — Hyprland options,
keybindings, themes, the bar, displays, input, idle — beside the live state of
the machine: audio, network, bluetooth, power, disks, processes and packages.

It is a fork of the Omarchy plugin twiking/omacontrol: the pages, the shell
modules behind them and the store that lets every change be undone are the
plugin's work; what changed is that the window belongs to the app. It is
launched like any other application, Hyprland tiles it, and closing it exits the
process.

%prep
%autosetup -n omacontrol-fedora-%{version}

%build
# Nothing to compile.

%install
appdir=%{buildroot}%{_datadir}/%{name}
install -d "$appdir/bin" "$appdir/lib" "$appdir/sections" "$appdir/ui"

install -m 0644 shell.qml SettingsWindow.qml app.json icon.png \
  omacontrol.desktop "$appdir"/
install -m 0644 lib/*.sh "$appdir/lib/"
install -m 0644 sections/*.qml "$appdir/sections/"
install -m 0644 ui/* "$appdir/ui/"

install -m 0755 bin/omacontrol bin/omacontrol-cli bin/omacontrol-migrate \
  "$appdir/bin/"

# Read-only /usr: the qs.* module links are baked in here rather than made at
# launch time.
ln -s ../omarchy/shell/Ui "$appdir/Ui"
ln -s ../omarchy/shell/Commons "$appdir/Commons"

# The launcher resolves its own directory, so the command is a one-line door to
# the installed tree.
install -d %{buildroot}%{_bindir}
cat > %{buildroot}%{_bindir}/omacontrol <<'EOF'
#!/bin/sh
exec /usr/share/omacontrol/bin/omacontrol "$@"
EOF
chmod 0755 %{buildroot}%{_bindir}/omacontrol

install -D -m 0644 icon.png \
  %{buildroot}%{_datadir}/icons/hicolor/256x256/apps/omacontrol.png
install -D -m 0644 omacontrol.desktop \
  %{buildroot}%{_datadir}/applications/omacontrol.desktop

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/omacontrol.desktop
# The helpers are shell programs; a syntax error ships as a broken window rather
# than a failed build, so check them here.
for helper in %{buildroot}%{_datadir}/%{name}/bin/omacontrol \
    %{buildroot}%{_datadir}/%{name}/bin/omacontrol-cli \
    %{buildroot}%{_datadir}/%{name}/bin/omacontrol-migrate \
    %{buildroot}%{_datadir}/%{name}/lib/*.sh \
    %{buildroot}%{_bindir}/omacontrol; do
  bash -n "$helper"
done
test -f %{buildroot}%{_datadir}/%{name}/shell.qml
test -f %{buildroot}%{_datadir}/%{name}/SettingsWindow.qml
test -f %{buildroot}%{_datadir}/%{name}/app.json
test -L %{buildroot}%{_datadir}/%{name}/Ui
test -L %{buildroot}%{_datadir}/%{name}/Commons

%files
%license LICENSE
%doc README.md
%{_bindir}/omacontrol
%{_datadir}/%{name}
%{_datadir}/icons/hicolor/256x256/apps/omacontrol.png
%{_datadir}/applications/omacontrol.desktop

%changelog
* Fri Dec 25 2026 wegweg7979 <diode-crumble-0h@icloud.com> - 2.1.0-1
- New Image page: the deployment the machine booted from, the rebase plan, the
  payload, the two runs in a terminal, and the login notice behind them.
- Fixes: keep the pristine backup when the filesystem has no hard links;
  pipefail-guarded reads; lint-qml and migrate fail loudly (and migrate uses
  the jq wrapper); prefixed-key naming derived after the key is set.
- The About release-channel picker is gated to Arch; Fedora shows the image
  instead.

* Tue Dec 22 2026 wegweg7979 <diode-crumble-0h@icloud.com> - 2.0.1-1
- The window opens on About; the Overview page is gone, taking its poller, the
  news fetch and the attention and migration offers with it.
- The overview and news modules go with the page they served: two subcommands
  fewer in the CLI and no outbound request in the window.
- The window's own Settings page is dropped; settings live where they always
  did.
* Fri Dec 04 2026 wegweg7979 <diode-crumble-0h@icloud.com> - 2.0.0-1
- First release as an app: the window is its own Quickshell process with its own
  IPC target instead of a plugin Omarchy's shell hosts. Closing it quits,
  relaunching raises the running window, and Hyprland tiles it like any other
  app. The bar gear and its badge went with the plugin.
