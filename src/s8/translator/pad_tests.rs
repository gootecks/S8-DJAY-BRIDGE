use super::Translator;
use super::tests::{button, run, tap};

/// Taps a left-side button with the left Shift held.
fn shift_tap(translator: &mut Translator, name: &'static str) -> Vec<[u8; 3]> {
    run(translator, &[button("left_shift", true)]);
    let out = tap(translator, name);
    run(translator, &[button("left_shift", false)]);
    out
}

#[test]
fn each_pad_mode_hits_its_catalog_rows() {
    let mut translator = Translator::new();
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 40, 127], [0x80, 40, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_8"),
        [[0x90, 47, 127], [0x80, 47, 0]]
    );

    assert_eq!(
        tap(&mut translator, "left_loop"),
        [[0x90, 26, 127], [0x80, 26, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 40, 127], [0x80, 40, 0]],
        "LOOP toggles the Looper and leaves the pad layer alone"
    );
    assert_eq!(
        shift_tap(&mut translator, "left_hotcue"),
        [[0x98, 25, 127], [0x88, 25, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 64, 127], [0x80, 64, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_8"),
        [[0x90, 71, 127], [0x80, 71, 0]]
    );

    assert_eq!(
        tap(&mut translator, "left_freeze"),
        [[0x90, 27, 127], [0x80, 27, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 72, 127], [0x80, 72, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_8"),
        [[0x90, 79, 127], [0x80, 79, 0]]
    );

    assert_eq!(
        tap(&mut translator, "left_remix"),
        [[0x90, 28, 127], [0x80, 28, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 48, 127], [0x80, 48, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_8"),
        [[0x90, 55, 127], [0x80, 55, 0]]
    );

    assert_eq!(
        tap(&mut translator, "left_hotcue"),
        [[0x90, 25, 127], [0x80, 25, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_2"),
        [[0x90, 41, 127], [0x80, 41, 0]]
    );
}

#[test]
fn pad_mode_is_kept_per_side_and_sampler_pads_follow_the_deck() {
    let mut translator = Translator::new();
    shift_tap(&mut translator, "left_hotcue");

    assert_eq!(
        tap(&mut translator, "right_pad_1"),
        [[0x91, 40, 127], [0x81, 40, 0]]
    );
    tap(&mut translator, "right_remix");
    tap(&mut translator, "right_deck");
    assert_eq!(
        tap(&mut translator, "right_pad_1"),
        [[0x93, 48, 127], [0x83, 48, 0]]
    );
}

#[test]
fn shift_picks_the_shift_row_only_where_the_pad_layer_has_one() {
    let mut translator = Translator::new();
    run(&mut translator, &[button("left_shift", true)]);
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x98, 40, 127], [0x88, 40, 0]]
    );

    assert_eq!(
        tap(&mut translator, "left_freeze"),
        [[0x98, 27, 127], [0x88, 27, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 72, 127], [0x80, 72, 0]]
    );

    tap(&mut translator, "left_remix");
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x98, 48, 127], [0x88, 48, 0]]
    );

    tap(&mut translator, "left_hotcue");
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 64, 127], [0x80, 64, 0]]
    );
}

#[test]
fn release_goes_to_the_pad_pressed_when_the_pad_mode_changes_in_between() {
    let mut translator = Translator::new();
    run(&mut translator, &[button("left_pad_1", true)]);
    shift_tap(&mut translator, "left_hotcue");

    assert_eq!(
        run(&mut translator, &[button("left_pad_1", false)]),
        [[0x80, 40, 0]]
    );
    assert_eq!(
        tap(&mut translator, "left_pad_1"),
        [[0x90, 64, 127], [0x80, 64, 0]]
    );
}
