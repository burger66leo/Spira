import Foundation
import CryptoKit

// Independent verification of the final archive with the App's embedded public key.
let arguments = CommandLine.arguments
if arguments.count != 4 { exit(2) }
do {
    guard let keyData = Data(base64Encoded: arguments[1]),
          let signature = Data(base64Encoded: arguments[2]) else { exit(2) }
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
    let archive = try Data(contentsOf: URL(fileURLWithPath: arguments[3]), options: .mappedIfSafe)
    exit(key.isValidSignature(signature, for: archive) ? 0 : 1)
} catch { exit(1) }
