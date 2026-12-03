# Porting OmaControl to Fedora (mutable + bootc/atomic)

Fork: `wegweg7979/omacontrol-fedora`, tracking `twiking/omacontrol` v1.2.0 (MIT).
Target host: `fedora-ostree` (hurunagus-hyprland, omedora 0.3.0-beta.1 / Omarchy 4.5.0).

## 1. What is Arch-shaped today

Audited tokens (`pacman|expac|paru|yay|AUR|/etc/pacman|archlinux|mkinitcpio|reflector|grub`)
across `lib/ bin/ sections/`:

| File | Hits | What it is |
|------|------|------------|
| `lib/packages.sh` | 57 | the whole Packages module is a pacman/expac/checkupdates/yay reader |
| `sections/PackagesSection.qml` | 15 | copy, repo labels ("AUR"), action buttons, drill-in notes |
| `lib/apps.sh` | 7 | `pacman -Qo` / `-Qoq` ownership, `pacman -Rns` uninstall |
| `lib/about.sh` | 3 | `/var/log/pacman.log` for OS age + last update, `.Packages.pacman` |
| `sections/AppsSection.qml` | 2 | copy ("pacman asks again in the terminal") |
| `sections/AboutSection.qml` | 2 | `packages + " (pacman)"`, "first line pacman ever wrote" |
| `lib/disk.sh` | 2 | `/var/cache/pacman/pkg` as the cache row |
| `sections/OverviewSection.qml` | 1 | "Waiting in the repositories and the AUR." |
| `bin/omacontrol` | 1 | comment |

Everything else (Hyprland, shell.json, themes, wifi, bluetooth, audio, power,
processes, security, hosts, usage, news, plugins, menu, tmux, nvim) is
distro-neutral and needs no change.

## 2. Architecture rule: a sibling, not a rewrite

omedora already solves distro routing by dispatching `omarchy-*` to
`bin/fedora/` and `bin/omarchy-ostree/` siblings. The port follows the same
shape so upstream keeps merging cleanly:

- `lib/distro.sh` — new. `omacontrol_distro()` → `arch | fedora | fedora-ostree`
  (asks `omarchy-distro`, falls back to `/run/ostree-booted`). Also
  `omacontrol_image_mode()` and `omacontrol_has pacman|rpm|flatpak|mise`.
- `lib/packages.sh` — keeps its dispatcher, cache/pending logic and JSON
  contract; each reader becomes `if image_mode; then …fedora…; else …arch…; fi`.
- `lib/packages-fedora.sh` — new. rpm / flatpak / mise / deployment readers.
- The `state` JSON keeps every existing field name; Fedora only **adds**
  (`mode`, `imageVersion`, `stagedReboot`, `unusedRuntimes`), so no QML field
  has to be re-learned.

## 3. The pages, item by item

### 3.1 `lib/packages.sh` — every function and its fate

| # | Function | Today (Arch) | On `fedora-ostree` |
|---|----------|--------------|--------------------|
| 1 | `packages_inventory` | expac count/size + `pacman -Qqdt` orphans + vmlinuz owners + "which package is Omarchy" | **adapt** — count+size from one `rpm -qa --qf '%{SIZE}'`; orphans dropped (nothing is orphaned in an image); kernels via `rpm -qf /usr/lib/modules/*/vmlinuz` → `kernel-core`; `omarchyPackage` → `omedora-settings` |
| 2 | `packages_rows` | `expac -Q '%m\t%w\t%n\t%v'` | **adapt** — `rpm -qa --qf '%{SIZE}\t%{NAME}\t%{VERSION}-%{RELEASE}\t%{VENDOR}'` (0.4 s for 2 170 rpms) |
| 3 | `packages_all` | rows + `-Qqm` foreign + sync repo, joined in awk | **adapt** — rpm rows + **flatpak** rows (`flatpak list --columns=application,name,version,origin,size`, 79 apps) + **mise** tools (31); `foreign` = "not Fedora/Copr/ublue" (vendor column) or non-rpm tier |
| 4 | `packages_sync_repos` | `expac -S` | **drop** — there is no sync database; the source *is* `%{VENDOR}` ("Fedora Project", "negativo17.org", "Fedora Copr - user wegweg7979", "ublue-os") |
| 5 | `packages_kernels` | `pacman -Qqo` on vmlinuz | **adapt** — `rpm -qf`, same list |
| 6 | `pacman_names` | generic `pacman` wrapper | **rename** `rpm_names`, `rpm -qa` |
| 7 | `packages_pending_cached` | reads the cache file | **keep** |
| 8 | `packages_stale` | age test | **keep** |
| 9 | `packages_fetch` | refresh if owed | **keep** |
| 10 | `packages_refresh` | `checkupdates` + `yay -Qua` + expac sizes | **adapt** — merge four sources: `omarchy-update-available` state (image newer, distro-agnostic), `rpm-ostree status --json` staged deployment, `flatpak remote-ls --updates`, `dnf check-upgrade` *only if* layered rpms exist |
| 11 | `packages_sizes` | expac sync download size | **drop** — no download size for an image layer or a flatpak bump; `bytes: null` |
| 12 | `packages_aur_pending` | `yay -Qua` | **drop** — no AUR on Fedora |
| 13 | `packages_housekeeping` | pacman cache + pacnew | **adapt** — `/var/cache/libdnf5` (414 M here) + `/var/lib/flatpak` (22 G) + `/var/lib/containers`; `*.rpmnew`/`*.rpmsave` instead of `*.pacnew` |
| 14 | `packages_pacnew` | `find /etc -name '*.pacnew'` | **adapt** — same find, `.rpmnew`/`.rpmsave` (rpmconf is not installed here) |
| 15 | `packages_history` | parses `/var/log/pacman.log` transactions | **adapt** — `rpm-ostree status --json` deployments (each image upgrade, its version and time) + `flatpak history` (install / deploy update) |
| 16 | `packages_last_update` | last `[ALPM] upgraded` stamp | **adapt** — newest deployment timestamp, or newest flatpak deploy if later |
| 17 | `packages_state` | assembles the JSON | **keep**, add `mode`, `imageVersion`, `stagedReboot`, `unusedRuntimes` |
| 18 | `packages_info` | `expac -Qi` row | **adapt** — `rpm -q --qf` (size, licence, vendor, url, install time, summary) + `rpm -q --whatrequires` (13 ms) + `flatpak info` for flatpak ids |
| 19 | `packages_cmd` | subcommands | **adapt** — `update` keeps `omarchy-update` (already distro-aware); `clean` → flatpak unused + `dnf clean`; `orphans` → unused runtimes (or drop the button); `pacnew` kept; `remove` → refuse for image rpms with omedora's own message + copy name, `flatpak uninstall` in a terminal for apps; `pick` keeps `omarchy-pkg-remove` (already prints "not available on an immutable image"); `site` → `%{URL}` / flathub page; `log` → `/var/log/dnf5.log` |

