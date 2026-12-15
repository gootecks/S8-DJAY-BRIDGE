//! Native rig mode: report decks and route Browse and MIC 2 controls to the app.

use super::lookup;
use crate::s8::{
    RigBrowse,
    rig_events::{RigEvent, RigSide},
};

#[derive(Default)]
pub(super) struct Rig {
    browse: Option<RigBrowse>,
    /// Sides whose Browse press went down after the resting report.
    pressed: [bool; 2],
    mic2_held: bool,
    events: Vec<RigEvent>,
}

impl Rig {
    pub(super) fn enable(&mut self, browse: RigBrowse, decks: [u8; 2]) {
        self.browse = Some(browse);
        for (side, deck) in decks.into_iter().enumerate() {
            self.deck(side, deck);
        }
    }

    pub(super) fn deck(&mut self, side: usize, deck: u8) {
        if self.browse.is_some() {
            self.events.push(RigEvent::Deck {
                side: RigSide::from_index(side),
                deck,
            });
        }
    }

    fn browse_side(&self, name: &str, control: &str) -> Option<usize> {
        let browse = self.browse?;
        if browse == RigBrowse::None {
            return None;
        }
        let (side, suffix) = lookup::side(name)?;
        (suffix == control
            && matches!(
                (browse, side),
                (RigBrowse::Both, _)
                    | (RigBrowse::Left, lookup::LEFT)
                    | (RigBrowse::Right, lookup::RIGHT)
            ))
        .then_some(side)
    }

    /// True for app-owned buttons: no MIDI, with or without Shift.
    pub(super) fn button(&mut self, name: &str, pressed: bool, resting: bool) -> bool {
        if self.browse.is_some() && name == "mixer_mic_2" {
            let was_held = std::mem::replace(&mut self.mic2_held, pressed);
            if pressed && !was_held && !resting {
                self.events.push(RigEvent::MixTag);
            }
            return true;
        }
        let Some(side) = self.browse_side(name, "browse_encoder_press") else {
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
        let Some(side) = self.browse_side(name, "browse_encoder") else {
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
