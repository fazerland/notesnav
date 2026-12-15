import AppKit

let args = Array(CommandLine.arguments.dropFirst())
Log.verbose = args.contains("--verbose")

if args.first == "selftest" { exit(selftest()) }

if args.first == "axdump" {
    var depth = 8
    if let i = args.firstIndex(of: "--depth"), i + 1 < args.count, let n = Int(args[i + 1]) { depth = n }
    // --app notes (default) or --app reminders
    let key = args.firstIndex(of: "--app").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "notes"
    guard let profile = profiles.first(where: { $0.key == key }) else {
        FileHandle.standardError.write(Data("unknown app \(key); use notes or reminders\n".utf8)); exit(64)
    }
    exit(axdump(depth: depth, profile: profile))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
