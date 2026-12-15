use super::tests::{button, encoder, report, run, tap};
use super::{Layout, Translator};
use crate::s8::{
    RigBrowse,
    rig_events::{RigEvent, RigSide},
};

fn native(layout: Layout, browse: RigBrowse) -> Translator {
    let mut translator = Translator::with_layout(layout);
    translator.enable_native_rig(browse);
    translator.drain_rig_events().for_each(drop);
    translator
}

fn lines(translator: &mut Translator) -> Vec<String> {
    translator.drain_rig_events().map(RigEvent::line).collect()
}

const LAYOUTS: [Layout; 2] = [Layout::Default, Layout::Evan];
const ROUTES: [(RigBrowse, [bool; 2]); 4] = [
    (RigBrowse::None, [false, false]),
    (RigBrowse::Left, [true, false]),
    (RigBrowse::Right, [false, true]),
    (RigBrowse::Both, [true, true]),
];

#[test]
fn mic2_is_local_in_rig_even_when_djay_owns_browse() {
    let mic2 = "mixer_mic_2";
    for layout in LAYOUTS {
        let mut rig = native(layout, RigBrowse::None);
        assert!(report(&mut rig, true, &[button(mic2, true)]).is_empty());
        assert!(run(&mut rig, &[button(mic2, true), button(mic2, false)]).is_empty());
        assert!(lines(&mut rig).is_empty());
        for _ in 0..2 {
            assert!(
                run(
                    &mut rig,
                    &[button(mic2, true), button(mic2, true), button(mic2, false)]
                )
                .is_empty()
            );
            assert_eq!(lines(&mut rig), ["S8_RIG mix_tag"]);
        }

        let mut legacy = Translator::with_layout(layout);
        let midi = tap(&mut legacy, mic2);
        assert_eq!(midi.len(), 2);
        assert_eq!(midi[0][1], 5);
        assert_eq!(midi[1][1], 5);
        assert!(lines(&mut legacy).is_empty());
    }
}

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
    for (route, _) in ROUTES {
        let mut translator = Translator::new();
        translator.enable_native_rig(route);
        assert_eq!(
            lines(&mut translator),
            ["S8_RIG deck left 1", "S8_RIG deck right 2"]
        );
        assert!(lines(&mut translator).is_empty());
    }
}

#[test]
fn browse_routing_keeps_the_other_sides_midi_even_shifted() -> anyhow::Result<()> {
    let controls = [
        (
            RigSide::Left,
            "left_browse_encoder",
            "left_browse_encoder_press",
            "left_shift",
            3,
        ),
        (
            RigSide::Right,
            "right_browse_encoder",
            "right_browse_encoder_press",
            "right_shift",
            -1,
        ),
    ];
    for layout in LAYOUTS {
        for (route, selected) in ROUTES {
            let mut translator = native(layout, route);
            let mut plain = Translator::with_layout(layout);
            for ((side, turn, press, shift, delta), app_owned) in controls.into_iter().zip(selected)
            {
                for shifted in [false, true] {
                    let input = [
                        button(shift, shifted),
                        encoder(turn, delta),
                        button(press, true),
                        button(shift, false),
                        button(press, false),
                    ];
                    let midi = run(&mut translator, &input);
                    let events: Vec<_> = translator.drain_rig_events().collect();
                    if app_owned {
                        assert!(midi.is_empty(), "{layout:?}/{route:?}/{side}: {midi:x?}");
                        assert_eq!(
                            events,
                            [
                                RigEvent::Browse { side, delta },
                                RigEvent::Press { side, down: true },
                                RigEvent::Press { side, down: false },
                            ]
                        );
                    } else {
                        let baseline = run(&mut plain, &input);
                        let [turn, down, up] = baseline.as_slice() else {
                            anyhow::bail!(
                                "{layout:?}/{route:?}/{side}: expected a MIDI turn and a complete press, got {baseline:x?}"
                            );
                        };
                        assert_eq!(turn[0] & 0xf0, 0xb0);
                        assert_eq!(down[0] & 0xf0, 0x90);
                        assert_eq!(*up, [down[0] - 0x10, down[1], 0]);
                        assert_eq!(midi, baseline, "{layout:?}/{route:?}/{side}");
                        assert!(events.is_empty(), "{layout:?}/{route:?}/{side}");
                    }
                }
            }
        }
    }
    Ok(())
}

#[test]
fn resting_and_zero_inputs_and_held_releases_are_swallowed() {
    let mut translator = native(Layout::Default, RigBrowse::Both);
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
        let mut translator = native(layout, RigBrowse::Both);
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
        for (route, _) in ROUTES {
            let mut translator = native(layout, route);
            let mut plain = Translator::with_layout(layout);
            for button in ["left_deck", "right_deck"] {
                assert_eq!(tap(&mut translator, button), tap(&mut plain, button));
            }
            assert_eq!(translator.deck(0), 3);
            assert_eq!(translator.deck(1), 4);
            assert_eq!(
                translator.drain_rig_events().collect::<Vec<_>>(),
                [
                    RigEvent::Deck {
                        side: RigSide::Left,
                        deck: 3,
                    },
                    RigEvent::Deck {
                        side: RigSide::Right,
                        deck: 4,
                    },
                ]
            );
        }
    }
}

#[test]
fn a_resting_or_repeated_deck_press_does_not_change_or_report_a_deck() {
    let mut translator = native(Layout::Default, RigBrowse::None);
    report(&mut translator, true, &[button("left_deck", true)]);
    run(&mut translator, &[button("left_deck", true)]);
    run(&mut translator, &[button("left_deck", true)]);
    assert_eq!(translator.deck(0), 3);
    assert_eq!(lines(&mut translator), ["S8_RIG deck left 3"]);
}
