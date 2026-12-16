//! Kontrol S8 HID input to the `Kontrol S8 MIDI Full` virtual source. The
//! bridge reads the control interface; only `--s8-leds` writes LED reports.

use std::time::{Duration, Instant};

use anyhow::{Context as _, bail, ensure};
use encdr::device::parser::PacketParser;
use hidapi::HidDevice;
use s4mk3_hid_midi_bridge::device::S8;
use s4mk3_hid_midi_bridge::device::s8::ScreenEncoders;
use tracing::{info, warn};

use super::catalog::Layout;
use super::feedback::FeedbackState;
use super::led_output::{LedOutput, ReportSink};
use super::led_state::{Local, present};
use super::leds::{Side, SideLeds};
use super::output;
use super::translator::Translator;
use super::{RigBrowse, app_events};
use crate::{Args, MidiProfile, ProbeCounts, record_event, report_probe_counts, stop_signal};

#[cfg(target_os = "macos")]
mod midi {
    use coremidi::{Client, Object, PacketBuffer, Properties, VirtualDestination, VirtualSource};

    use super::{S8, ensure, info};
    use crate::full::feedback::{Decoder, FeedbackInput};

    pub(super) type Input = FeedbackInput<(VirtualDestination, Client)>;

    // One logical S8 port, shared across layouts and launches. These four-byte
    // CoreMIDI identities must not change when the process or mapping changes.
    #[derive(Clone, Copy, Debug)]
    pub(super) enum Port {
        Source,
        Feedback,
    }

    impl Port {
        const fn id(self) -> i32 {
            i32::from_be_bytes(match self {
                Self::Source => *b"S8Tx",
                Self::Feedback => *b"S8Rx",
            })
        }

        fn publish(self, endpoint: &Object) -> anyhow::Result<()> {
            let property = Properties::unique_id();
            let id = self.ensure_id(
                || endpoint.get_property(&property),
                |id| endpoint.set_property(&property, id),
            )?;
            info!(port = ?self, id, "S8_MIDI_ID");
            Ok(())
        }

        pub(super) fn ensure_id(
            self,
            read: impl Fn() -> Result<i32, i32>,
            write: impl FnOnce(i32) -> Result<(), i32>,
        ) -> anyhow::Result<i32> {
            let id = self.id();
            if read() != Ok(id) {
                write(id).map_err(|status| {
                    anyhow::anyhow!("set S8 {self:?} MIDI ID {id}: CoreMIDI {status}")
                })?;
                ensure!(
                    read() == Ok(id),
                    "CoreMIDI did not retain S8 {self:?} ID {id}"
                );
            }
            Ok(id)
        }
    }

    pub(super) fn feedback() -> anyhow::Result<Input> {
        FeedbackInput::open(S8.full_endpoint, |queue| {
            let client = Client::new("Kontrol S8 feedback")
                .map_err(|status| anyhow::anyhow!("create S8 feedback client: {status}"))?;
            let mut decoder = Decoder::default();
            let destination = client
                .virtual_destination(S8.full_endpoint, move |packets| {
                    for packet in packets {
                        queue.feed(&mut decoder, packet.timestamp(), packet.data());
                    }
                })
                .map_err(|status| anyhow::anyhow!("create S8 feedback destination: {status}"))?;
            Port::Feedback.publish(&destination)?;
            Ok((destination, client))
        })
    }

    pub(super) struct Source {
        endpoint: VirtualSource,
        packets: PacketBuffer,
        _client: Client,
    }

    impl Source {
        pub(super) fn open() -> anyhow::Result<Self> {
            let client = Client::new("Kontrol S8 full bridge")
                .map_err(|status| anyhow::anyhow!("create S8 MIDI client: {status}"))?;
            let endpoint = client
                .virtual_source(S8.full_endpoint)
                .map_err(|status| anyhow::anyhow!("create S8 MIDI source: {status}"))?;
            Port::Source.publish(&endpoint)?;
            Ok(Self {
                endpoint,
                packets: PacketBuffer::with_capacity(32),
                _client: client,
            })
        }

        pub(super) fn send(&mut self, message: &[u8]) -> Result<(), i32> {
            self.packets.clear();
            self.packets.push_data(0, message);
            self.endpoint.received(&self.packets)
        }
    }
}

#[cfg(not(target_os = "macos"))]
mod midi {
    use midir::os::unix::VirtualOutput as _;

    use super::S8;
    use crate::full::feedback::FeedbackInput;

    pub(super) type Input = FeedbackInput;

    pub(super) fn feedback() -> anyhow::Result<Input> {
        FeedbackInput::new(S8.full_endpoint)
    }

    pub(super) struct Source(midir::MidiOutputConnection);

    impl Source {
        pub(super) fn open() -> anyhow::Result<Self> {
            midir::MidiOutput::new("Kontrol S8 full bridge")?
                .create_virtual(S8.full_endpoint)
                .map(Self)
                .map_err(|error| anyhow::anyhow!("create S8 MIDI source: {error}"))
        }

        pub(super) fn send(&mut self, message: &[u8]) -> Result<(), midir::SendError> {
            self.0.send(message)
        }
    }
}

