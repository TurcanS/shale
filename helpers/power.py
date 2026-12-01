"""Power: the laptop battery's charge controls."""

# The kernel's charge types Shale offers (Custom and Bypass belong to other tools); the levels charging can stop at.
CHARGE_MODES = ("Standard", "Long_Life", "Fast", "Adaptive", "Trickle")
CHARGE_LIMITS = (60, 70, 80, 90, 100)
