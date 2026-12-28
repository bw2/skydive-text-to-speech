// Convert a Kokoro voice from JSON (rows "1" to "510" of 256 numbers) to the packed file that FluidAudio loads.
import Foundation

let input = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let rows = try JSONSerialization.jsonObject(with: input) as! [String: Any]
let numbers = (1...510).flatMap { (rows[String($0)] as! [NSNumber]).map(\.floatValue) }
precondition(numbers.count == 510 * 256)
try numbers.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
