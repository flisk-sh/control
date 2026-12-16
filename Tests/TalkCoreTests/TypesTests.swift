import Testing
@testable import TalkCore
@Test func findsAnElementById() {
  let s = Screen(app: "A", bundleID: "a", window: "", elements: [Element(id: 2, role: "button", label: "Save")])
  #expect(s.element(2)?.label == "Save"); #expect(s.element(1) == nil)
}
