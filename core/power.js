.pragma library
// Power modes and charging modes, as Control and Settings name them. The helper reports ids (power-profiles-daemon's
// profiles, the kernel's charge types); these are the words for them.

const modes = {
    "power-saver": {name: "Power saver", short: "Saver", note: "Longest battery life, quiet fans", glyph: "leaf"},
    "balanced": {name: "Balanced", short: "Balanced", note: "Fast when needed, efficient at idle", glyph: "gauge"},
    "performance": {name: "Performance", short: "Performance", note: "Full CPU and GPU power", glyph: "bolt"}
};

// A power mode's name: short fits a segmented control.
function modeName(id, short) {
    const mode = modes[id];
    return mode ? (short ? mode.short : mode.name) : id || "";
}

function modeNote(id) {
    return modes[id] ? modes[id].note : "System power profile";
}

function modeGlyph(id) {
    return modes[id] ? modes[id].glyph : "gauge";
}

const charging = {
    "Standard": {name: "Standard", note: "Charges to full at the usual speed"},
    "Long_Life": {name: "Long life", note: "Stops short of full so the battery wears slower; for a laptop that's mostly plugged in"},
    "Fast": {name: "Fast", note: "Charges to full sooner; the battery runs warmer"},
    "Adaptive": {name: "Adaptive", note: "The firmware learns when you usually unplug and charges to full by then"},
    "Trickle": {name: "Trickle", note: "Charges slowly, for a laptop that stays plugged in"}
};

function chargingName(id) {
    return charging[id] ? charging[id].name : id;
}

// What the charging mode in use does; a type Shale doesn't offer (Dell's Custom) means the stop level decides.
function chargingNote(id) {
    return charging[id] ? charging[id].note : "Your charging limit is in use";
}
