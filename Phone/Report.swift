import Photos
import SwiftUI

struct ReportEntry: View {
  let desk: Desk
  @Binding var selection: String?
  @Binding var filter: Int
  let classic: Bool
  let tint: Color
  let haptics: Bool
  @State private var open = false
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Namespace private var zoom

  var body: some View {
    Button {
      open = true
    } label: {
      Text("工位报告  ›").font(.subheadline.weight(.semibold)).lineLimit(1)
        .padding(.horizontal, 15).frame(height: 38)
        .background(
          classic ? Color(uiColor: .secondarySystemGroupedBackground) : Journal.mint, in: Capsule()
        )
        .foregroundStyle(classic ? tint : reportGreen).frame(minHeight: 44)
    }.buttonStyle(Press()).matchedTransitionSource(id: "report", in: zoom)
      .fullScreenCover(isPresented: $open) {
        let focus =
          desk.events.first { SecurityPlan.key($0.date) == selection }?.date
          ?? (selection == nil && !classic ? desk.events.first?.date : nil) ?? Date()
        let page = ReportScreen(
          desk: desk, focus: focus, classic: classic, tint: tint, haptics: haptics
        ) {
          selection = SecurityPlan.key($0)
          filter = 0
          open = false
        }
        if quiet { page } else { page.navigationTransition(.zoom(sourceID: "report", in: zoom)) }
      }
  }
}

private let reportGreen = Journal.paper(0x146C54, 0x99EACA)
private let reportFill = Color(red: 0.08, green: 0.42, blue: 0.33)
private func periodLabel(_ r: ReportPeriod) -> String {
  let year = china(r.focus, "yyyy") != china(Date(), "yyyy")
  let fmt = year ? "yyyy 年 M 月 d 日" : "M 月 d 日"
  if !r.weekly { return china(r.focus, fmt + " · EEEE") }
  let first = r.days[0].id
  let last = r.days[6].id
  return china(first, fmt) + " – "
    + china(last, china(first, "yyyy") == china(last, "yyyy") ? "M 月 d 日" : "yyyy 年 M 月 d 日")
}

