import AppKit

@MainActor func startApp() -> Never {
  let app = NSApplication.shared
  let controller = AppController()      // kept alive here: NSApplication only holds its delegate weakly
  app.delegate = controller
  app.run()
  withExtendedLifetime(controller) {}
  exit(0)
}

if CommandLine.arguments.contains("--say") {
  runCLI(CommandLine.arguments)
} else {
  MainActor.assumeIsolated { startApp() }
}
