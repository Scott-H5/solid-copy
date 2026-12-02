// Checks SHA256.swift against the published test vectors (FIPS 180-4) and,
// on the Mac, against CryptoKit for many lengths, including the padding
// edges (55, 56, 63, 64 bytes). Nothing is written to disk.
import CryptoKit
import Foundation

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }

check(SHA256.hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "empty input")
check(SHA256.hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "\"abc\"")
check(SHA256.hex(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))
      == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1", "two-block message")

var mismatches = 0
for length in 0...300 {
    let bytes = (0..<length).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ length) }
    let data = Data(bytes)
    let expected = CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    if SHA256.hex(data) != expected { mismatches += 1; print("mismatch at length", length) }
}
check(mismatches == 0, "matches CryptoKit for every length from 0 to 300 bytes")
