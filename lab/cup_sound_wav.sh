#!/bin/sh
# Renders the app's cup-drop sound (apps/iPhone/SoundCheck.swiftpm/CupSound.swift) to a WAV and plays it on the Mac.
# Usage: lab/cup_sound_wav.sh [out.wav]
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-/tmp/cup_sound.wav}
tmp=$(mktemp -d)
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
let sr = 44100.0
let s = CupSound.samples(sampleRate: sr)
var d = Data()
func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + s.count * 2)); d.append("WAVEfmt ".data(using: .ascii)!)
u32(16); u16(1); u16(1); u32(UInt32(sr)); u32(UInt32(sr) * 2); u16(2); u16(16)
d.append("data".data(using: .ascii)!); u32(UInt32(s.count * 2))
for v in s { u16(UInt16(bitPattern: Int16(max(-1, min(1, v)) * 32767))) }
try! d.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
SWIFT
xcrun swiftc -O "$here/apps/iPhone/SoundCheck.swiftpm/CupSound.swift" "$tmp/main.swift" -o "$tmp/cupwav"
"$tmp/cupwav" "$out"
rm -rf "$tmp"
echo "wrote $out"
afplay "$out"
