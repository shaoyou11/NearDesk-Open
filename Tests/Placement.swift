import AppKit

@main struct LayoutTests {
  static func main() {
    do {
      let a = CGRect(x: 0, y: 0, width: 1920, height: 1080)
      for s in [Side.left, .right, .above, .below] {
        for d in [-8000, 0, 40, 8000] {
          precondition(valid([a, place(a, CGSize(width: 900, height: 1500), s, CGFloat(d))]))
        }
      }
      precondition(
        !valid([a, a]) && !valid([a, a.offsetBy(dx: 2000, dy: 0)])
          && valid([a, a.offsetBy(dx: 1920, dy: 0), a.offsetBy(dx: -1920, dy: 0)]))
      print("19 tests OK")
      exit(0)
    }
  }
}