const READ_TIMEOUT_MS: i32 = 100;
/// Apply Djay feedback and update LEDs even when the controller is idle.
const FEEDBACK_READ_TIMEOUT_MS: i32 = 5;

fn send_verified_load(
    command: &crossbeam_channel::Receiver<(u8, u64)>,
    translator: &mut Translator,
    midi: &mut midi::Source,
    counts: &mut ProbeCounts,
) -> anyhow::Result<()> {
    if let Ok((deck, sent)) = command.try_recv()
        && let Some(notes) = translator.verified_load(deck, sent, std::time::SystemTime::now())
    {
        for note in notes {
            midi.send(&note)
                .map_err(|error| anyhow::anyhow!("send verified load: {error}"))?;
        }
        counts.midi_messages = counts.midi_messages.saturating_add(2);
    }
    Ok(())
}

/// Refuse the minimal profile and the options that drive S4 MK3 outputs.
pub fn check_args(args: &Args) -> anyhow::Result<()> {
    ensure!(
        matches!(args.midi, Some(MidiProfile::Full)),
        "the Kontrol S8 has the full MIDI profile only; use --midi full"
    );
    ensure!(
        args.led_config.is_none()
            && args.tension_config.is_none()
            && args.jog_config.is_none()
            && !args.screens.enabled
            && !args.screens.control_stdin,
        "--led-config, --tension-config, --jog-config, --screens and \
         --screen-control-stdin apply to the S4 MK3 only"
    );
    Ok(())
}

fn announce_open(leds: bool) {
    if leds {
        info!(
            "S8_LEDS_ENABLED: deck reports 0x{:02x} and 0x{:02x} and mixer CUE feedback are enabled",
            Side::Left.report_id(),
            Side::Right.report_id()
        );
    } else {
        info!(
            "{}_HID_OPEN: native HID access; nothing is written to the controller",
            S8.tag
        );
    }
}

fn emit_rig_events(translator: &mut Translator) -> bool {
    translator
        .drain_rig_events()
        .any(|event| emit_line(&event.line()))
}

fn open_translator(layout: Layout, browse: Option<RigBrowse>) -> (Translator, bool) {
    let mut translator = Translator::with_layout(layout);
    if let Some(browse) = browse {
        translator.enable_native_rig(browse);
    }
    let reader_gone = emit_rig_events(&mut translator);
    (translator, reader_gone)
}

pub fn run(args: &Args, hid: &HidDevice, parser: &mut PacketParser) -> anyhow::Result<()> {
    let (stop_tx, stop_rx) = stop_signal()?;
    let (load_tx, load_rx) = crossbeam_channel::bounded(1);
    let _screens = args
        .screens
        .s8_stdin
        .then(|| super::screens::start(stop_tx.clone(), load_tx))
        .transpose()?;
    let layout = args.s8_layout.unwrap_or_default();
    let evan = layout == Layout::Evan;
    let mut feedback = DjayFeedback::open(hid, args.s8_leds, evan)?;
    let mut midi = midi::Source::open()?;
    info!(port = S8.full_endpoint, "MIDI_FULL_READY");
    if emit_line("S8_BRIDGE_STATUS endpoint") {
        return Ok(());
    }
    announce_open(args.s8_leds);
    let (mut translator, mut reader_gone) = open_translator(layout, args.rig_browse());
    let mut counts = ProbeCounts::default();
    let mut screen_encoders = ScreenEncoders::default();
    let mut seen = Vec::with_capacity(S8.input_reports.len());
    let mut buffer = [0_u8; 128];
    let mut events = Vec::with_capacity(128);
    let mut messages = Vec::with_capacity(32);
    let started = Instant::now();
    while !reader_gone
        && (args.until_stopped || started.elapsed() < Duration::from_secs(args.seconds.get()))
    {
        match stop_rx.try_recv() {
            Ok(()) => break,
            Err(crossbeam_channel::TryRecvError::Empty) => {}
            Err(crossbeam_channel::TryRecvError::Disconnected) => bail!("stop channel closed"),
        }
        send_verified_load(&load_rx, &mut translator, &mut midi, &mut counts)?;
        let length = read_input(hid, &mut buffer, feedback.is_some())?;
        // Drain after the HID read so FX 4 uses feedback queued while it waited.
        if let Some(active) = feedback.as_mut()
            && (!active.update(&translator, started.elapsed(), &mut counts)
                || (!evan && active.output.is_none()))
        {
            feedback = None;
        }
        let Some((id, report)) = buffer
            .get(..length)
            .and_then(|report| Some((*report.first()?, report)))
        else {
            continue;
        };
        if args.raw {
            info!(length, bytes = %format_args!("{report:02x?}"), "HID_RAW");
        }
        let Some(payload) = S8.input_payload(report)? else {
            continue;
        };
        // The S8 reports only when a control moves, so the first report of
        // each ID is the only source of the positions the controls rest in.
        if seen.is_empty() && emit_line("S8_BRIDGE_STATUS input") {
            break;
        }
        let resting = !seen.contains(&id);
        if resting {
            seen.push(id);
        }
        events.clear();
        messages.clear();
        parser.parse_from("control", payload, &mut events);
        if args.app_events {
            for turn in screen_encoders.update(report) {
                if let Some(line) = app_events::screen_encoder(&turn) {
                    reader_gone |= emit_line(&line);
                }
            }
        }
        let state = feedback.as_ref().map(|active| &active.state);
        for event in &events {
            record_event(event, None, &mut counts, false)?;
            translator.handle(event, resting, state, &mut messages);
            if args.app_events
                && let Some(line) = app_events::display_button(event, resting)
            {
                reader_gone |= emit_line(&line);
            }
        }
        translator.end_report(&mut messages);
        reader_gone |= emit_rig_events(&mut translator);
        for message in &messages {
            midi.send(message)
                .map_err(|error| anyhow::anyhow!("send S8 MIDI: {error}"))?;
        }
        counts.midi_messages = counts
            .midi_messages
            .saturating_add(u64::try_from(messages.len())?);
    }
    if let Some(mut feedback) = feedback
        && let Some(output) = feedback.output.as_mut()
        && let Err(error) = output.finish()
    {
        warn!(%error, "S8_LEDS_CLEAR_FAILED");
    }
    report_probe_counts(args, &S8, &counts)
}

