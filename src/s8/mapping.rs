//! Generates the native Djay MIDI mapping plist of the Kontrol S8 from the
//! S8 catalog. The assignments are described in `docs/s8/mapping.md`.

use std::collections::BTreeMap;
use std::fs::OpenOptions;
use std::io::Write as _;
use std::path::Path;

use anyhow::{Context as _, Result, ensure};
use plist::{Dictionary, Value};

use s4mk3_hid_midi_bridge::device::S8;

use super::catalog::{self, Entry, Kind, Layout};

#[cfg(test)]
mod evan_tests;
mod feedback_config;

/// The control that owns each address, and the actions already bound to it.
type Addresses = BTreeMap<(u8, u8, u8), (&'static str, Vec<String>)>;

pub fn write(path: &Path, layout: Layout) -> Result<()> {
    let mapping = generate(layout)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .with_context(|| format!("create mapping {}; choose a new file path", path.display()))?;
    mapping
        .to_writer_xml(&mut output)
        .context("serialize Djay mapping")?;
    output.flush().context("flush Djay mapping")?;
    Ok(())
}

fn generate(layout: Layout) -> Result<Value> {
    let mut controls = Vec::new();
    let mut addresses = Addresses::new();
    for entry in catalog::entries(layout) {
        push_control(&mut controls, &mut addresses, &entry)?;
    }

    let mut root = Dictionary::new();
    root.insert(
        String::from("endpointName"),
        Value::String(S8.full_endpoint.to_owned()),
    );
    root.insert(String::from("schemeVersion"), Value::Integer(1.into()));
    root.insert(String::from("version"), Value::Integer(0.into()));
    root.insert(String::from("controls"), Value::Array(controls));
    root.insert(
        String::from("outputs"),
        Value::Array(root_outputs(&addresses)?),
    );
    root.insert(
        String::from("userInfo"),
        Value::Dictionary(feedback_config::user_info()),
    );
    Ok(Value::Dictionary(root))
}

fn push_control(controls: &mut Vec<Value>, addresses: &mut Addresses, entry: &Entry) -> Result<()> {
    let binding = entry.binding;
    let channel = entry.channel();
    let key_path = entry.key_path();
    let message_type = match binding.kind {
        Kind::Note => 1,
        Kind::Absolute | Kind::Relative | Kind::RotaryAbsolute => 3,
    };
    ensure!(
        channel <= 15 && binding.number <= 127 && !key_path.contains('{'),
        "invalid generated MIDI binding for {key_path}"
    );
    let (owner, actions) = addresses
        .entry((channel, message_type, binding.number))
        .or_insert_with(|| (binding.input, Vec::new()));
    ensure!(
        *owner == binding.input && !actions.contains(&key_path),
        "MIDI address of {owner} reused: channel {channel}, type {message_type}, data {} ({} {key_path})",
        binding.number,
        binding.input
    );
    actions.push(key_path.clone());

    let mut control = Dictionary::new();
    control.insert(String::from("keyPath"), Value::String(key_path));
    control.insert(
        String::from("midiChannel"),
        Value::Integer(i64::from(channel).into()),
    );
    control.insert(
        String::from("midiData"),
        Value::Integer(i64::from(binding.number).into()),
    );
    control.insert(
        String::from("midiMessageType"),
        Value::Integer(message_type.into()),
    );
    let control_type = match binding.kind {
        Kind::Relative => Some("rotary-64"),
        Kind::RotaryAbsolute => Some("rotary-absolute"),
        Kind::Note | Kind::Absolute => None,
    };
    if let Some(control_type) = control_type {
        control.insert(
            String::from("controlType"),
            Value::String(control_type.to_owned()),
        );
    }
    if binding.pickup {
        control.insert(String::from("pickupMode"), Value::Boolean(true));
    }
    if binding.flipped {
        control.insert(String::from("flipped"), Value::Boolean(true));
    }
    if let Some(sensitivity) = binding.sensitivity {
        control.insert(String::from("rotarySensitivity"), Value::Real(sensitivity));
    }
    if let Some(acceleration) = binding.acceleration {
        control.insert(
            String::from("rotaryAcceleration"),
            Value::Integer(i64::from(acceleration).into()),
        );
    }
    if catalog::has_embedded_output(&binding) {
        control.insert(
            String::from("output"),
            Value::Dictionary(embedded_output(binding.number)),
        );
    }
    controls.push(Value::Dictionary(control));
    Ok(())
}

/// Djay returns feedback for a control on the control's own address. Cue
/// colour tokens ride in the velocity, so their dictionary stays empty.
fn embedded_output(number: u8) -> Dictionary {
    let mut output = Dictionary::new();
    if !catalog::CUE_COLOUR_NOTES.contains(&number) {
        output.insert(String::from("midiMinValue"), Value::Integer(0.into()));
        output.insert(String::from("midiMaxValue"), Value::Integer(127.into()));
    }
    output
}

/// Feedback with no control of its own, on the dedicated feedback channel.
fn root_outputs(addresses: &Addresses) -> Result<Vec<Value>> {
    let mut outputs = Vec::new();
    for root in catalog::ROOT_OUTPUTS {
        for deck in catalog::DECKS {
            let (channel, message_type, number) = root.address(deck);
            let key_path = root.key_path(deck);
            ensure!(
                !addresses.contains_key(&(channel, message_type, number)),
                "feedback address of {key_path} is an input: channel {channel}, type {message_type}, data {number}"
            );
            let mut output = Dictionary::new();
            output.insert(String::from("keyPath"), Value::String(key_path));
            output.insert(
                String::from("midiChannel"),
                Value::Integer(i64::from(channel).into()),
            );
            output.insert(
                String::from("midiData"),
                Value::Integer(i64::from(number).into()),
            );
            output.insert(
                String::from("midiMessageType"),
                Value::Integer(i64::from(message_type).into()),
            );
            output.insert(String::from("midiMinValue"), Value::Integer(0.into()));
            output.insert(String::from("midiMaxValue"), Value::Integer(127.into()));
            if root.continuous() {
                output.insert(
                    String::from("controlType"),
                    Value::String(String::from("control")),
                );
            }
            outputs.push(Value::Dictionary(output));
        }
    }
    Ok(outputs)
}

#[cfg(test)]
mod tests;
