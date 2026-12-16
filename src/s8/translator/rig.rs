//! Native rig mode: report decks and route Browse and MIC 2 controls to the app.

use std::time::{SystemTime, UNIX_EPOCH};

use super::{Kind, Layout, Translator, lookup, note_off, note_on};
use crate::s8::{
    RigBrowse,
    rig_events::{RigEvent, RigSide},
};

#[derive(Default)]
pub(super) struct Rig {
    browse: Option<RigBrowse>,
    /// Sides whose Browse press went down after the resting report.
    pressed: [bool; 2],
    load_armed: [bool; 2],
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
        self.load_armed[side] = false;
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
        if pressed {
            self.load_armed[side] = true;
        }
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
            self.load_armed[side] = false;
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

impl Translator {
    /// Only a real app-owned press arms one response, including after its release.
    /// Evan also toggles the library on this note; the protected route is r9 only.
    pub(crate) fn verified_load(
        &mut self,
        deck: u8,
        sent_ms: u64,
        now: SystemTime,
    ) -> Option<[[u8; 3]; 2]> {
        let side = match deck {
            1 | 3 => lookup::LEFT,
            2 | 4 => lookup::RIGHT,
            _ => return None,
        };
        if !std::mem::take(&mut self.rig.load_armed[side]) || self.layout != Layout::Default {
            return None;
        }
        let now_ms = now.duration_since(UNIX_EPOCH).ok()?.as_millis();
        if now_ms.checked_sub(u128::from(sent_ms))? > 150 {
            return None;
        }
        let row = self.deck_row(deck, "browse_encoder_press", Kind::Note, false)?;
        let channel = row.channel(deck);
        Some([note_on(channel, row.number), note_off(channel, row.number)])
    }
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;

    #[test]
    fn verified_load_is_one_shot_on_the_owned_side_only() {
        let now = UNIX_EPOCH + Duration::from_secs(1);
        for deck in 1..=4 {
            let mut translator = Translator::new();
            translator.enable_native_rig(RigBrowse::Both);
            let (name, wrong) = if deck % 2 == 1 {
                ("left_browse_encoder_press", 2)
            } else {
                ("right_browse_encoder_press", 1)
            };
            assert_eq!(translator.verified_load(deck, 1000, now), None);
            assert!(translator.rig.button(name, true, false));
            assert!(translator.rig.button(name, false, false));
            assert_eq!(translator.verified_load(wrong, 1000, now), None);
            assert_eq!(
                translator.verified_load(deck, 1000, now),
                Some([[0x90 | (deck - 1), 12, 127], [0x80 | (deck - 1), 12, 0]])
            );
            assert_eq!(translator.verified_load(deck, 1000, now), None);
            assert!(translator.rig.button(name, true, false));
            assert_eq!(translator.verified_load(deck, 849, now), None);
        }
    }

    #[test]
    fn verified_load_rejects_other_routes_and_intervening_turns() {
        let now = UNIX_EPOCH + Duration::from_secs(1);
        for layout in [Layout::Default, Layout::Evan] {
            let mut translator = Translator::with_layout(layout);
            translator.enable_native_rig(RigBrowse::Left);
            assert!(
                !translator
                    .rig
                    .button("right_browse_encoder_press", true, false)
            );
            assert_eq!(translator.verified_load(2, 1000, now), None);
            assert!(
                translator
                    .rig
                    .button("left_browse_encoder_press", true, false)
            );
            if layout == Layout::Default {
                assert!(translator.rig.encoder("left_browse_encoder", 1, false));
            }
            assert_eq!(translator.verified_load(1, 1000, now), None);
        }
    }
}
