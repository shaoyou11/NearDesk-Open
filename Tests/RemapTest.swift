import Foundation

@main struct MapTest {
  static func main() throws {
    let service = "10001 UserKeyMapping   "
    let empty = try HIDMap.parse(service + "(null)")
    precondition(empty.isEmpty)
    let saved = try HIDMap.parse(
      service
        + "({ HIDKeyboardModifierMappingDst = 30064771182; HIDKeyboardModifierMappingSrc = 30064771181; })"
    )
    precondition(saved == [30_064_771_181: 30_064_771_182])
    precondition((try? HIDMap.parse(service + "(null)" + service + "(null)")) == nil)
    precondition(
      HIDMap.usage(BindingData(mode: 1, bytes: [8, 0, 6, 0, 0, 0, 0, 0])) == 0x7_0000_0006)
    precondition(HIDMap.usage(BindingData(mode: 1, bytes: [8, 0, 6, 7, 0, 0, 0, 0])) == nil)
    precondition(HIDMap.usage(BindingData(mode: 2, bytes: [1])) == 0xc_0000_00e9)
    print("蓝牙映射校验通过")
  }
}