private struct ReportScreen: View {
  let desk: Desk
  let classic: Bool
  let tint: Color
  let haptics: Bool
  let viewEvents: (Date) -> Void
  @State private var focus: Date
  @State private var weekly = false
  @State private var preview = false
  @State private var details = false
  @State private var calendar = false
  @State private var forward = true
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Namespace private var selector
  @Namespace private var shareZoom
  init(
    desk: Desk, focus: Date, classic: Bool, tint: Color, haptics: Bool,
    viewEvents: @escaping (Date) -> Void
  ) {
    self.desk = desk
    self.classic = classic
    self.tint = tint
    self.haptics = haptics
    self.viewEvents = viewEvents
    _focus = State(initialValue: ReportPeriod.calendar.startOfDay(for: focus))
  }
  private var motion: Animation? { quiet ? nil : .snappy(duration: 0.3) }
  private var accent: Color { classic ? tint : reportGreen }
  private var bg: Color { Color(uiColor: classic ? .systemGroupedBackground : .systemBackground) }
  private var card: Color {
    classic ? Color(uiColor: .secondarySystemGroupedBackground) : Journal.ink.opacity(0.05)
  }
  private var range: ClosedRange<Date> {
    let today = ReportPeriod.calendar.startOfDay(for: Date())
    return min(
      today, ReportPeriod.calendar.startOfDay(for: desk.events.map(\.date).min() ?? today))...today
  }
  private func select(_ date: Date, week: Bool) {
    forward = week != weekly ? week : date > focus
    withAnimation(motion) {
      weekly = week
      focus = min(
        range.upperBound, max(range.lowerBound, ReportPeriod.calendar.startOfDay(for: date)))
    }
  }
  private func shift(_ delta: Int) {
    let date = ReportPeriod.calendar.date(
      byAdding: .day, value: delta * (weekly ? 7 : 1), to: focus)!
    select(date, week: weekly)
  }
  private func arrow(_ r: ReportPeriod, _ delta: Int) -> some View {
    let disabled =
      delta < 0 ? r.days[0].id <= range.lowerBound : r.days.last!.id >= range.upperBound
    return Button {
      shift(delta)
    } label: {
      Image(systemName: delta < 0 ? "chevron.left" : "chevron.right").frame(width: 44, height: 44)
    }.disabled(disabled).opacity(disabled ? 0.28 : 1).accessibilityLabel(
      (delta < 0 ? "上一" : "下一") + (weekly ? "周" : "天"))
  }
  var body: some View {
    let r = ReportPeriod(desk, date: focus, weekly: weekly)
    NavigationStack {
      ScrollView {
        VStack(spacing: 14) {
          HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { week in
              Button {
                select(focus, week: week)
              } label: {
                Text(week ? "周报" : "日报").font(.subheadline.weight(.semibold))
                  .foregroundStyle(
                    weekly == week ? (classic ? accent : Color.white) : Color.secondary
                  )
                  .frame(maxWidth: .infinity, minHeight: 39).contentShape(Capsule())
                  .background {
                    if weekly == week {
                      Capsule().fill(classic ? card : reportFill).matchedGeometryEffect(
                        id: "mode", in: selector)
                    }
                  }
              }.buttonStyle(Press()).accessibilityAddTraits(weekly == week ? .isSelected : [])
            }
          }.padding(4).background(Journal.ink.opacity(0.06), in: Capsule())
          HStack {
            arrow(r, -1)
            Spacer()
            Button(periodLabel(r)) { calendar = true }
              .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
              .lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 44)
              .popover(isPresented: $calendar) {
                DatePicker(
                  "日期",
                  selection: Binding(
                    get: { focus },
                    set: {
                      select($0, week: weekly)
                      calendar = false
                    }), in: range, displayedComponents: .date
                )
                .datePickerStyle(.graphical).environment(\.timeZone, ReportPeriod.calendar.timeZone)
                .environment(\.locale, Locale(identifier: "zh_CN")).frame(width: 320).padding()
                .presentationCompactAdaptation(.popover)
              }
            Spacer()
            arrow(r, 1)
          }.padding(.vertical, -8)
          if r.recorded.isEmpty {
            ContentUnavailableView(
              "暂无在座记录", systemImage: "calendar",
              description: Text("所选时段没有可统计的在座数据，可切换日期查看。")
            )
            .frame(minHeight: 300)
          } else {
            summary(r)
              .contentShape(Rectangle())
              .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { value in
                  let dx = value.translation.width
                  guard abs(dx) > max(45, abs(value.translation.height) * 1.5) else { return }
                  if dx < 0 && r.days.last!.id < range.upperBound { shift(1) }
                  if dx > 0 && r.days[0].id > range.lowerBound { shift(-1) }
                })
            breakdown(r)
              .id(r.days[0].id.description + String(weekly))
              .transition(
                quiet
                  ? .identity
                  : .asymmetric(
                    insertion: .offset(x: forward ? 22 : -22).combined(with: .opacity),
                    removal: .opacity))
            Text(
              "北京时间 · 截至 "
                + china(min(r.end, r.days.last!.id.addingTimeInterval(86399)), "M 月 d 日 HH:mm")
            )
            .font(.caption).foregroundStyle(.secondary)
          }
        }.padding(18).foregroundStyle(classic ? Color.primary : Journal.ink)
      }.background(bg).navigationTitle("工位报告").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .topBarLeading) {
            Button {
              dismiss()
            } label: {
              Image(systemName: "arrow.left")
            }.accessibilityLabel("返回")
          }
          ToolbarItem(placement: .topBarTrailing) {
            Button("分享") { preview = true }.disabled(r.recorded.isEmpty)
              .matchedTransitionSource(id: "share", in: shareZoom)
          }
        }
        .navigationDestination(isPresented: $preview) {
          let page = ReportPreview(report: r, classic: classic)
          if quiet {
            page
          } else {
            page.navigationTransition(.zoom(sourceID: "share", in: shareZoom))
          }
        }
    }.tint(accent)
      .sensoryFeedback(.selection, trigger: focus) { _, _ in haptics }
      .sensoryFeedback(.selection, trigger: weekly) { _, _ in haptics }
  }

  private func summary(_ r: ReportPeriod) -> some View {
    let current = r.days.contains { $0.id == range.upperBound }
    let title = weekly ? (current ? "本周" : "全周") : (current ? "今日" : "当日")
    return HStack(spacing: 2) {
      VStack(alignment: .leading, spacing: 9) {
        Text(title + "累计在座").font(.subheadline.weight(.medium))
        Text(DeskDay.duration(r.total)).font(.system(size: 30, weight: .bold))
          .contentTransition(.numericText()).monospacedDigit()
        Text(
          weekly
            ? "已记录 \(r.recorded.count) 天 · 日均 " + DeskDay.duration(r.average)
            : "首次到岗 " + (r.today.data.arrival.map { china($0) } ?? "—") + " · 离开 \(r.departures) 次"
        )
        .font(.footnote.weight(.medium))
      }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
      Image("JournalChair").resizable().scaledToFit().frame(width: 94, height: 100)
        .accessibilityHidden(true)
    }.padding(18).frame(minHeight: 145)
      .background(
        classic ? card : weekly ? Journal.lime : Journal.orange,
        in: RoundedRectangle(cornerRadius: 24))
  }

  private func stat(_ title: String, _ value: String, _ sub: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.subheadline)
      Text(value).font(.title3.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7)
      Text(sub).font(.caption).foregroundStyle(.secondary)
    }.lineLimit(1).padding(14).frame(maxWidth: .infinity, alignment: .leading)
      .background(classic ? card : color, in: RoundedRectangle(cornerRadius: 20))
  }
  private func breakdown(_ r: ReportPeriod) -> some View {
    let day = r.today.data
    return VStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(weekly ? "每日在座" : "在座分布").font(.headline)
          Spacer()
          if weekly {
            Text("时 / 分").foregroundStyle(.secondary)
          } else {
            NavigationLink("时段明细  ›") { DayDetails(day: day, journal: !classic).all }
              .frame(minHeight: 36)
          }
        }.font(.footnote)
        if weekly {
          ReportBars(report: r, highlight: accent) { select($0, week: false) }
        } else {
          ReportLine(day: day, color: accent, labels: true)
          HStack {
            Text("在座 \(day.sessions.count) 段").foregroundStyle(accent)
            Spacer()
            Text("离开共 " + DeskDay.duration(day.awayTime)).foregroundStyle(.secondary)
          }.font(.footnote.weight(.medium))
        }
      }.padding(16).background(card, in: RoundedRectangle(cornerRadius: 22))
      HStack(spacing: 12) {
        if weekly, let peak = r.longest {
          stat(
            "在座最久", DeskDay.duration(peak.data.total), china(peak.id, "EEE · M 月 d 日"), Journal.sky)
          stat(
            "离开次数", "\(r.departures) 次",
            "日均 " + String(format: "%.1f", Double(r.departures) / Double(r.recorded.count)) + " 次",
            Journal.lavender)
        } else if let longest = day.longest {
          stat(
            "最长连续在座", DeskDay.duration(longest.duration),
            china(longest.start) + " – " + china(longest.end), Journal.sky)
          stat(
            "离开次数", "\(day.departures) 次",
            "最长 " + DeskDay.duration(day.breaks.map(\.duration).max() ?? 0), Journal.lavender)
        }
      }
      if !weekly && r.today.events {
        Button {
          viewEvents(focus)
        } label: {
          HStack {
            Text("Mac 锁定  \(r.today.locks) 次").foregroundStyle(
              classic ? Color.primary : Journal.ink)
            Spacer()
            Text("查看动态  ›").foregroundStyle(accent)
          }.font(.subheadline.weight(.medium)).padding(17)
            .background(card, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(Press())
      }
      if weekly {
        Button {
          details = true
        } label: {
          footer("查看每日明细  ›")
        }.buttonStyle(Press()).navigationDestination(isPresented: $details) {
          ScrollView {
            VStack(spacing: 12) {
              ForEach(r.days) { day in
                Button {
                  details = false
                  select(day.id, week: false)
                } label: {
                  HStack {
                    Text(china(day.id, "M 月 d 日 EEE"))
                    Spacer()
                    Text(day.data.total > 0 ? DeskDay.duration(day.data.total) : "—")
                    Image(systemName: "chevron.right").font(.caption)
                  }.padding().background(card, in: RoundedRectangle(cornerRadius: 16))
                }.disabled(day.data.total <= 0)
              }
            }.padding()
          }.background(bg).navigationTitle("每日明细")
        }
      } else {
        Button {
          select(focus, week: true)
        } label: {
          footer("查看本周报告  ›")
        }.buttonStyle(Press())
      }
    }
  }
  private func footer(_ label: String) -> some View {
    Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(accent)
      .frame(maxWidth: .infinity, minHeight: 54)
      .background(classic ? card : Journal.mint, in: RoundedRectangle(cornerRadius: 18))
  }
}

