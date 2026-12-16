# Shale

A desktop shell for Hyprland: the bar, panels, lock screen and desktop around your apps, with a helper that does
what the views can't (system services, files, root-only switches).

## Panels

**Panel**:
A view that opens over your apps from the bar, a shortcut or the `shale` command; one is open at a time.
_Avoid_: popup, popover, board

**Detail**:
A view inside a **Panel** that you go into and back out of, like Wi-Fi inside **Control**.
_Avoid_: page, subpage

**Control**:
The **Panel** of quick switches and sliders: Wi-Fi, Bluetooth, sound, brightness, **Focus** and power.
_Avoid_: control center, quick settings

**Find**:
The **Panel** where you type to open an app, switch to a window, run an action or calculate.
_Avoid_: launcher, search, app menu

**Clock and sky**:
The **Panel** with the month, the picked day's events and the weather.
_Avoid_: calendar, almanac

**Player**:
The **Panel** for what is playing: cover, position and playback buttons.
_Avoid_: media, media player

**Session**:
The **Panel** that locks, sleeps, signs out, restarts or powers off the computer.
_Avoid_: power menu, logout menu

**Pin**:
Something you mark to keep in front: a Clipboard entry that clearing or trimming the **History** never takes, or
an app that leads **Find**.
_Avoid_: favourite, saved item, starred

## Pages

**Page**:
One of the numbered desktops you switch between, each holding its own windows.
_Avoid_: workspace, virtual desktop

**Overview**:
The **Panel** showing every **Page** with its windows, to find a window or move it to another Page.
_Avoid_: expose, workspace overview

## Scenes

**Scene**:
A saved way of working: the apps on each **Page** and the computer's settings (**Power mode**, **Do not disturb**,
sound output, wallpaper and look), switched to in one go. Leaving one hides or closes its windows, as it says.
_Avoid_: profile, mode, preset, workspace set

**None**:
The choice of no **Scene**: the plain desktop, which changes no settings.
_Avoid_: default scene, free

**Night light**:
A warm tint over the whole screen for the evening.
_Avoid_: blue light filter, night mode

## Notifications

**Toast**:
A notification shown for a moment in the corner as it arrives.
_Avoid_: popup, banner

**Do not disturb**:
A switch that holds **Toasts** back, all but urgent ones, until you turn it off.
_Avoid_: silent mode, quiet mode

**Focus**:
A timed stretch of 25, 50 or 90 minutes that holds **Toasts** back without touching **Do not disturb**, and ends with
what came in meanwhile.
_Avoid_: focus session, focus mode, pomodoro

## Power

**Power mode**:
How hard the computer works: Power saver, Balanced or Performance, as the power daemon offers them.
_Avoid_: power profile, performance mode

**Max performance**:
The **Power mode** Performance with the firmware's power limits at their highest; Lenovo laptops only, on the charger.
_Avoid_: custom mode, boost

**Charging mode**:
How the laptop battery charges, as its firmware offers it: Standard, **Long life**, Fast, Adaptive or Trickle.
_Avoid_: charge type, charging speed, rapid charge

**Long life**:
The **Charging mode** that stops short of full so the battery wears slower.
_Avoid_: conservation mode, battery saver

**Stop level**:
The charge, in percent, at which charging stops; offered by batteries that let you choose it, apart from any
**Charging mode**.
_Avoid_: charge limit, threshold, end threshold

**Root helper**:
A small part of Shale installed once with your password that changes one thing only root may (a **Charging mode**,
**Max performance**), then starts without asking.
_Avoid_: privileged service, daemon

## Settings

**Setting**:
One choice you make in Settings, with a default Shale comes with and the **Settings section** whose reset puts it
back.
_Avoid_: preference, option, config key

**Private setting**:
A **Setting** that belongs to this computer or to your history (folders, screens, usage); exports leave it out.
_Avoid_: local setting

**Settings section**:
One group of **Settings** in the Settings sidebar, such as Appearance or Bar, with its own reset.
_Avoid_: settings page, tab

## Clipboard

**History**:
What you copied recently, newest first, as the clipboard keeps it; clearing it empties it but keeps each **Pin**.
_Avoid_: clipboard log


## Desktop

**Widget**:
A card on the desktop beneath your windows (Clock, Sky, **Note**, System), shown only once you turn it on.
_Avoid_: desktop widget, desklet

**Note**:
The one running list on the Note **Widget**: short lines, each with a done mark.
_Avoid_: todo, memo
