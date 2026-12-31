use std::cell::{Cell, RefCell};

use anyhow::Result;

use super::*;
use crate::s8::leds::Level;

#[cfg(target_os = "macos")]
#[test]
fn relaunch_reuses_the_same_distinct_coremidi_identities() -> Result<()> {
    use midi::Port::{Feedback, Source};

    for (port, expected) in [(Source, 0x5338_5478), (Feedback, 0x5338_5278)] {
        for assigned in [1, -57, expected] {
            let current = Cell::new(assigned);
            let id = port.ensure_id(
                || Ok(current.get()),
                |id| {
                    assert_ne!(assigned, expected, "already correct; do not republish");
                    current.set(id);
                    Ok(())
                },
            )?;
            assert_eq!(current.get(), expected);
            assert_eq!(id, expected);
        }
        assert!(port.ensure_id(|| Ok(12), |_| Err(-10_835)).is_err());
        assert!(port.ensure_id(|| Ok(12), |_| Ok(())).is_err());
    }
    Ok(())
}

#[test]
fn feedback_uses_running_status_across_packet_boundaries() -> Result<()> {
    use crate::full::feedback::{Decoder, FeedbackInput};

    let input = FeedbackInput::open("test", |queue| {
        let mut decoder = Decoder::default();
        queue.feed(&mut decoder, 0, &[0x90, 40]);
        queue.feed(&mut decoder, 1, &[4, 41, 0xf8, 5]);
        Ok(())
    })?;
    let mut notes = Vec::new();
    input.drain_messages(|msg| notes.push((msg.status, msg.number, msg.value)))?;
    assert_eq!(notes, [(0x90, 40, 4), (0x90, 41, 5)]);
    Ok(())
}

#[test]
fn hid_read_failure_preserves_the_reason_without_injecting_status_lines() {
    assert_eq!(
        read_failure(&"IOHID 0xe00002c0\nS8_BRIDGE_STATUS input"),
        "S8_BRIDGE_STATUS read_failed IOHID 0xe00002c0 S8_BRIDGE_STATUS input"
    );
}

#[derive(Default)]
struct Sink {
    writes: RefCell<Vec<u8>>,
    failing: Cell<bool>,
    feature_failing: Cell<bool>,
}

impl ReportSink for Sink {
    fn write_report(&self, report: &[u8]) -> Result<usize> {
        self.writes.borrow_mut().push(report[0]);
        if self.failing.get() {
            anyhow::bail!("device gone");
        }
        Ok(report.len())
    }

    fn write_feature(&self, report: &[u8]) -> Result<()> {
        self.writes.borrow_mut().push(report[0]);
        if self.feature_failing.get() {
            anyhow::bail!("feature write failed");
        }
        Ok(())
    }
}

fn lit(level: Level) -> [SideLeds; 2] {
    let mut leds = [SideLeds::default(); 2];
    leds[0].play = level;
    leds
}

#[test]
fn a_write_error_disables_the_led_path_and_no_more_writes_follow() {
    let sink = Sink::default();
    let mut output = Some(LedOutput::new(&sink));
    let written = tick_or_disable(&mut output, &lit(Level::On), None, Duration::ZERO);
    assert!(output.is_some());
    let before = sink.writes.borrow().len();
    assert_eq!(written, before);

    sink.failing.set(true);
    let written = tick_or_disable(
        &mut output,
        &lit(Level::Off),
        None,
        Duration::from_millis(50),
    );
    assert_eq!(written, 0);
    assert!(output.is_none());
    let after = sink.writes.borrow().len();
    assert!(
        after > before,
        "the failed write and the clear are attempted"
    );

    sink.failing.set(false);
    let written = tick_or_disable(
        &mut output,
        &lit(Level::On),
        None,
        Duration::from_millis(100),
    );
    assert_eq!(written, 0);
    tick_or_disable(
        &mut output,
        &lit(Level::Off),
        None,
        Duration::from_millis(200),
    );
    assert_eq!(sink.writes.borrow().len(), after);
}

#[test]
fn a_feature_error_disables_led_output_and_attempts_to_clear_a_written_cue_latch() {
    let sink = Sink::default();
    let mut output = Some(LedOutput::new(&sink));
    let leds = lit(Level::On);
    assert_eq!(
        tick_or_disable(&mut output, &leds, Some(1), Duration::ZERO),
        3
    );
    sink.feature_failing.set(true);
    assert_eq!(
        tick_or_disable(&mut output, &leds, Some(3), Duration::ZERO),
        0
    );
    assert!(output.is_none());
    assert_eq!(
        *sink.writes.borrow(),
        [0x80, 0x81, 0xf4, 0xf4, 0x80, 0x81, 0xf4]
    );
}
