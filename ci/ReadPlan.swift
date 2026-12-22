import Foundation

@main
struct ReadPlan {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3, let ticks = Int64(args[1]), let scale = Int32(args[2]),
              let plan = ClipPlan(ticks: ticks, timescale: scale) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for part in plan { print(part.start, part.duration, part.fileName) }
    }
}