private struct ReportLine: View {
  let day: DeskDay
  let color: Color
  let labels: Bool
  var body: some View {
    let start = day.arrival ?? day.start
    let length = max(1, day.end.timeIntervalSince(start))
    VStack(spacing: 7) {
      GeometryReader { g in
        let scale = g.size.width / length
        ZStack(alignment: .leading) {
          ForEach(day.spans.filter { $0.start >= start }) { span in
            Capsule().fill(span.seated ? color : color.opacity(0.17))
              .frame(width: max(1, span.duration * scale))
              .offset(x: span.start.timeIntervalSince(start) * scale)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: 12).clipped()
      if labels {
        HStack {
          Text(china(start))
          Spacer()
          Text(china(start.addingTimeInterval(length / 2)))
          Spacer()
          Text(china(day.end))
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      }
    }
  }
}

private struct ReportBars: View {
  let report: ReportPeriod
  let highlight: Color
  var pick: ((Date) -> Void)?
  @Environment(\.accessibilityReduceMotion) private var quiet
  @State private var visible = false
  var body: some View {
    let peak = max(1, report.longest?.data.total ?? 0)
    let height: CGFloat = pick == nil ? 74 : 100
    HStack(alignment: .bottom, spacing: 0) {
      ForEach(report.days) { day in
        let total = day.data.total
        let active = day.id == report.focus
        let minutes = Int(total / 60)
        let bar = VStack(spacing: 6) {
          Text(
            total <= 0
              ? " " : minutes == 0 ? "<1分" : String(format: "%d:%02d", minutes / 60, minutes % 60)
          )
          .font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.68)
          RoundedRectangle(cornerRadius: 9)
            .fill(highlight.opacity(total == 0 ? 0.14 : active ? 1 : 0.52))
            .frame(
              width: 24, height: visible || quiet || pick == nil ? max(4, height * total / peak) : 4
            )
          Text(china(day.id, "EEEEE")).font(.caption.weight(.medium))
        }.frame(maxWidth: .infinity, minHeight: height + 48, alignment: .bottom).contentShape(
          Rectangle())
        if let pick {
          Button {
            pick(day.id)
          } label: {
            bar
          }.buttonStyle(Press()).disabled(total == 0)
            .accessibilityLabel(
              china(day.id, "M 月 d 日") + (total > 0 ? DeskDay.duration(total) : "无在座记录"))
        } else {
          bar
        }
      }
    }.onAppear {
      if pick != nil && !quiet { withAnimation(.snappy(duration: 0.4)) { visible = true } }
    }
  }
}

private struct ReportCard: View {
  let r: ReportPeriod
  let classic: Bool
  var body: some View {
    let day = r.today.data
    VStack(spacing: 12) {
      HStack {
        Text("NearDesk").font(.title3.bold())
        Spacer()
        Text(r.weekly ? "工位周报" : "工位日报").font(.subheadline.weight(.semibold))
      }.padding(.horizontal, 10).frame(height: 42)
      VStack(alignment: .leading, spacing: 14) {
        Text(periodLabel(r)).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
        HStack(spacing: 0) {
          VStack(alignment: .leading, spacing: 10) {
            Text(DeskDay.duration(r.total)).font(.system(size: 27, weight: .bold)).lineLimit(1)
              .minimumScaleFactor(0.7)
            Text(r.weekly ? "全周累计在座" : "当日累计在座").font(.subheadline.bold()).foregroundStyle(
              reportFill)
          }
          Spacer(minLength: 0)
          Image("JournalChair").resizable().scaledToFit().frame(width: 99, height: 99)
        }
      }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(
          classic ? Color.white : r.weekly ? Journal.lime : Journal.orange,
          in: RoundedRectangle(cornerRadius: 22))
      VStack(spacing: 13) {
        if r.weekly {
          HStack {
            Text("每日在座").bold()
            Spacer()
            Text("日均 " + DeskDay.duration(r.average))
          }
          ReportBars(report: r, highlight: reportFill)
        } else {
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text("最长连续在座")
              Text(DeskDay.duration(day.longest?.duration ?? 0)).font(.title3.bold())
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 5) {
              Text("离开次数")
              Text("\(day.departures) 次").font(.title3.bold())
            }
          }
          Divider()
          HStack {
            Text("\(day.sessions.count) 段在座")
            Spacer()
            Text("离开共 " + DeskDay.duration(day.awayTime))
          }
          ReportLine(day: day, color: reportFill, labels: false)
        }
      }.font(.subheadline).padding(16).frame(maxWidth: .infinity, minHeight: 187)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
      Text(
        r.weekly
          ? "截至 " + china(min(r.end, r.days.last!.id.addingTimeInterval(86399)), "yyyy 年 M 月 d 日")
            + " · 已记录 \(r.recorded.count) 天"
          : china(r.focus, "yyyy 年 M 月 d 日") + " · 工位记录"
      ).font(.caption).foregroundStyle(.secondary).frame(height: 25)
    }.padding(12).frame(width: 362).foregroundStyle(Journal.ink)
      .background(
        classic
          ? mist
          : r.weekly
            ? Color(red: 0.92, green: 0.97, blue: 0.88) : Color(red: 1, green: 0.94, blue: 0.90)
      )
      .environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large)
  }
}

