// Small helpers over the Accessibility C API.
import ApplicationServices
import Foundation

enum AX {
  static func copy(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
  }
  static func string(_ el: AXUIElement, _ attr: String) -> String? { copy(el, attr) as? String }
  static func element(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
    guard let v = copy(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }
  static func settable(_ el: AXUIElement, _ attr: String) -> Bool {
    var s: DarwinBoolean = false
    return AXUIElementIsAttributeSettable(el, attr as CFString, &s) == .success && s.boolValue
  }
  @discardableResult
  static func set(_ el: AXUIElement, _ attr: String, _ v: CFTypeRef) -> Bool {
    AXUIElementSetAttributeValue(el, attr as CFString, v) == .success
  }
  static func actions(_ el: AXUIElement) -> [String] {
    var a: CFArray?
    guard AXUIElementCopyActionNames(el, &a) == .success else { return [] }
    return (a as? [String]) ?? []
  }
  /// Many attributes in one call. A missing attribute comes back as nil.
  static func batch(_ el: AXUIElement, _ attrs: [String]) -> [CFTypeRef?] {
    var out: CFArray?
    let err = AXUIElementCopyMultipleAttributeValues(el, attrs as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &out)
    guard err == .success, let arr = out as [AnyObject]?, arr.count == attrs.count else {
      return Array(repeating: nil, count: attrs.count)
    }
    return arr.map { v in
      if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }
      return v
    }
  }
  static func point(_ v: CFTypeRef?) -> CGPoint? {
    guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
    var p = CGPoint.zero
    return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
  }
  static func size(_ v: CFTypeRef?) -> CGSize? {
    guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
    var s = CGSize.zero
    return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
  }
  static func frame(_ el: AXUIElement) -> CGRect? {
    guard let p = point(copy(el, "AXPosition")), let s = size(copy(el, "AXSize")) else { return nil }
    return CGRect(origin: p, size: s)
  }
  static func isSecure(_ el: AXUIElement) -> Bool {
    // Only the subrole is read here, never the value.
    string(el, "AXSubrole") == "AXSecureTextField"
  }
}
