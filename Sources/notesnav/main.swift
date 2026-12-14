import AppKit

let args = Array(CommandLine.arguments.dropFirst())
Log.verbose = args.contains("--verbose")

if args.first == "selftest" { exit(selftest()) }

if args.first == "axdump" {
    var depth = 8
    if let i = args.firstIndex(of: "--depth"), i + 1 < args.count, let n = Int(args[i + 1]) { depth = n }
    exit(axdump(depth: depth))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
