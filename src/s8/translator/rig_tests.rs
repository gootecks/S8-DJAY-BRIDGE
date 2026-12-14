use super::tests::{button, encoder, report, run, tap};
use super::{Layout, Translator};
use crate::s8::rig_events::{RigEvent, RigSide};

fn native(layout: Layout) -> Translator {
    let mut translator = Translator::with_layout(layout);
    translator.enable_native_rig();
    translator.drain_rig_events().for_each(drop);
    translator
}

fn lines(translator: &mut Translator) -> Vec<String> {
    translator.drain_rig_events().map(RigEvent::line).collect()
}

const LAYOUTS: [Layout; 2] = [Layout::Default, Layout::Evan];

#[test]
fn off_by_default_browse_still_sends_midi_and_no_events() {
    for layout in LAYOUTS {
        let mut translator = Translator::with_layout(layout);
        assert!(!run(&mut translator, &[encoder("left_browse_encoder", 1)]).is_empty());
        assert!(!tap(&mut translator, "right_browse_encoder_press").is_empty());
        assert!(!run(&mut translator, &[button("left_deck", true)]).is_empty());
        assert!(lines(&mut translator).is_empty());
    }
}

#[test]
fn enabling_reports_the_current_decks_once() {
    let mut translator = Translator::new();
    translator.enable_native_rig();
    assert_eq!(
        lines(&mut translator),
        ["S8_RIG deck left 1", "S8_RIG deck right 2"]
    );
    assert!(lines(&mut translator).is_empty());
}

#[test]
fn browse_turns_and_presses_are_app_only_even_shifted() {
    for layout in LAYOUTS {
        let mut translator = native(layout);
        let mut midi = run(&mut translator, &[encoder("right_browse_encoder", -1)]);
        midi.extend(run(&mut translator, &[button("left_shift", true)]));
        midi.extend(tap(&mut translator, "left_browse_encoder_press"));
        midi.extend(run(&mut translator, &[encoder("left_browse_encoder", 3)]));
        midi.extend(run(&mut translator, &[button("left_shift", false)]));
        assert!(midi.is_empty(), "{layout:?}: {midi:x?}");
        assert_eq!(
            lines(&mut translator),
            [
                "S8_RIG browse right -1",
                "S8_RIG press left down",
                "S8_RIG press left up",
                "S8_RIG browse left 3",
            ]
        );
    }
}

#[test]
fn resting_and_zero_inputs_and_held_releases_are_swallowed() {
    let mut translator = native(Layout::Default);
    // A press held at rest, its release, and a resting turn say nothing.
    let mut midi = report(
        &mut translator,
        true,
        &[button("left_browse_encoder_press", true)],
    );
    midi.extend(report(
        &mut translator,
        true,
        &[encoder("left_browse_encoder", 4)],
    ));
    midi.extend(run(
        &mut translator,
        &[button("left_browse_encoder_press", false)],
    ));
    midi.extend(run(&mut translator, &[encoder("left_browse_encoder", 0)]));
    assert!(midi.is_empty());
    assert!(lines(&mut translator).is_empty());
    // A repeated down is one press; its release is reported once.
    run(
        &mut translator,
        &[button("right_browse_encoder_press", true)],
    );
    run(
        &mut translator,
        &[button("right_browse_encoder_press", true)],
    );
    run(
        &mut translator,
        &[button("right_browse_encoder_press", false)],
    );
    run(
        &mut translator,
        &[button("right_browse_encoder_press", false)],
    );
    assert_eq!(
        lines(&mut translator),
        ["S8_RIG press right down", "S8_RIG press right up"]
    );
}

#[test]
fn other_controls_keep_their_midi_and_held_notes_release() {
    for layout in LAYOUTS {
        let mut translator = native(layout);
        let held = run(&mut translator, &[button("left_play", true)]);
        run(&mut translator, &[encoder("left_browse_encoder", 1)]);
        let mut plain = Translator::with_layout(layout);
        assert_eq!(held, run(&mut plain, &[button("left_play", true)]));
        assert_eq!(
            run(&mut translator, &[button("left_play", false)]),
            run(&mut plain, &[button("left_play", false)])
        );
        assert_eq!(
            run(&mut translator, &[encoder("right_screen_encoder_1", 1)]),
            run(&mut plain, &[encoder("right_screen_encoder_1", 1)])
        );
    }
}

#[test]
fn deck_events_follow_the_translator_and_keep_midi() {
    for layout in LAYOUTS {
        let mut native = native(layout);
        let mut plain = Translator::with_layout(layout);
        let midi = run(&mut native, &[button("left_deck", true)]);
        assert_eq!(midi, run(&mut plain, &[button("left_deck", true)]));
        run(&mut native, &[button("left_deck", false)]);
        run(&mut native, &[button("right_deck", true)]);
        run(&mut native, &[button("right_deck", false)]);
        assert_eq!(native.deck(0), 3);
        assert_eq!(native.deck(1), 4);
        assert_eq!(
            native.drain_rig_events().collect::<Vec<_>>(),
            [
                RigEvent::Deck {
                    side: RigSide::Left,
                    deck: 3
                },
                RigEvent::Deck {
                    side: RigSide::Right,
                    deck: 4
                },
            ]
        );
    }
}

#[test]
fn a_resting_or_repeated_deck_press_does_not_change_or_report_a_deck() {
    let mut translator = native(Layout::Default);
    report(&mut translator, true, &[button("left_deck", true)]);
    run(&mut translator, &[button("left_deck", true)]);
    run(&mut translator, &[button("left_deck", true)]);
    assert_eq!(translator.deck(0), 3);
    assert_eq!(lines(&mut translator), ["S8_RIG deck left 3"]);
}
