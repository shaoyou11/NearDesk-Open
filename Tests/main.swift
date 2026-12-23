import Foundation

precondition(frame(1, []) == [170, 1, 4, 238, 157])
var key = BindingData(mode: 1, bytes: [0, 0, 41, 0, 0, 0, 0, 0])
let start = key
let mediaKey = BindingData(mode: 2, bytes: [10])
var writes = 0
var ignore = false
let b = Board { op, p in
  precondition(Array(p.prefix(2)) == [1, 1])
  switch op {
  case 2:
    return frame(
      2, [1, 1] + (key.mode == 1 ? key.bytes : Array(repeating: 0, count: 8)) + [key.mode])
  case 3: return frame(3, [1, 1, key.bytes[0], 2])
  case 18, 19:
    writes += 1
    if !ignore { key = BindingData(mode: op - 17, bytes: Array(p.dropFirst(2))) }
    return frame(op, [1, 1, 119])
  default: fatalError()
  }
}
try b.change(0, start, mediaKey)
try b.change(0, mediaKey, start)
do {
  try b.change(0, mediaKey, start)
  fatalError()
} catch {}
precondition(writes == 2 && key == start)
ignore = true
do {
  try b.change(0, start, mediaKey)
  fatalError()
} catch {}
print("模拟改键、恢复、原值冲突、回读不符检测均通过")
