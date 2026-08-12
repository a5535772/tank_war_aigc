class_name ButtonState
extends Resource

## Per-action button state for one tick (ADR-0002).
##
## Populated by InputReader and published inside a PlayerInputFrame. Consumers
## treat it as read-only for the remainder of the tick.

var pressed: bool = false
var just_pressed: bool = false
var just_released: bool = false
