import AppKit

@MainActor func startApp() -> Never {
  let app = NSApplication.shared
  let controller = AppController()      // kept alive here: NSApplication only holds its delegate weakly
  app.delegate = controller
  app.run()
  withExtendedLifetime(controller) {}
  exit(0)
}

#if TESTING
if CommandLine.arguments.contains("--say") {
  // Parent 1 means macOS launched the app (`open --args`), which would hand our Accessibility permission to whoever asked.
  if getppid() == 1 { print("failed: --say only works when the program is run directly."); exit(1) }
  runCLI(CommandLine.arguments)
}
if let i = CommandLine.arguments.firstIndex(of: "--remote-test"), i + 1 < CommandLine.arguments.count, getppid() != 1 {
  runRemoteTest(CommandLine.arguments[i + 1])
}
#endif
MainActor.assumeIsolated { startApp() }
