#!/usr/bin/env swift
// qfv-key: a throwaway Ed25519 key for `qfv update`, never the release's. It reads no Keychain and writes one file.
//
//   qfv-key <folder>    writes <folder>/private.txt, the base64 of a 32-byte seed, as Sparkle's
//                       `generate_appcast --ed-key-file` reads it, and prints the public key's base64, as
//                       `SUPublicEDKey` holds it in a bundle's Info.plist
//
// qfv-update compiles it into .build/verify/tools/ and runs it once for each run, into the run's scratch folder.
import CryptoKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: qfv-key <folder>\n".utf8))
    exit(64)
}
let key = Curve25519.Signing.PrivateKey()
let file = URL(fileURLWithPath: CommandLine.arguments[1]).appending(path: "private.txt")
do {
    try Data(key.rawRepresentation.base64EncodedString().utf8).write(to: file, options: .withoutOverwriting)
} catch {
    FileHandle.standardError.write(Data("qfv-key: \(error.localizedDescription)\n".utf8))
    exit(1)
}
print(key.publicKey.rawRepresentation.base64EncodedString())