fn read_input(hid: &HidDevice, buffer: &mut [u8], feedback: bool) -> anyhow::Result<usize> {
    let timeout = if feedback {
        FEEDBACK_READ_TIMEOUT_MS
    } else {
        READ_TIMEOUT_MS
    };
    hid.read_timeout(buffer, timeout)
        .inspect_err(|error| {
            emit_line(&read_failure(error));
        })
        .context("read S8 HID input")
}

fn read_failure(error: &impl std::fmt::Display) -> String {
    let reason = error.to_string().replace(char::is_control, " ");
    format!("S8_BRIDGE_STATUS read_failed {reason}")
}

/// True when stdout has no reader left.
fn emit_line(line: &str) -> bool {
    match output::emit(line) {
        Ok(()) => false,
        Err(error) => {
            warn!(%error, "S8 control reader is gone, stopping");
            true
        }
    }
}

/// Djay feedback serves both Evan's FX 4 and the optional LED writer. A HID
/// write failure drops the writer, not the feedback Evan still needs.
struct DjayFeedback<'a> {
    input: midi::Input,
    state: FeedbackState,
    output: Option<LedOutput<'a, HidDevice>>,
}

impl<'a> DjayFeedback<'a> {
    fn open(hid: &'a HidDevice, leds: bool, evan: bool) -> anyhow::Result<Option<Self>> {
        if !leds && !evan {
            return Ok(None);
        }
        // Djay can return initial state as soon as the source appears.
        Ok(Some(Self {
            input: midi::feedback()?,
            state: FeedbackState::default(),
            output: leds.then(|| LedOutput::new(hid)),
        }))
    }

    /// Adds the messages and writes to `counts`. False if feedback is no longer reliable.
    fn update(&mut self, translator: &Translator, now: Duration, counts: &mut ProbeCounts) -> bool {
        let Self {
            input,
            state,
            output,
        } = self;
        let received = match input.drain_messages(|message| {
            state.apply(message, now);
        }) {
            Ok(received) => received,
            Err(error) => {
                if output.is_some() {
                    disable(output, &error);
                } else {
                    warn!("S8_FEEDBACK_DISABLED: {error:#}");
                }
                return false;
            }
        };
        if output.is_some() {
            let leds = Side::ALL
                .map(|side| present(side, state, &Local::from_translator(translator, side)));
            let written = tick_or_disable(output, &leds, state.mixer_cue_mask(), now);
            counts.led_writes = counts.led_writes.saturating_add(count(written));
        }
        counts.feedback_messages = counts.feedback_messages.saturating_add(count(received));
        true
    }
}

fn count(messages: usize) -> u64 {
    u64::try_from(messages).unwrap_or(u64::MAX)
}

/// Writes the changed reports and returns how many. On an error the LEDs are
/// cleared as far as the device allows and the writer is dropped; MIDI
/// translation goes on.
fn tick_or_disable<S: ReportSink>(
    output: &mut Option<LedOutput<'_, S>>,
    leds: &[SideLeds; 2],
    mixer_cue_mask: Option<u8>,
    now: Duration,
) -> usize {
    let Some(writer) = output.as_mut() else {
        return 0;
    };
    match writer.tick(leds, mixer_cue_mask, now) {
        Ok(written) => written,
        Err(error) => {
            disable(output, &error);
            0
        }
    }
}

fn disable<S: ReportSink>(output: &mut Option<LedOutput<'_, S>>, error: &anyhow::Error) {
    warn!("S8_LEDS_DISABLED: {error:#}; the LEDs stay off for the rest of the run");
    if let Some(mut writer) = output.take()
        && let Err(clear) = writer.finish()
    {
        warn!(error = %clear, "S8_LEDS_CLEAR_FAILED");
    }
}

#[cfg(test)]
mod tests {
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
}
