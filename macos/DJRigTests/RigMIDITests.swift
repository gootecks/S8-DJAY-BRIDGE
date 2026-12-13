@testable import DJRig
import XCTest

final class RigMIDITests: XCTestCase {
    func testParsesNotesAndControllersWithOneBasedChannels() {
        XCTAssertEqual(
            RigMIDIMessage.parse([0x90, 64, 100]),
            RigMIDIMessage(kind: .note, channel: 1, number: 64, value: 100)
        )
        XCTAssertEqual(RigMIDIMessage.parse([0x90, 64, 0])?.value, 0)
        XCTAssertEqual(RigMIDIMessage.parse([0x8F, 10, 90])?.value, 0, "note-off is a release")
        XCTAssertEqual(RigMIDIMessage.parse([0xBF, 7, 33])?.address, "midi.16.cc.7")
        XCTAssertNil(RigMIDIMessage.parse([0xE0, 0, 0]))
        XCTAssertNil(RigMIDIMessage.parse([0x90, 200, 1]))
        XCTAssertNil(RigMIDIMessage.parse([0x90, 1]))
    }

    func testDecodesUniversalPacketWordsAndSkipsLongerPackets() {
        let words: [UInt32] = [
            0x2090_4064, // note on, ch1, 64, 100
            0x3016_0102, 0x0000_0000, // two-word sysex packet is skipped whole
            0x20B1_0705, // cc ch2
            0x2080_4000 // note off
        ]
        XCTAssertEqual(RigMIDIMessage.parse(words: words).map(\.address), [
            "midi.1.note.64", "midi.2.cc.7", "midi.1.note.64"
        ])
        XCTAssertEqual(RigMIDIMessage.parse(words: words).map(\.value), [100, 5, 0])
    }

    func testAddressBytesRoundTripAndRejectInvalidInput() {
        XCTAssertEqual(RigMIDIAddress.bytes(for: "midi.3.note.60", value: 127), [0x92, 60, 127])
        XCTAssertEqual(RigMIDIAddress.bytes(for: "midi.3.note.60", value: 0), [0x82, 60, 0])
        XCTAssertEqual(RigMIDIAddress.bytes(for: "midi.16.cc.127", value: 1), [0xBF, 127, 1])
        let invalid = ["midi.0.note.1", "midi.17.cc.1", "midi.1.cc.128", "midi.1.pc.1", "left.button.1", "midi.1.cc"]
        for address in invalid {
            XCTAssertNil(RigMIDIAddress.bytes(for: address, value: 1), address)
        }
        XCTAssertNil(RigMIDIAddress.bytes(for: "midi.1.cc.1", value: 128))
        XCTAssertNil(RigMIDIAddress.bytes(for: "midi.1.cc.1", value: -1))
    }

    func testPrimaryControllerAndOwnOutputEndpointsAreReserved() {
        let reserved = ["Traktor Kontrol S8", "Kontrol S8 MIDI Full", "S8 Bridge", "DJ Rig Controls", "NIHardwareAgent"]
        for name in reserved {
            XCTAssertNotNil(RigMIDISource(id: 1, name: name, isOnline: true).protectionReason, name)
        }
        XCTAssertNil(RigMIDISource(id: 2, name: "Launchpad X LPX MIDI Out", isOnline: true).protectionReason)
    }
}
