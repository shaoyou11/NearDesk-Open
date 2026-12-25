import Foundation

enum Action { case lock, wake, none }
// Only a real home -> away transition qualifies. A cold start with no phone is not a departure.
struct AwayRelock {
  private var departed = false
  // A repeat lock cannot turn a manual/remote lock into an automatic return.
  private(set) var permitsReturn = false
  mutating func revokeReturn() { permitsReturn = false }
  private var since: Double?
  private var previous: Double?
  mutating func restart() { since = nil; previous = nil }

  mutating func evaluate(_ d: Detector, wasHome: Bool, sample a: [Int], now: Double,
    options o: Options, testing: Bool, unlocked: @autoclosure () -> Bool,
    busy: @autoclosure () -> Bool, idle: @autoclosure () -> Double
  ) -> Bool {
    guard d.away, !d.home, o.enabled, o.lock, !testing, a.count == 6,
          a[0] == 2, a[1] == 1, (0..<12000).contains(a[4]), a[3] >= 0 else {
      self = AwayRelock()
      return false
    }
    if wasHome {
      departed = true
      permitsReturn = unlocked()
      restart()
      return false
    }
    guard departed, o.relocks, d.near.isEmpty, d.displayHits.isEmpty, d.earlyRequest == nil,
      d.boostUntil <= now, a[3] >= 5000 || ((-110 ... -1).contains(a[2]) && a[2] < o.far),
      unlocked(), !busy()
    else { restart(); return false }
    if let previous, !(0...4).contains(now - previous) { since = nil }
    previous = now
    if since == nil { since = now }
    let duration = Double(o.relockMinutes * 60)
    guard now - (since ?? now) >= duration, idle() >= max(duration, Double(o.idle)) else { return false }
    restart()
    return true
  }
}

struct Detector {
  var home = false, away = false
  var lastGood = 0.0
  var lastCount = -1
  var departureSamples: [(time: Double, level: Int)] = []
  var fadingSince: Double?
  var reboundBase: Double?
  var nearbyHits = [Double]()
  var deskHits = [Double]()
  var weakSince: Double?
  var near = [Double]()
  // Screen-only samples never contribute to the seated or unlock counters.
  var displayHits = [Double]()
  var earlyRequest: Double?
  var boostUntil = 0.0
  mutating func stopBoost() {
    if boostUntil > 0 { near.removeAll() }
    boostUntil = 0
  }
  var status = "等待 C3"

  func canSleepAfterLock(_ o: Options, elapsed: Double, idle: Double) -> Bool {
    o.enabled && o.lock && o.sleepsOnDeparture && away && !home && earlyRequest == nil
      && near.isEmpty && displayHits.isEmpty && elapsed >= 0 && elapsed < 3
      && idle > elapsed && idle >= Double(o.idle)
  }

