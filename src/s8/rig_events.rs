//! `S8_RIG` lines for the DJ rig app (`--app-events --s8-rig-controls`).
//!
//! A Browse encoder routed to the app emits these events instead of MIDI for
//! both turns and presses. Deck lines always report the deck each side shows
//! after the translator changed it, so the app follows the same state as
//! the LEDs and Djay.

use std::fmt;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RigSide {
    Left,
    Right,
}

impl RigSide {
    pub const fn from_index(index: usize) -> Self {
        if index == 0 { Self::Left } else { Self::Right }
    }
}

impl fmt::Display for RigSide {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Left => "left",
            Self::Right => "right",
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RigEvent {
    /// The side now controls this deck (1-4).
    Deck {
        side: RigSide,
        deck: u8,
    },
    /// Browse encoder turn; the raw delta keeps its sign.
    Browse {
        side: RigSide,
        delta: i32,
    },
    Press {
        side: RigSide,
        down: bool,
    },
    /// One non-resting MIC 2 down edge. This event has no MIDI counterpart in Rig mode.
    MixTag,
}

impl RigEvent {
    #[must_use]
    pub fn line(self) -> String {
        match self {
            Self::Deck { side, deck } => format!("S8_RIG deck {side} {deck}"),
            Self::Browse { side, delta } => format!("S8_RIG browse {side} {delta}"),
            Self::MixTag => "S8_RIG mix_tag".into(),
            Self::Press { side, down } => {
                format!("S8_RIG press {side} {}", if down { "down" } else { "up" })
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lines_use_the_documented_shapes() {
        let deck = RigEvent::Deck {
            side: RigSide::Left,
            deck: 3,
        };
        let browse = RigEvent::Browse {
            side: RigSide::Right,
            delta: -1,
        };
        let down = RigEvent::Press {
            side: RigSide::Left,
            down: true,
        };
        let up = RigEvent::Press {
            side: RigSide::Right,
            down: false,
        };
        assert_eq!(deck.line(), "S8_RIG deck left 3");
        assert_eq!(browse.line(), "S8_RIG browse right -1");
        assert_eq!(down.line(), "S8_RIG press left down");
        assert_eq!(up.line(), "S8_RIG press right up");
    }
}
