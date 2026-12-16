import TalkCore

func typesTests() async {
  await test("finds an element by id") {
    let s = Screen(app: "A", bundleID: "a", window: "", elements: [Element(id: 2, role: "button", label: "Save")])
    equal(s.element(2)?.label, "Save")
    expect(s.element(1) == nil)
  }
}