private struct ReportShare: UIViewControllerRepresentable {
  let image: UIImage
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [image], applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct ReportPreview: View {
  let report: ReportPeriod
  let classic: Bool
  @State private var image: UIImage?
  @State private var sharing = false
  @State private var saving = false
  @State private var message = ""
  var body: some View {
    ScrollView {
      VStack(spacing: 20) {
        if let image {
          Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 362)
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .accessibilityLabel("工位报告，累计在座 " + DeskDay.duration(report.total))
          Text("仅分享汇总数据，已隐藏设备名称和具体时刻").font(.footnote).foregroundStyle(.secondary)
          Button {
            sharing = true
          } label: {
            Text("分享图片").frame(maxWidth: .infinity, minHeight: 54)
              .foregroundStyle(.white).background(reportFill, in: Capsule())
          }.buttonStyle(Press()).sheet(isPresented: $sharing) { ReportShare(image: image) }
          Button {
            save(image)
          } label: {
            Text(saving ? "正在保存…" : "保存到相册").frame(maxWidth: .infinity, minHeight: 54)
              .background(Journal.ink.opacity(0.07), in: Capsule())
          }.buttonStyle(Press()).disabled(saving)
        } else if message.isEmpty {
          ProgressView()
        }
        if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
      }.padding(22)
    }.navigationTitle("分享预览").navigationBarTitleDisplayMode(.inline)
      .task { @MainActor in
        guard image == nil else { return }
        let renderer = ImageRenderer(content: ReportCard(r: report, classic: classic))
        renderer.scale = 3
        renderer.isOpaque = true
        image = renderer.uiImage
        if image == nil { message = "图片生成失败，请返回重试" }
      }
  }
  private func save(_ image: UIImage) {
    saving = true
    Task { @MainActor in
      defer { saving = false }
      let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
      guard permission == .authorized || permission == .limited else {
        message = "请在系统设置中允许 NearDesk 添加照片"
        return
      }
      do {
        try await PHPhotoLibrary.shared().performChanges {
          PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
        message = "已保存到相册"
      } catch { message = "保存失败，请重试" }
    }
  }
}
