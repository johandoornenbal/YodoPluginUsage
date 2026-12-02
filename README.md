# YODO Plugin Usage

A REAPER action that lists the effects seen by your current REAPER installation
and cross-references them against saved projects in a folder. The panel uses
the YODO Audio cream, charcoal, and brass palette.

## Install on your Mac

Requires REAPER 7 on macOS or Linux. Launch REAPER at least once so it creates
its resource folder, then run:

```bash
git clone https://github.com/johandoornenbal/YodoPluginUsage.git
cd YodoPluginUsage
bash scripts/install-mac.sh
```

In REAPER, open **Actions → Show action list → New action → Load ReaScript**.
Load the **YODO Plugin Usage.lua** file printed by the installer, then run
**YODO Plugin Usage** from the Action List. You can assign it to a keyboard
shortcut or toolbar button.

For a portable or custom installation, find the resource folder under
**Options → Show REAPER resource path in explorer/finder**, then pass it to the
installer:

```bash
bash scripts/install-mac.sh --resource-path "/path/to/REAPER"
```

No VST installation, compilation, or additional REAPER extension is needed.

## Scan your projects

1. Open the action and click **Folder…**. Paste the absolute path to the folder
   that contains your REAPER projects. The choice is kept locally.
2. Click **Scan**. The action reads your current **EnumInstalledFX** list and
   scans saved `.rpp` projects in the folder and its subfolders.
3. Use **Referenced**, **Unused**, or **Unresolved** to filter the results.
   **Search…** matches plugin name, format, or identifier. Click a plugin row
   to see its project paths, save dates, and instance counts. Scroll over the
   results or the details pane to see more entries.
4. Click **Export CSV** to write the current filtered results. The CSV includes
   the most recent known project, every matching project, and instance counts.
   Plugins with no project references have one row with empty project fields.

**Referenced** means a saved project entry matched REAPER's current inventory.
**Unused** means the scanned projects contained no matched reference to an
installed entry. **Unresolved** means a project reference could not be matched
with confidence. The plugin may be missing, renamed, or ambiguous. Rescan in
REAPER first if you recently installed or removed plugins, then rescan here.

## What the dates mean

**Last seen in a saved project** uses the modification time of the newest
matching `.rpp` file. It estimates when the project state was last saved.
Copying, restoring, or syncing files can change those timestamps. Bypassed
and offline FX count because the project still references them. The report
can't determine the last time you opened the plugin, edited it, or heard audio
through it.

The scanner reads supported FX declarations in track, input, take, master,
and nested container chains. It reads saved files on disk. Save open projects
before scanning to include recent edits. Backups such as `.rpp-bak`, symbolic
links, and app bundles are skipped. The status reports unreadable projects and
missing timestamps. Projects are only read. The action writes its folder
preference to REAPER's local settings and writes a CSV only when requested.

## Development checks

Run `lua tests/check.lua` or `texlua tests/check.lua` from the repository root.
Tests cover project parsing, identity matching, timestamps, nested traversal,
and CSV output. A live test in REAPER can compare the panel against two saved
projects with a shared effect and one project-specific effect.
