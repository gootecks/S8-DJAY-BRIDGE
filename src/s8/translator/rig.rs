//! Native rig mode: Browse turns and presses go to the app, not to MIDI.

use super::lookup;
use crate::s8::rig_events::{RigEvent, RigSide};

#[derive(Default)]
pub(super) struct Rig {
    enabled: bool,
    /// Sides whose Browse press went down after the resting report.
    pressed: [bool; 2],
    events: Vec<RigEvent>,
}

impl Rig {
    pub(super) fn enable(&mut self, decks: [u8; 2]) {
        self.enabled = true;
        for (side, deck) in decks.into_iter().enumerate() {
            self.deck(side, deck);
        }
    }

    pub(super) fn deck(&mut self, side: usize, deck: u8) {
        if self.enabled {
            self.events.push(RigEvent::Deck {
                side: RigSide::from_index(side),
                deck,
            });
        }
    }

    /// True when the Browse press is the app's: no MIDI, with or without Shift.
    /// The release of a press seen at rest, or of a repeated down, is swallowed.
    pub(super) fn button(&mut self, name: &str, pressed: bool, resting: bool) -> bool {
        if !self.enabled {
            return false;
        }
        let Some((side, "browse_encoder_press")) = lookup::side(name) else {
            return false;
        };
        if pressed == self.pressed[side] || (resting && pressed) {
            return true;
        }
        self.pressed[side] = pressed;
        self.events.push(RigEvent::Press {
            side: RigSide::from_index(side),
            down: pressed,
        });
        true
    }

    /// True when the Browse turn is the app's; the resting report and zero turns are dropped.
    pub(super) fn encoder(&mut self, name: &str, delta: i32, resting: bool) -> bool {
        if !self.enabled {
            return false;
        }
        let Some((side, "browse_encoder")) = lookup::side(name) else {
            return false;
        };
        if !resting && delta != 0 {
            self.events.push(RigEvent::Browse {
                side: RigSide::from_index(side),
                delta,
            });
        }
        true
    }

    pub(super) fn drain(&mut self) -> std::vec::Drain<'_, RigEvent> {
        self.events.drain(..)
    }
}
