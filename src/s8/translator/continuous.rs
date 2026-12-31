use crate::s8::catalog::{Binding, Kind, Layer, MIXER, Scope};
use crate::s8::strip::{self, Owner};

use super::lookup::{self, find};
use super::{Translator, controller, note_off, note_on};

const FILTER_KNOBS: [&str; 4] = [
    "mixer_filter_a",
    "mixer_filter_b",
    "mixer_filter_c",
    "mixer_filter_d",
];
const FILTER_CENTRE: u8 = 64;
const STRIP_TOUCH: &str = "touchstrip_touch";
const STRIP: &str = "touchstrip";

const fn layer(shifted: bool) -> Layer {
    if shifted { Layer::Shift } else { Layer::Base }
}

impl Translator {
    pub(super) fn toggle_filter(&mut self, channel: usize, out: &mut Vec<[u8; 3]>) {
        self.filter_on[channel] = !self.filter_on[channel];
        let value = if self.filter_on[channel] {
            self.filter_value[channel]
        } else {
            Some(FILTER_CENTRE)
        };
        let row = find(MIXER, FILTER_KNOBS[channel], Kind::Absolute, false);
        if let (Some(row), Some(value)) = (row, value) {
            self.send_absolute(row, 0, value, false, out);
        }
    }

    pub(super) fn touch(
        &mut self,
        name: &str,
        touched: bool,
        resting: bool,
        out: &mut Vec<[u8; 3]>,
    ) {
        let Some((side, STRIP_TOUCH)) = lookup::side(name) else {
            return;
        };
        if !touched {
            self.strip_position[side] = None;
            if let Some(owner) = self.strips[side].release() {
                let shifted = owner.layer == Layer::Shift;
                if let Some(row) = self.deck_row(owner.deck, STRIP_TOUCH, Kind::Note, shifted) {
                    out.push(note_off(row.channel(owner.deck), row.number));
                }
            }
        } else if !resting {
            self.strip_position[side] = None;
            let shifted = self.shift[side];
            self.strips[side].touch(Owner {
                deck: self.decks[side],
                layer: layer(shifted),
            });
            if let Some(row) = self.deck_row(self.decks[side], STRIP_TOUCH, Kind::Note, shifted) {
                out.push(note_on(row.channel(self.decks[side]), row.number));
            }
        }
    }

    pub(super) fn encoder(&self, name: &str, delta: i32, resting: bool, out: &mut Vec<[u8; 3]>) {
        if resting || delta == 0 {
            return;
        }
        if let Some((row, deck)) = self.row(name, Kind::Relative) {
            let step = delta.clamp(-63, 63);
            let value = u8::try_from(64 + step).unwrap_or(FILTER_CENTRE);
            out.push(controller(row.channel(deck), row.number, value));
        }
    }

    pub(super) fn slider(&mut self, name: &str, value: f32, resting: bool, out: &mut Vec<[u8; 3]>) {
        if let Some((side, STRIP)) = lookup::side(name) {
            self.strip_motion(side, value, out);
            return;
        }
        let Some((row, deck)) = self.row(name, Kind::Absolute) else {
            return;
        };
        let value = lookup::seven_bit(value);
        if let Some(channel) = lookup::filter_knob(name) {
            self.filter_value[channel] = Some(value);
            if !self.filter_on[channel] {
                return;
            }
        }
        self.send_absolute(row, deck, value, resting, out);
    }

    fn strip_motion(&mut self, side: usize, position: f32, out: &mut Vec<[u8; 3]>) {
        let Some((owner, value)) = self.strips[side].motion(strip::position(position)) else {
            return;
        };
        self.strip_position[side] = Some(value);
        let shifted = owner.layer == Layer::Shift;
        if let Some(row) = self.deck_row(owner.deck, STRIP, Kind::RotaryAbsolute, shifted) {
            out.push(controller(row.channel(owner.deck), row.number, value));
        }
    }

    /// Sends a 7-bit value once per change. Deck-scoped values at rest only
    /// seed the cache: the stem faders and FX dials have no position to sync.
    fn send_absolute(
        &mut self,
        row: &Binding,
        deck: u8,
        value: u8,
        resting: bool,
        out: &mut Vec<[u8; 3]>,
    ) {
        let channel = row.channel(deck);
        let Some(slot) = self
            .sent
            .get_mut(usize::from(channel))
            .and_then(|numbers| numbers.get_mut(usize::from(row.number)))
        else {
            return;
        };
        if *slot == Some(value) {
            return;
        }
        *slot = Some(value);
        if !(resting && row.scope == Scope::Deck) {
            out.push(controller(channel, row.number, value));
        }
    }
}