  mutating func step(
    _ line: String, now: Double, idle: Double, locked: Bool, options o: Options = Options()
  ) -> Action {
    let parts = line.split(separator: " ")
    let a = parts.dropFirst().compactMap { Int($0) }
    guard parts.first == "DESK1", a.count == 6 else { return .none }
    return step(a, now: now, idle: idle, locked: locked, options: o)
  }
  mutating func step(
    _ a: [Int], now: Double, idle: @autoclosure () -> Double, locked: @autoclosure () -> Bool,
    options o: Options
  ) -> Action {
    guard a[0] == 2, a[1] == 1, a[4] < 12000 else {
      self = Detector()
      status = a[0] == 0 ? "未绑定 iPhone" : a[0] == 1 ? "请在 iPhone 配对" : "扫描暂停，已停止判断"
      return .none
    }
    let r = a[2]
    let fresh = a[3] < 5000
    let burst = lastCount >= 0 && a[5] - lastCount >= 2 && a[3] < 650
    let newHit = a[5] != lastCount
    lastCount = a[5]
    if let start = earlyRequest, now - start > 45, near.allSatisfy({ now - $0 > 15 }),
      displayHits.allSatisfy({ now - $0 > 15 }) {
      earlyRequest = nil
    }
    let boosting = o.smart && away && o.wake && now < boostUntil
    if !boosting { stopBoost() }
    let seated = away && o.wake && (!o.quick || boosting)
    let needed = seated ? max(3, o.hits) : o.hits
    if seated {
      displayHits.removeAll { now - $0 > 6 }
      if a[3] >= 1500 || r < o.displayLevel || r >= 0 {
        displayHits.removeAll()
      } else if newHit {
        if displayHits.count >= o.displayCount { displayHits.removeFirst() }
        displayHits.append(now)
      }
      near.removeAll { now - $0 > 6 }
      if a[3] >= 1500 || r < max(o.near, -62) || r >= 0 {
        near.removeAll()
      } else if newHit {
        near.append(now)
      }
    } else {
      displayHits.removeAll()
      near = near.filter { now - $0 < 15 }
      if fresh && newHit && r >= o.near && r < 0 { near.append(now) }
    }
    // Additional reports can start a fresh streak earlier, but cannot shorten its observation span.
    let sustained = !boosting || (newHit && now - (near.first ?? now) >= Double(needed - 1))
    if !home && near.count >= needed && sustained {
      boostUntil = 0
      home = true
      lastGood = now
      weakSince = nil
      nearbyHits = []
      deskHits = []
      let wake = away && earlyRequest == nil
      earlyRequest = nil
      displayHits.removeAll()
      away = false
      status = "在工位"
      return o.wake && wake && locked() ? .wake : .none
    }
    if seated, newHit, displayHits.count == o.displayCount, earlyRequest == nil, locked() {
      earlyRequest = now
      status = "已靠近 · 等待在座确认"
      return .wake
    }
    // A fresh strong signal may wake the display, but never arms the next lock.
    if away, o.wake, o.quick, newHit, a[3] < 1200, r < 0, r >= o.near,
      r >= o.near + 4 || burst || near.filter({ now - $0 < 4 }).count >= 2,
      earlyRequest == nil, locked()
    {
      earlyRequest = now
      status = "已靠近 · 等待在座确认"
      return .wake
    }
    if home {
      // A single stronger packet should not restart a long nearby timeout.
      nearbyHits.removeAll { now - $0 > 8 }
      deskHits.removeAll { now - $0 > 5 }
      if fresh && newHit && r < 0 {
        let stamp = now - Double(a[3]) / 1000
        if r >= o.near { departureSamples.removeAll() }
        departureSamples.append((stamp, r))
        departureSamples.removeAll { stamp - $0.time > 16 }
        // Keep the real deadline for immediate fallback if the phone returns or the option is disabled.
        if r >= o.far {
          let isolated = o.filtersRebound && o.delay <= 20 && r <= o.far + 2 && r < o.near
            && fadingSince.map { stamp - $0 <= 30 } == true && reboundBase == nil
          reboundBase = isolated ? lastGood : nil
          fadingSince = nil
          lastGood = stamp
        } else if let first = departureSamples.first, first.level >= o.near,
          stamp - first.time >= 4, r <= first.level - 10,
          departureSamples.suffix(2).allSatisfy({ $0.level < o.far }) {
          fadingSince = first.time
        }
        if r >= max(-100, o.far - 9) { nearbyHits.append(stamp) }
        if r < o.far && weakSince == nil { weakSince = lastGood }
        if r >= o.near {
          deskHits.append(stamp)
          if deskHits.count >= 3 { weakSince = nil }
        }
      }
      let grace =
        o.nearby > o.delay && weakSince != nil && nearbyHits.count >= 3 && deskHits.isEmpty
      let normalDeadline = lastGood + Double(o.delay)
      let nearbyDeadline = (weakSince ?? lastGood) + Double(o.nearby)
      var deadline = grace ? nearbyDeadline : normalDeadline
      let silent = a[3] >= o.lossSeconds * 1000
      if !grace && o.delay <= 20 && o.filtersRebound, let base = reboundBase,
        silent || (fresh && r < o.far) {
        deadline = min(deadline, max(base + Double(o.delay), lastGood + Double(o.lossSeconds)))
      }
      // Require a real near-to-weak transition followed by radio silence.
      // Preserve longer user delays, nearby grace and the keyboard idle gate.
      // Sparse fades may contain one borderline reading between three weak samples.
      let tail = departureSamples.suffix(4)
      let sparseFade = tail.count == 4 && (tail.first?.level ?? 0) < o.far
        && tail.allSatisfy { $0.level <= o.far + 3 }
        && tail.suffix(2).allSatisfy { $0.level < o.far }
        && (tail.last?.time ?? 0) - (tail.first?.time ?? 0) >= 6
      if !grace, o.delay <= 20, silent, let first = departureSamples.first,
        let last = departureSamples.last, first.level >= o.near,
        last.level <= first.level - 10, last.time - first.time >= 4,
        departureSamples.suffix(3).count == 3,
        sparseFade || departureSamples.suffix(3).allSatisfy({ $0.level < o.far })
      {
        deadline = min(deadline, max(first.time + 12, last.time + Double(o.lossSeconds)))
      }
      if now >= deadline && idle() >= Double(o.idle) {
        departureSamples.removeAll()
        home = false
        fadingSince = nil
        reboundBase = nil
        away = true
        earlyRequest = nil
        near = []
        status = "已离开"
        return locked() || !o.lock ? .none : .lock
      }
      let remaining = Int(ceil(deadline - now))
      if remaining <= 0 {
        status = "正在操作，暂缓锁屏"
      } else if grace && now - (weakSince ?? now) >= 6 {
        status = "手机在附近 · \(remaining) 秒后锁屏"
      } else if now - lastGood < 6 {
        status = "在工位"
      } else {
        status = "离开确认中 · \(remaining) 秒"
      }
    } else {
      status =
        seated && !near.isEmpty
        ? "等待坐稳 · \(near.count)/\(needed)" : away ? "已离开" : "等待靠近 · \(near.count)/\(o.hits)"
    }
    return .none
  }
}
