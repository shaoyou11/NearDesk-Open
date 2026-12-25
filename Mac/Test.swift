import Foundation

@main struct Tests {
  static func main() {
    do {
      var mode = Options()
      precondition(!mode.smart)
      mode.smartReturn = true
      var fast = Detector()
      fast.away = true
      fast.earlyRequest = 0
      fast.boostUntil = 12
      func hit(_ t: Double, _ count: Int, _ level: Int = -55, _ age: Int = 0) {
        _ = fast.step([2, 1, level, age, 0, count], now: t, idle: 60, locked: true, options: mode)
      }
      hit(0, 1); hit(0.25, 2); hit(0.5, 3)
      precondition(!fast.home)
      hit(0.75, 4, -64)
      precondition(fast.near.isEmpty)
      hit(1, 5); hit(1.5, 6); hit(2, 7, -55, 1500)
      precondition(fast.near.isEmpty)
      hit(2.25, 8); hit(2.5, 9); hit(4.25, 9)
      precondition(!fast.home)
      var partial = fast
      hit(4.5, 10)
      precondition(fast.home && fast.boostUntil == 0)
      fast = partial
      mode.smartReturn = false
      hit(4.5, 10)
      precondition(!fast.home && fast.near.count == 1)
      partial.boostUntil = 4.4
      fast = partial
      mode.smartReturn = true
      hit(4.5, 10)
      precondition(!fast.home && fast.near.count == 1)
    }
    var d = Detector()
    func feed(_ t: Int, _ age: Int = 0, _ idle: Int = 60, _ locked: Bool = false, _ radio: Int = 0)
      -> Action
    {
      d.step(
        "DESK1 2 1 -60 \(age) \(radio) \(t)", now: Double(t), idle: Double(idle), locked: locked)
    }
    for i in 1...3 { precondition(feed(i) == .none) }
    precondition(d.home)
    precondition(feed(22, 19000) == .none)
    precondition(feed(23, 20000, 0) == .none)
    precondition(feed(24, 21000) == .lock)
    precondition(feed(52, 49000) == .none)
    precondition(feed(53, 0, 60, true) == .none)
    precondition(d.away && !d.home)
    precondition(feed(54, 0, 60, true) == .wake)
    precondition(d.away && !d.home)
    precondition(feed(55, 0, 60, true) == .none && d.home)
    precondition(feed(56, 0, 60, true) == .none)
    precondition(feed(105, 49000, 60, false, 45000) == .none)
    precondition(!d.home)
    // A missing phone before arrival and repeated old samples never arm locking.
    precondition(feed(110, 90000) == .none)
    for i in 0...15 {
      precondition(
        d.step("DESK1 2 1 -55 200 12 111", now: Double(111 + i), idle: 90, locked: false) == .none)
    }
    precondition(!d.home)
    for i in 130...132 { precondition(feed(i) == .none) }
    precondition(d.home)
    precondition(feed(138, 0, 90, true) == .none)
    precondition(feed(190, 52000, 90, true) == .none)
    precondition(d.away)
    precondition(d.step("DESK1 2 0 -71 99999 99999 190", now: 192, idle: 90, locked: true) == .none)
    precondition(!d.away && !d.home)
    var o = Options()
    o.hits = 2
    o.lock = false
    o.wake = false
    o.delay = 10
    o.idle = 5
    var x = Detector()
    for i in [1, 2, 13, 14, 15] {
      let a = x.step(
        "DESK1 2 1 -60 \(i==13 ? 11000 : 0) 0 \(i)", now: Double(i), idle: 6, locked: i > 13,
        options: o)
      precondition(a == .none)
      if i == 13 { precondition(x.away) }
    }
    precondition(x.home)
    for quick in [true, false] {
      var opts = Options()
      opts.earlyWake = quick
      var sample = Detector()
      sample.away = true
      var wakes = [Int]()
      for t in 1...4 {
        if sample.step(
          [2, 1, -55, 120, 2, t], now: Double(t), idle: 50, locked: true, options: opts) == .wake
        {
          wakes.append(t)
        }
      }
      precondition(wakes == (quick ? [1] : [2]))
      print(quick ? "提前亮屏" : "标准亮屏", wakes)
    }
    var quickMode = Options()
    quickMode.earlyWake = true
    var seated = Detector()
    seated.away = true
    for (t, r) in [-67, -66, -64, -63, -55, -58, -67, -59, -56, -57].enumerated() {
      let result = seated.step(
        [2, 1, r, 10, 0, t], now: Double(t), idle: 60, locked: true, options: Options())
      precondition(result == (t == 3 ? .wake : .none))
      precondition(seated.home == (t == 9))
    }
    print("二次亮屏与严格回座确认独立")
    for (r, age, count, time) in [
      (-66, 0, 2, 2), (-65, 1500, 2, 2), (-65, 200, 1, 2), (-65, 0, 2, 8),
    ] {
      var probe = Detector()
      probe.away = true
      precondition(
        probe.step([2, 1, -65, 0, 0, 1], now: 1, idle: 60, locked: true, options: Options())
          == .none)
      precondition(
        probe.step(
          [2, 1, r, age, 0, count], now: Double(time), idle: 60, locked: true, options: Options())
          == .none)
      precondition(probe.away && !probe.home)
    }
    var boundary = Detector()
    boundary.away = true
    for (i, r) in [-65, -65, -65, -63, -62, -62, -62].enumerated() {
      let a = boundary.step(
        [2, 1, r, 0, 0, i], now: Double(i), idle: 60, locked: true, options: Options())
      precondition(a == (i == 1 ? .wake : .none))
      precondition(boundary.home == (i == 6))
    }
    var y = Detector()
    y.away = true
    for (t, r) in [-80, -67, -66, -56].enumerated() {
      let result = y.step(
        [2, 1, r, 10, 0, t], now: Double(t), idle: 60, locked: true, options: quickMode)
      precondition(result == (t == 2 ? .wake : .none))
    }
    var z = Detector()
    z.away = true
    precondition(
      z.step([2, 1, -41, 2200, 0, 1], now: 1, idle: 60, locked: true, options: Options()) == .none)
    precondition(
      z.step([2, 1, -41, 40, 0, 2], now: 2, idle: 60, locked: false, options: Options()) == .none)
    // Reproduce a sparse departure and a late single rebound at the departure threshold.
    do {
      func replay(_ readings: [Int: Int], filter: Bool = true, idle: Double = 60,
        delay: Int = 20, loss: Int = 3, grace: Int = 0) -> Int? {
        var d = Detector()
        d.home = true
        var o = Options()
        o.ignoreWeakRebound = filter
        o.delay = delay
        o.lossConfirmation = loss
        o.nearbySeconds = grace
        var sample = 0
        for t in 0...55 {
          if readings[t] != nil { sample = t }
          if d.step([2, 1, readings[sample]!, (t-sample)*1000, 0, sample], now: Double(t),
            idle: idle, locked: false, options: o) == .lock { return t }
        }
        return nil
      }
      let fade = [0: -54, 1: -71, 2: -73, 3: -80, 4: -76, 5: -84, 14: -81]
      precondition(replay(fade) == 17)
      precondition(replay(fade, loss: 6) == 20)
      precondition(replay(fade, idle: 1) == nil)
      precondition(replay(fade, delay: 45) == 49)
      var rebound = [0: -55, 2: -73, 4: -82, 6: -83, 18: -79, 19: -86]
      precondition(replay(rebound) == 22)
      precondition(replay(rebound, filter: false) == 38)
      precondition(replay(rebound, delay: 30) == 48)
      precondition(replay(rebound, idle: 2) == nil)
      rebound[19] = -78
      precondition(replay(rebound) == 39)
      rebound[19] = -54
      precondition(replay(rebound) == 39)
      rebound[18] = -74
      rebound[19] = -85
      precondition(replay(rebound) == 38)
      rebound[18] = -79
      rebound[20] = -82
      precondition(replay(rebound, grace: 180) == 27)
      print("离座衰减、回升过滤开关、持续回升、键鼠与短暂离座保护通过")
    }
    var repeated = Detector()
    repeated.home = true
    for t in 0...20 {
      let action = repeated.step(
        [2, 1, -52, t * 1000, 1, 12], now: Double(t), idle: 16, locked: false, options: Options())
      precondition(action == (t == 20 ? .lock : .none))
    }
    var burst = Detector()
    burst.away = true
    burst.lastCount = 10
    precondition(
      burst.step([2, 1, -67, 100, 1, 13], now: 1, idle: 60, locked: true, options: quickMode)
        == .wake)
    precondition(!burst.home)
    for duration in [0, 60, 120, 180, 300] {
      var settings = Options()
      settings.nearbySeconds = duration
      var water = Detector()
      water.home = true
      let deadline = max(duration, settings.delay)
      for t in 1...deadline {
        let r = duration > 0 && t % 7 == 0 ? -78 : -82
        let result = water.step(
          [2, 1, r, 0, 1, t], now: Double(t), idle: 90, locked: false, options: settings)
        precondition(result == (t == deadline ? .lock : .none))
      }
    }
    for scenario in ["leave", "legacy", "idle", "radio", "return", "long", "flat", "grace"] {
      var departing = Detector()
      var options = Options()
      options.nearbySeconds = scenario == "grace" ? 180 : 0
      if scenario == "legacy" { options.lossConfirmation = 6 }
      if scenario == "long" { options.delay = 45 }
      departing.home = true
      for t in 0...15 {
        let levels = [-63, -79, -74, -69, -76, -81, -83, -82]
        let returns = scenario == "return" && t >= 10
        let level = returns ? -58 : scenario == "flat" ? -82 : levels[min(7,t)]
        let result = departing.step(
          [2, 1, level, returns ? 0 : max(0,t-7)*1000, scenario == "radio" && t >= 12 ? 12000 : 0,
           returns ? t : min(t,7)], now: Double(t), idle: scenario == "idle" ? 1 : 60,
          locked: false, options: options)
        // At t=14 the third most recent nearby packet ages out of the 8 s window.
        let deadline = ["leave": 12, "legacy": 13, "grace": 14][scenario]
        precondition(result == (t == deadline ? .lock : .none))
      }
    }
    var sleep = Detector()
    sleep.away = true
    var policy = Options()
    func maySleep(_ elapsed: Double = 1, _ idle: Double = 60) -> Bool {
      sleep.canSleepAfterLock(policy, elapsed: elapsed, idle: idle)
    }
    precondition(maySleep() && !maySleep(1, 0.5) && !maySleep(4))
    policy.sleepAfterLock = false
    precondition(!maySleep())
    policy.sleepAfterLock = true
    sleep.earlyRequest = 1
    precondition(!maySleep())
    sleep.earlyRequest = nil
    sleep.near = [1]
    precondition(!maySleep())
    var missing = Detector()
    missing.home = true
    for t in 1...20 {
      let result = missing.step(
        [2, 1, -82, t <= 10 ? 0 : (t - 10) * 1000, 1, min(t, 10)], now: Double(t), idle: 90,
        locked: false, options: Options())
      precondition(result == (t == 20 ? .lock : .none))
    }
    var back = Detector()
    back.home = true
    for t in 1...210 {
      let r = t < 105 ? -81 : -60
      precondition(
        back.step([2, 1, r, 0, 1, t], now: Double(t), idle: 90, locked: false, options: Options())
          == .none)
    }
    precondition(back.home)
    print("短暂离座、超时、信号消失和返回测试通过")
    do {
      var o = Options()
      precondition(o.relocks && o.relockMinutes == 5)
      o.awayIdleMinutes = 1
      var d = Detector()
      d.away = true
      var relock = AwayRelock()
      func check(_ t: Int, departed: Bool = false, busy: Bool = false, idle: Double = 400,
                 locked: Bool = false, test: Bool = false, signal: Int? = nil, lost: Bool = false) -> Bool {
        relock.evaluate(d, wasHome: departed,
          sample: [2,1,signal ?? -54,signal == nil ? 80000 : 100,lost ? 12000 : 1,t],
          now: Double(t), options: o, testing: test, unlocked: !locked, busy: busy, idle: idle)
      }
      for t in 0...100 { precondition(!check(t)) } // startup without phone
      precondition(!check(101, departed: true) && relock.permitsReturn)
      for t in 102...300 { precondition(!check(t, locked: true)) }
      for t in 301...500 { precondition(!check(t, busy: t < 450 || t > 459)) }
      for t in 501...560 { precondition(!check(t)) }
      precondition(!check(561, idle: 4))
      precondition(!check(562, signal: -73))
      for t in 563...622 { precondition(!check(t)) }
      precondition(check(623))
      relock.revokeReturn()
      for t in 624...683 { precondition(!check(t)) }
      precondition(check(684) && !relock.permitsReturn)
      for t in 685...740 { precondition(!check(t)) }
      precondition(!check(755)) // no catch-up on a sample gap
      for t in 756...840 { precondition(!check(t, lost: t == 790)) }
      precondition(!check(841, departed: true, locked: true) && !relock.permitsReturn)
      o.awayRelock = false
      for t in 842...920 { precondition(!check(t)) }
      o.awayRelock = true
      o.idle = 180
      for t in 921...1000 { precondition(!check(t, idle: 100)) }
      d.near = [1000]
      precondition(!check(1001))
      d.near = []
      for t in 1002...1100 { precondition(!check(t, test: t == 1050)) }
      d.home = true; d.away = false
      for t in 1101...1200 { precondition(!check(t)) }
      print("离座重锁、远程重连、输入保护、手动锁定、暂停与断流测试通过")
    }
    print("OK")
  }
}
