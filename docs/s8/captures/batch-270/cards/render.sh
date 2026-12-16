#!/bin/bash
# Usage: render.sh OUTPUT_DIR SNAPSHOT.json [...] after building S8Preview.
# Link only its S8Views objects. No live deck reader, bridge or device access.
set -euo pipefail
if (($# < 2)); then
    echo "Usage: $0 OUTPUT_DIR SNAPSHOT.json [...]" >&2
    exit 2
fi
out=$1
shift
bin=${S8_BIN:-$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/macos/.build/debug}
objects=("$bin/S8Views.o")
if [[ ! -f ${objects[0]} ]]; then
    objects=("$bin"/S8Views.build/*.swift.o)
    bin=$bin/Modules
fi
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" << 'SWIFT'
import Foundation
import S8Views

struct Panel: Decodable {
    struct List: Decodable {
        struct Row: Decodable { let id, title, subtitle: String }
        let source: String
        let rows: [Row]
        let selection: Int?
        let message: String?
    }
    let side: String?
    let page: RigPage?
    let deck: DeckSnapshot
    let partner, physicalPartner: DeckSnapshot?
    let list: List?
    let layout: RigPageLayout?
    let background: String?
}

let args = CommandLine.arguments
let json = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let decoder = JSONDecoder()
let panel = try? decoder.decode(DeckSnapshot.self, from: json)
let fixture: Panel
if let panel {
    fixture = Panel(side: nil, page: .deck, deck: panel, partner: nil,
                    physicalPartner: nil, list: nil, layout: nil, background: nil)
} else {
    fixture = try decoder.decode(Panel.self, from: json)
}
let side: PanelSide
switch fixture.side ?? ([1, 3].contains(fixture.deck.deck) ? "left" : "right") {
case "left": side = .left
case "right": side = .right
default: throw CocoaError(.fileReadCorruptFile)
}
let list = fixture.list.map { slice in
    let rows = slice.rows.map { RigListRow(id: $0.id, title: $0.title, subtitle: $0.subtitle) }
    return RigList(source: slice.source, rows: rows, selection: slice.selection, message: slice.message)
}
var layout = fixture.layout ?? .standard
layout.showBackground = fixture.background
var input = RigPageInput(page: fixture.page ?? .deck, deck: fixture.deck,
                         partner: fixture.partner, list: list, layout: layout)
input.physicalPartner = fixture.physicalPartner
guard let record = S8Record.make(panel: side, bitmap: RigPageRenderer.render(input)) else {
    throw CocoaError(.fileWriteUnknown)
}
try record.write(to: URL(fileURLWithPath: args[2]), options: .atomic)
var literal = S8Frame.header(screen: side) + [0, 0, 0xff, 0]
literal.append(contentsOf: record.dropFirst(S8Record.headerSize))
literal += S8Frame.footer(screen: side)
guard let pixels = S8Frame.decodeLiteral(literal),
      pixels.writePNG(to: URL(fileURLWithPath: args[3])) else { throw CocoaError(.fileWriteUnknown) }
SWIFT
swiftc -package-name macos -I "$bin" "$tmp/main.swift" "${objects[@]}" -o "$tmp/render"
for file in "$@"; do
    stem=$out/$(basename "$file" .json)
    "$tmp/render" "$file" "$stem.s8fr" "$tmp/pixels.png"
    pngquant --force --output "$stem.png" -- "$tmp/pixels.png"
done
