# Shale

A desktop shell for Hyprland: the bar, panels, lock screen and desktop around your apps, with a helper that does
what the views can't (system services, files, root-only switches).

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
One choice you make in Settings, with a default Shale comes with and the Settings page whose reset puts it back.
_Avoid_: preference, option, config key

**Private setting**:
A **Setting** that belongs to this computer or to your history (folders, screens, usage); exports leave it out.
_Avoid_: local setting

## Clipboard

**History**:
What you copied recently, newest first, as the clipboard keeps it; clearing it empties it.
_Avoid_: clipboard log

**Pin**:
An entry kept apart from the **History**, so clearing or trimming the History never takes it.
_Avoid_: favourite, saved item

## Desktop

**Note**:
The one running list on the desktop's Note card: short lines, each with a done mark.
_Avoid_: todo, memo
