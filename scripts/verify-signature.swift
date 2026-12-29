import CryptoKit
import Foundation

// Only public material reaches this process. Check signatures with the
// public key that ships with OpenNotes, not a second copy of a secret.
let args = CommandLine.arguments
guard args.count == 5,
      let raw = Data(base64Encoded: args[1]),
      let signature = Data(base64Encoded: args[2]),
      let count = Int(args[3]), count > 0 else { exit(2) }
let bytes = try Data(contentsOf: URL(fileURLWithPath: args[4]), options: .mappedIfSafe)
let key = try Curve25519.Signing.PublicKey(rawRepresentation: raw)
guard count <= bytes.count, key.isValidSignature(signature, for: bytes.prefix(count)) else {
    print("签名与应用中的公钥不匹配")
    exit(1)
}