### 3.2 `sections/PackagesSection.qml` (607 lines)

- Sidebar chips `["Arch", "Omarchy", "AUR"]` → `["Fedora", "COPR", "flathub", "mise"]` (source, not distro).
- "reason" columns `explicit`/`dependency` → **tier** tags: `image`, `layered`, `flatpak`, `mise`.
- "AUR" repo label → the vendor string / `flathub` / `mise`.
- Header line gains the image identity: `hurunagus-hyprland:latest.20261202-fd58572`.
- New banner when `stagedReboot`: "An image is staged — reboot to apply" (rpm-ostree has one on this box right now while `omarchy-update-available` says "up to date"; both signals are needed).
- Buttons: `Prune cache` → `Clean caches`; `Review orphans` → `Unused runtimes` (or hidden); `Pacnew` → `Config changes (.rpmnew)`; `Remove` on an image package becomes `Why is it here?` + `Copy for the bake set`.
- Drill-in keeps its shape; "Other packages need this one" note is replaced by "Part of the image — remove it from fedora.toml / Containerfile and rebase".

### 3.3 `lib/apps.sh` + `sections/AppsSection.qml`

- `app_owner` / `apps_owners`: `pacman -Qoq` → `rpm -qf`; a flatpak-owned desktop file is matched by app id instead.
- Version column comes from the rpm record (`1.28.0-1.fc45` → `1.28.0`).
- `remove`: image rpm → terminal message (same wording as `omarchy-pkg-remove` on ostree); flatpak → `flatpak uninstall <id>`; webapp/tui → unchanged (`omarchy-webapp-remove`).
- Copy: "pacman asks again in the terminal" → "rpm-ostree will not remove what the image brought".

### 3.4 `lib/about.sh` + `sections/AboutSection.qml`

- `.Packages.all // .Packages.pacman` — fastfetch on Fedora reports `{all: 2280, rpm: 2151, flatpakSystem: 129}`; `pacman` is simply absent, so the current expression is `null`.
- `(pacman)` label → `(rpm + flatpak)`.
- `about_os_age` — `pacman.log` first line → oldest deployment timestamp (this box: 2026-11-03).
- `lastUpdate` — newest deployment timestamp; label "when an image was last deployed".

### 3.5 `lib/disk.sh`

- The cache row `/var/cache/pacman/pkg` → `/var/cache/libdnf5` plus `/var/lib/flatpak` and `/var/lib/containers` (flatpak is 22 G here — the honest biggest item).

### 3.6 `sections/OverviewSection.qml`

- "Waiting in the repositories and the AUR." → "Waiting in the image and Flathub."

### 3.7 Manifest

- `id` → `huru.omacontrol`, `name` stays `OmaControl`, `author`/`homepage` upstream + a `Fedora port` line, `version` 1.2.0-fedora.1.

## 4. Testing

1. `bash -n` every lib, `shellcheck` on the new module, `qmllint` on touched QML.
2. Run the reader directly under the compositor env:
   `bin/omacontrol packages state | jq`, `… list | jq 'length'`, `… info kernel-core`,
   `… refresh`, `… stale` — expect 2 170 rpm + 79 flatpak + 31 mise rows.
3. Install as `~/.config/omarchy/plugins/huru.omacontrol`, `omarchy-shell shell rescanPlugins`, then the bar gear → Packages page.
4. Compare every count against `rpm -qa | wc -l` and `flatpak list --app | wc -l` in a script (no eyeballing).

## 5. Non-goals

- No runtime rpm installation, ever — the page explains the bake instead.
- No `rpm-ostree install` / layering UI.
- The Arch code paths stay in tree and stay working (mutable Fedora keeps `dnf`).
