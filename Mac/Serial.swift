import Foundation
import IOKit

func usbPath(vendor: Int, product: Int) -> String? {
  var it: io_iterator_t = 0
  guard
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOSerialBSDClient"), &it)
      == 0
  else { return nil }
  defer { IOObjectRelease(it) }
  var paths = [String]()
  while true {
    let obj = IOIteratorNext(it)
    if obj == 0 { break }
    defer { IOObjectRelease(obj) }
    guard
      let path = IORegistryEntryCreateCFProperty(obj, "IOCalloutDevice" as CFString, nil, 0)?
        .takeRetainedValue() as? String, path.hasPrefix("/dev/cu.usbmodem")
    else { continue }
    func field(_ name: String) -> Int? {
      IORegistryEntrySearchCFProperty(
        obj, kIOServicePlane, name as CFString, nil,
        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? Int
    }
    if field("idVendor") == vendor && field("idProduct") == product { paths.append(path) }
  }
  return paths.count == 1 ? paths[0] : nil
}
