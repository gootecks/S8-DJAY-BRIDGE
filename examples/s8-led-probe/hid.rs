use anyhow::{Context as _, bail};
use hidapi::{HidApi, HidDevice};
use s4mk3_hid_midi_bridge::device::S8;

const HID_INTERFACE: i32 = 5;

/// The S8 HID collection on interface 5, opened in shared mode like the recorder.
pub fn open() -> anyhow::Result<HidDevice> {
    let api = HidApi::new().context("initialize macOS-native HID access")?;
    let mut found = api
        .device_list()
        .filter(|info| S8.matches(info.vendor_id(), info.product_id()));
    let chosen = found.next().context("no S8 HID collection")?;
    if found.next().is_some()
        || chosen.interface_number() != HID_INTERFACE
        || chosen.usage_page() != 0xff01
        || chosen.usage() != 0
    {
        bail!("expected exactly one S8 HID collection, interface 5, usage ff01:0000");
    }
    println!(
        "device: interface {}, usage page 0x{:04x}, usage 0x{:04x}",
        chosen.interface_number(),
        chosen.usage_page(),
        chosen.usage()
    );
    api.open_path(chosen.path())
        .context("open S8 HID collection in shared mode")
}
