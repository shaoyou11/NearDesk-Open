import Foundation

@main enum ReportChecks {
  static func main() {
    let midnight = ISO8601DateFormatter().date(from: "2026-12-28T00:00:00+08:00")!
    func at(_ seconds: Int) -> Date { midnight.addingTimeInterval(Double(seconds)) }
    func mark(_ t: Int, _ title: String) -> Moment { Moment(date: at(t), title: title, icon: "") }
    var d = Desk()
    d.stamp = at(86400 + 5400)
    d.events = [
      mark(-3600, "在工位"), mark(1800, "已离开"), mark(1801, "Mac 已锁定"),
      mark(1802, "远程锁屏已确认"), mark(2700, "回到工位"), mark(2800, "确认在座"),
      mark(3600, "已暂停"), mark(86400, "已离开"), mark(86400 + 1800, "在工位"),
    ].reversed()
    func report(_ seconds: Int, weekly: Bool = false) -> ReportPeriod {
      ReportPeriod(d, date: at(seconds), weekly: weekly, now: at(200000))
    }
    precondition(report(-1).total == 3600 && report(-1, weekly: true).total == 3600)
    let day = report(0)
    precondition(day.today.locks == 1 && day.departures == 1 && day.total == 2700)
    precondition(day.today.data.longest?.duration == 1800 && day.today.data.awayTime == 900)
    precondition(report(86400).total == 3600 && report(86400).departures == 0)
    let week = report(0, weekly: true)
    precondition(week.days.first?.id == midnight && week.days.last?.id == at(6 * 86400))
    precondition(week.total == 6300 && week.recorded.count == 2 && week.average == 3150)
    precondition(week.longest?.id == at(86400) && week.end == d.stamp)
    precondition(report(2 * 86400).recorded.isEmpty)
    let month = ReportPeriod(d, date: at(0), mode: .month, now: at(200000))
    precondition(month.days.count == 31 && month.days.first?.id == at(-27 * 86400))
    precondition(month.end == d.stamp && month.today.id == midnight)
    precondition(month.total == 9900 && month.recorded.count == 3 && month.average == 3300)
    precondition(month.longestSession?.duration == 5400 && month.departures == 1)
    let leap = ISO8601DateFormatter().date(from: "2028-02-29T23:59:00+08:00")!
    precondition(ReportPeriod.month(leap).count == 29)
    precondition(ReportPeriod.month(leap.addingTimeInterval(60)).count == 31)
    let year = at(4 * 86400)
    d.stamp = year.addingTimeInterval(1800)
    d.events = [mark(4 * 86400 - 1800, "在工位")]
    for offset in [-1.0, 0] {
      let edge = ReportPeriod(d, date: year.addingTimeInterval(offset), mode: .month, now: d.stamp)
      precondition(edge.recorded.count == 1 && edge.total == 1800)
      precondition(edge.longestSession?.duration == 1800)
    }
    d.events = []
    precondition(ReportPeriod(d, date: year, mode: .month).recorded.isEmpty)
    precondition(report(0, weekly: true).average == 0 && report(0).today.data.arrival == nil)
    print("Report OK")
  }
}
