import QuickLook
import SwiftData
import SwiftUI

/// Printing a binder's cards at their real size: the sheets as they will come out on top, what decides them below.
struct PrintSetupView: View {
    let binder: Binder
    let layout: BinderLayout
    /// Pages to begin with; none means all.
    var preselected: [Int] = []
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.pocketStatus) private var status
    /// What is on the chosen pages. No slider changes it, so none of them has every card looked up again.
    @State private var inserts = LastAnswer<Reading, [SlotAddress: PrintJob.Insert]>()
    private struct Reading: Equatable { let pages: [Int], owned: Owned, catalog: ObjectIdentifier? }
    @AppStorage("printPaper") private var paperKept = ""
    @AppStorage("printMargin") private var marginKept = 0.0      // 0: whatever suits the paper
    @AppStorage("printGap") private var gap = 2.0
    @AppStorage("printCalibration") private var calibration = true
    @State private var style = PrintStyle.color
    @State private var selection = PrintSelection.all
    @State private var choice = OversizeChoice.split
    @State private var chosen: Set<Int>
    @State private var packed = false
    @State private var labels = true
    @State private var cutGuides = true
    @State private var part = Part.pages
    @State private var at: Int?
    @State private var inspecting = false
    @State private var making = Making.no
    @State private var work: Task<Void, Never>?
    @State private var reading: URL?
    @ScaledMetric(relativeTo: .caption) private var wayWidth = 160.0
    @ScaledMetric(relativeTo: .caption) private var wayHeight = 176.0

    enum Part: Hashable { case pages, paper, look }
    enum Making: Equatable { case no, loading(Int, of: Int), lacking(Int), working(Int), ready(URL), failed }

    init(binder: Binder, layout: BinderLayout, preselected: [Int] = []) {
        self.binder = binder; self.layout = layout; self.preselected = preselected
        _chosen = State(initialValue: preselected.isEmpty ? Set(layout.pages.indices) : Set(preselected))
    }

    var body: some View {
        let plan = PrintSetup(layout: layout, chosen: chosen.sorted(), planner: planner, job: job, selection: selection, choice: choice, packed: packed, calibration: calibration)
        PaperNavigationStack {
            GeometryReader { g in
                if type.isAccessibilitySize || g.size.height < 460 {
                    ScrollView { VStack(spacing: 0) { preview(plan, height: 300); parts; panel(plan).padding(.bottom, 24) }.pageWide() }
                } else {
                    VStack(spacing: 0) {
                        preview(plan, height: max(200, g.size.height * 0.43))
                        parts
                        ScrollView { panel(plan).padding(.bottom, 24).pageWide() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { action(plan) }
            .tint(theme.accent)
            .navigationTitle("Print inserts").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: plan) { stop() }
        .onDisappear { stop() }
        .fullScreenCover(isPresented: $inspecting) { if let s = plan.sheets.first(where: { $0.id == at }) ?? plan.sheets.first { SheetCloseUp(sheet: s, job: plan.job.part(for: s), title: plan.title(s)) } }
        .quickLookPreview($reading)
    }

    // MARK: The settings, worked out

    private var paper: Paper { Paper(rawValue: paperKept) ?? .usual }
    private var planner: PrintPlanner {
        var p = PrintPlanner(paper: paper, gapMM: gap, marginMM: marginKept > 0 ? marginKept : 8)
        // Until a margin is chosen, a slightly narrower one is taken where that lets every page stay whole.
        if marginKept == 0, let m = stride(from: 8.0, through: 5, by: -1).first(where: { m in
            p.marginMM = m; return chosen.allSatisfy { p.fits(columns: layout.pages[$0].columns, rows: layout.pages[$0].rows) }
        }) { p.marginMM = m } else if marginKept == 0 { p.marginMM = 8 }
        return p
    }
    private var job: PrintJob {
        let pages = chosen.sorted()
        let all = inserts.to(Reading(pages: pages, owned: status.owned, catalog: app.catalog.map(ObjectIdentifier.init))) { PrintJob.inserts(layout, chosen: pages, catalog: app.catalog, status: status) }
        var j = PrintJob(title: binder.name, pageNames: layout.pages.indices.map(layout.title), inserts: all, planner: planner)
        j.style = style; j.labels = labels; j.cutGuides = cutGuides; j.packed = packed && style != .checklist
        return j
    }

    // MARK: The sheets

    private func preview(_ plan: PrintSetup, height: CGFloat) -> some View {
        let now = plan.sheets.first { $0.id == at } ?? plan.sheets.first
        let tallest = plan.sheets.map(\.size.height).max() ?? 297, widest = plan.sheets.map(\.size.width).max() ?? 210
        return VStack(spacing: 8) {
            if plan.sheets.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "printer").font(.title).foregroundStyle(.quiet)
                    Text("Nothing to print").font(.headline)
                    Text(plan.emptiness).font(.subheadline).foregroundStyle(.quiet).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 30).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { g in
                    let k = min((g.size.height - 12) / tallest, g.size.width * 0.72 / widest), step = max(widest * k, 120) + 18
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 18) {
                            ForEach(plan.sheets) { s in
                                Button { at = s.id; inspecting = true } label: {
                                    SheetPicture(sheet: s, job: plan.job.part(for: s))
                                        .overlay { if part == .paper && !s.isCalibration && s.list.isEmpty { SheetMeasures(sheet: s, planner: plan.planner) } }
                                        .frame(width: s.size.width * k, height: s.size.height * k)
                                        .shadow(color: theme.shadow, radius: 9, y: 4)
                                        .frame(width: step - 18, height: g.size.height)
                                }
                                .buttonStyle(.pressable).accessibilityLabel("\(plan.title(s)). \(plan.detail(s))").accessibilityHint("Opens it large").accessibilityIdentifier("print-sheet")
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, max(0, (g.size.width - step + 18) / 2), for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned).scrollPosition(id: $at)
                }
            }
            if let now {
                VStack(spacing: 1) {
                    Text(plan.title(now)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text(plan.detail(now)).font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.center).fits(2, downTo: 0.85)
                }
                .padding(.horizontal, Metrics.margin)
            }
        }
        .frame(height: height).padding(.top, 4)
        .animation(.snappy(duration: 0.22), value: part)
        .onAppear { if at == nil { at = plan.sheets.first { !$0.isCalibration }?.id } }   // the ruler is printed first, but the cards are what one wants to see
    }

    private var parts: some View {
        SegmentBar(selection: $part, segments: [Segment(value: .pages, title: "Pages"), Segment(value: .paper, title: "Paper"), Segment(value: .look, title: "Look")])
            .padding(.horizontal, Metrics.margin).padding(.vertical, 10)
    }

    @ViewBuilder private func panel(_ plan: PrintSetup) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let trouble = plan.trouble { if part == .pages { fit(plan, trouble) } else { fitLine(trouble) } }
            switch part {
            case .pages: pages(plan)
            case .paper: papers(plan)
            case .look: look(plan)
            }
        }
        .padding(.horizontal, Metrics.margin).padding(.top, 2)
    }

    // MARK: Pages

    @ViewBuilder private func pages(_ plan: PrintSetup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(chosen.count) of \(plural(layout.pages.count, "page"))").font(.headline).monospacedDigit()
                Spacer()
                Button(chosen.count == layout.pages.count ? "None" : "All") { withAnimation(.snappy) { chosen = chosen.count == layout.pages.count ? [] : Set(layout.pages.indices) } }.font(.subheadline.weight(.semibold)).hitTarget()
            }
            ScrollViewReader { proxy in
                Carousel(spacing: 10) {
                    ForEach(layout.pages.indices, id: \.self) { i in
                        let on = chosen.contains(i), page = layout.pages[i]
                        Button { withAnimation(.snappy) { if on { chosen.remove(i) } else { chosen.insert(i) } } } label: {
                            VStack(spacing: 5) {
                                MiniPage(page: page).frame(width: 66, height: 92).opacity(on ? 1 : 0.4)
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 19, weight: .semibold)).symbolRenderingMode(.palette)
                                            .foregroundStyle(on ? theme.onInk : Color.secondary, on ? theme.ink : Color.clear).background(theme.surface, in: Circle()).offset(x: 5, y: -5)
                                    }
                                Text(page.title(at: i)).font(.caption).fits(downTo: 0.55).frame(width: 72)
                            }
                            .padding(.top, 6)
                        }
                        .buttonStyle(.pressable).id(i).accessibilityLabel("\(page.title(at: i)), \(page.columns) by \(page.rows)").accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .onAppear { if let first = preselected.first { proxy.scrollTo(first, anchor: .center) } }
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Which cards").font(.headline)
            SegmentBar(selection: $selection, segments: PrintSelection.allCases.map { Segment(value: $0, title: "\($0.title) \(plan.count($0))") })
        }
        if style != .checklist && (packed || plan.packing < plan.filled.count) {
            Toggle(isOn: $packed) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pack the cards together")
                    Text(packed ? "Each card says which page and pocket it belongs in." : "\(plural(plan.packing, "sheet")) instead of \(plan.filled.count). Each card then says which pocket it belongs in.").font(.footnote).foregroundStyle(.quiet)
                }
            }
            .surface().accessibilityIdentifier("print-packed")
        }
    }

    // MARK: Paper

    @ViewBuilder private func papers(_ plan: PrintSetup) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Paper.allCases) { p in
                let on = p == paper
                Button { withAnimation(.snappy) { paperKept = p.rawValue } } label: {
                    HStack(spacing: 11) {
                        RoundedRectangle(cornerRadius: 2).strokeBorder(on ? theme.onInk : Color.secondary, lineWidth: 1.4).frame(width: p.sizeMM.w / 13, height: p.sizeMM.h / 13).frame(width: 24, height: 34)
                        VStack(alignment: .leading, spacing: 0) { Text(p.title).font(.subheadline.weight(.semibold)); Text(p.measure).font(.caption).opacity(0.7).fits(downTo: 0.8) }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(on ? theme.onInk : Color.primary)
                    .padding(.horizontal, 13).frame(minHeight: 54).background(on ? theme.ink : theme.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.pressable).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("paper-\(p.rawValue)")
            }
        }
        if style != .checklist {
            VStack(spacing: 0) {
                measure("Margin", "White at the paper's edge", planner.marginMM, PrintPlanner.margins) { marginKept = $0 }
                RowDivider(inset: 16)
                measure("Gap", "Between the cards, for scissors", gap, PrintPlanner.gaps) { gap = $0 }
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        }
        Note("Cards are always 63 × 88 mm. Many printers leave about 4 mm blank at the edge of the paper, so a margin below that can lose a cut line.")
    }
    private func measure(_ title: String, _ detail: String, _ v: Double, _ r: ClosedRange<Double>, _ set: @escaping (Double) -> Void) -> some View {
        Stepper(value: Binding(get: { v }, set: set), in: r) {
            HStack {
                VStack(alignment: .leading, spacing: 0) { Text(title); Text(detail).font(.footnote).foregroundStyle(.quiet) }
                Spacer(minLength: 4)
                Text("\(Int(v)) mm").font(.body.weight(.semibold)).monospacedDigit()
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    // MARK: Look

    @ViewBuilder private func look(_ plan: PrintSetup) -> some View {
        Carousel(spacing: 12) {
            ForEach(PrintStyle.allCases) { s in
                let on = s == style
                Button { withAnimation(.snappy) { style = s } } label: {
                    VStack(spacing: 6) {
                        StyleSample(style: s, card: plan.sample.flatMap { app.catalog?.card($0) }).frame(width: 62)
                            .overlay { CardShape(inset: -3).strokeBorder(on ? theme.accent : .clear, lineWidth: 2.5) }
                        Text(s.title).font(.caption.weight(on ? .semibold : .regular)).lineLimit(2).multilineTextAlignment(.center).frame(width: 74, height: 32, alignment: .top)
                    }
                    .padding(.top, 5)
                }
                .buttonStyle(.pressable).accessibilityElement(children: .ignore).accessibilityLabel(s.title).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("style-\(s.rawValue)")
            }
        }
        VStack(spacing: 0) {
            if style.hasPictures { option("Labels", "Name, set, number and version on each card", $labels); RowDivider(inset: 16) }
            if style != .checklist { option("Cut guides", "Dashed lines at the exact edge of a card", $cutGuides); RowDivider(inset: 16) }
            option("Calibration page", "A ruler and a 50 mm square to check your printer with", $calibration)
        }
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
    }
    private func option(_ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { VStack(alignment: .leading, spacing: 0) { Text(title); Text(detail).font(.footnote).foregroundStyle(.quiet) } }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    // MARK: Pages larger than the paper

    /// The same in one line, where something else is being chosen.
    private func fitLine(_ t: PrintSetup.Trouble) -> some View {
        let now = t.ways.first { $0.choice == choice && $0.tighter == nil }?.title ?? ""
        return Button { withAnimation(.snappy) { part = .pages } } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.footnote.weight(.bold))
                (Text("\(t.title). ") + Text(now).fontWeight(.semibold)).font(.footnote).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                ChevronMark()
            }
            .padding(.horizontal, 14).frame(minHeight: 44).background(theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(.pressable).accessibilityHint("Shows the other ways to print it").accessibilityIdentifier("fit-line")
    }

    private func fit(_ plan: PrintSetup, _ t: PrintSetup.Trouble) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label(t.title, systemImage: "arrow.up.left.and.arrow.down.right").font(.subheadline.weight(.semibold))
                Text(t.reason).font(.footnote).foregroundStyle(.quiet)
            }
            Carousel(spacing: 10) {
                ForEach(t.ways) { w in
                    let on = w.choice == choice && w.tighter == nil
                    Button { withAnimation(.snappy) { if let p = w.tighter { marginKept = p.marginMM; gap = p.gapMM } else { choice = w.choice } } } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            SheetSketch(sheets: w.sheets, planner: w.planner).frame(height: 62).frame(maxWidth: .infinity)
                            Text(w.title).font(.subheadline.weight(.semibold)).fits(downTo: 0.8)
                            Text(w.detail).font(.caption).foregroundStyle(.quiet).multilineTextAlignment(.leading).lineLimit(4).minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                        }
                        .padding(12).frame(width: wayWidth, height: wayHeight, alignment: .topLeading)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? theme.accent : theme.hairline, lineWidth: on ? 2.5 : 0.5) }
                    }
                    .buttonStyle(.pressable).accessibilityElement(children: .ignore).accessibilityLabel("\(w.title). \(w.detail)").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("fit-\(w.id)")
                }
            }
        }
    }

    // MARK: Making the PDF

    private func action(_ plan: PrintSetup) -> some View {
        ActionBar {
            VStack(spacing: 7) {
                switch making {
                case .ready(let url):
                    HStack(spacing: 10) {
                        Button { reading = url } label: { Text("Open").frame(minWidth: 56) }.buttonStyle(PillStyle(kind: .soft, fills: false)).accessibilityIdentifier("open-pdf")
                        ShareLink(item: url) { Label("Share or print", systemImage: "square.and.arrow.up") }.buttonStyle(.pill)
                    }
                    Text(plan.sheets.contains { $0.scale < 1 } ? "The overview is not to size." : "Print at 100% or Actual size, never “Fit to page”.").font(.footnote).foregroundStyle(.quiet)
                case .working(let n):
                    HStack(spacing: 12) {
                        ProgressView(value: Double(n), total: Double(max(plan.sheets.count, 1))).tint(theme.accent)
                        Button("Cancel") { stop() }.font(.subheadline.weight(.semibold)).hitTarget()
                    }
                    Text("Writing page \(min(n + 1, plan.sheets.count)) of \(plan.sheets.count)").font(.footnote).foregroundStyle(.quiet).monospacedDigit()
                case .loading(let n, let all):
                    HStack(spacing: 12) {
                        ProgressView(value: Double(n), total: Double(max(all, 1))).tint(theme.accent)
                        Button("Cancel") { stop() }.font(.subheadline.weight(.semibold)).hitTarget()
                    }
                    Text("Loading picture \(min(n + 1, all)) of \(all)").font(.footnote).foregroundStyle(.quiet).monospacedDigit()
                case .lacking(let n):
                    HStack(spacing: 10) {
                        Button { make(plan, lacking: true) } label: { Text("Print without").frame(minWidth: 56) }.buttonStyle(PillStyle(kind: .soft, fills: false))
                        Button("Try again") { make(plan) }.buttonStyle(.pill)
                    }
                    Text("\(plural(n, "picture isn't", "pictures aren't")) on this iPhone and couldn't be loaded.").font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.center).accessibilityIdentifier("pictures-lacking")
                case .no, .failed:
                    Button { make(plan) } label: { Text("Create PDF") }.buttonStyle(.pill).disabled(plan.sheets.isEmpty).opacity(plan.sheets.isEmpty ? 0.45 : 1).accessibilityIdentifier("create-pdf")
                    Text(making == .failed ? "The PDF could not be written. Is there room left on your phone?" : plan.summary).font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.center)
                }
            }
        }
        .animation(.snappy, value: making)
        .sensoryFeedback(trigger: making) { _, m -> SensoryFeedback? in if case .ready = m { .success } else { nil } }
    }

    /// `lacking`: also when some pictures can't be had.
    private func make(_ plan: PrintSetup, lacking: Bool = false) {
        let sheets = plan.sheets, job = plan.job, url = InsertPDF.url(binder.name)
        let toLoad = lacking ? [] : job.pictures(on: sheets).filter { OnlinePictures.shared.here($0)?.size != .large }
        making = toLoad.isEmpty ? .working(0) : .loading(0, of: toLoad.count)
        work = Task {
            if !toLoad.isEmpty {
                let left = await OnlinePictures.shared.collect(toLoad) { n in Task { @MainActor in if case .loading(let old, let all) = making, n > old { making = .loading(n, of: all) } } }
                if Task.isCancelled { return }
                if left > 0 { making = .lacking(left); return }
                making = .working(0)
            }
            let writing = Task.detached(priority: .userInitiated) {
                try InsertPDF.write(sheets, job, to: url) { n in Task { @MainActor in if case .working(let old) = making, n > old { making = .working(n) } } }
            }
            do {
                try await withTaskCancellationHandler { try await writing.value } onCancel: { writing.cancel() }
                if !Task.isCancelled { making = .ready(url) }
            } catch { if !Task.isCancelled { making = .failed } }
        }
    }
    /// Another choice makes the finished PDF out of date.
    private func stop() { work?.cancel(); work = nil; making = .no }
}

/// The sheets that come of the settings, and how to say so.
struct PrintSetup: Equatable {
    let layout: BinderLayout
    let chosen: [Int]
    let planner: PrintPlanner
    let job: PrintJob
    let selection: PrintSelection
    let style: PrintStyle
    let sheets: [PrintSheet]
    /// How many sheets it would be with the cards packed together.
    let packing: Int
    /// The sheets with cards on them. The calibration page isn't one.
    var filled: [PrintSheet] { sheets.filter { !$0.isCalibration } }
    let trouble: Trouble?

    struct Trouble: Equatable { let title: String; let reason: String; let ways: [Way] }
    struct Way: Identifiable, Equatable {
        let id: String, title: String, detail: String
        var choice = OversizeChoice.split
        var tighter: PrintPlanner? = nil
        let sheets: [PrintSheet]
        let planner: PrintPlanner
    }

    init(layout: BinderLayout, chosen: [Int], planner: PrintPlanner, job: PrintJob, selection: PrintSelection, choice: OversizeChoice, packed: Bool, calibration: Bool) {
        self.layout = layout; self.chosen = chosen; self.planner = planner; self.job = job; self.selection = selection; style = job.style
        let wanted: (SlotAddress) -> Bool = { PrintJob.wants(job.inserts[$0], selection) }
        let pages = layout.pages
        if job.style == .checklist { sheets = planner.checklist(pages, chosen: chosen, calibration: calibration, wanted: wanted) }
        else { sheets = planner.sheets(pages, chosen: chosen, choice: choice, packed: packed, calibration: calibration, wanted: wanted) }
        packing = planner.sheets(pages, chosen: chosen, choice: choice, packed: true, wanted: wanted).count
        let large = job.style == .checklist || packed ? [] : chosen.filter { p in !planner.fits(columns: pages[p].columns, rows: pages[p].rows) && pages[p].slots.indices.contains { wanted(SlotAddress(page: p, slot: $0)) } }
        trouble = large.isEmpty ? nil : Self.trouble(pages, large, planner, wanted)
    }

    private static func trouble(_ pages: [BinderPage], _ large: [Int], _ planner: PrintPlanner, _ wanted: @escaping (SlotAddress) -> Bool) -> Trouble {
        // The widest and the tallest of them decide.
        let worst = large.max { pages[$0].columns * 10 + pages[$0].rows < pages[$1].columns * 10 + pages[$1].rows }!, page = pages[worst]
        let g = planner.grid(columns: page.columns, rows: page.rows), s = planner.paper.sizeMM
        func mm(_ v: Double) -> String { "\(Int(v.rounded(.up)))" }
        let one = large.count == 1
        let title = one ? "\(pages[large[0]].title(at: large[0])) is larger than \(planner.paper.title)" : "\(large.count) pages are larger than \(planner.paper.title)"
        let big = planner.largerPaper(columns: page.columns, rows: page.rows)
        let reason = "\(page.columns) × \(page.rows) cards at actual size take \(mm(g.width)) × \(mm(g.height)) mm, and margins around that. \(planner.paper.title) is \(mm(s.w)) × \(mm(s.h)) mm."
            + (big == nil ? " With these margins no paper here holds them in one piece." : "")
        func sheets(_ p: PrintPlanner, _ c: OversizeChoice) -> [PrintSheet] { p.sheets(pages, chosen: [worst], choice: c, wanted: wanted) }
        var ways: [Way] = []
        if let t = planner.tighter(columns: page.columns, rows: page.rows), large.allSatisfy({ t.fits(columns: pages[$0].columns, rows: pages[$0].rows) }) {
            let what = [t.marginMM != planner.marginMM ? "\(Int(t.marginMM)) mm margins" : nil, t.gapMM != planner.gapMM ? "\(Int(t.gapMM)) mm gap" : nil].compactMap { $0 }.joined(separator: ", ")
            ways.append(Way(id: "tighter", title: "Less margin", detail: "Actual size, in one piece, with \(what).", tighter: t, sheets: sheets(t, .split), planner: t))
        }
        // As many sheets as have cards on them: half a page may be all there is to print.
        let split = sheets(planner, .split), n = one ? split.count : planner.sheets(pages, chosen: large, choice: .split, wanted: wanted).count
        let parts = large.reduce(0) { $0 + planner.tiles(columns: pages[$1].columns, rows: pages[$1].rows).count }
        ways.append(Way(id: "split", title: n == 1 ? "1 sheet is enough" : "\(n) sheets",
                        detail: "Actual size, divided between pockets" + (n < parts ? ". Empty parts are left out." : ", never through a card."),
                        choice: .split, sheets: split, planner: planner))
        if let big {
            ways.append(Way(id: "larger", title: "On \(big.title)", detail: "Actual size, in one piece, if your printer takes \(big.measure).", choice: .largerPaper, sheets: sheets(planner, .largerPaper), planner: planner))
        }
        let o = planner.overview(columns: page.columns, rows: page.rows)
        ways.append(Way(id: "overview", title: "Overview at \(Int((o.scale * 100).rounded(.down)))%", detail: "Smaller than real cards, only to look at. Each sheet says so.", choice: .scaledOverview, sheets: sheets(planner, .scaledOverview), planner: planner))
        return Trouble(title: title, reason: reason, ways: ways)
    }

    /// The cards that would be printed under a choice.
    func count(_ s: PrintSelection) -> Int { job.inserts.values.lazy.filter { PrintJob.wants($0, s) }.count }
    var sample: String? { job.inserts.min { ($0.key.page, $0.key.slot) < ($1.key.page, $1.key.slot) }?.value.cardID }

    var emptiness: String {
        if chosen.isEmpty { return "Choose at least one page." }
        if job.inserts.isEmpty { return chosen.count == 1 ? "This page has no cards yet." : "These pages have no cards yet." }
        return selection == .missing ? "You have every card on \(chosen.count == 1 ? "this page" : "these pages")." : "None of these cards is in your collection."
    }
    var summary: String {
        guard !sheets.isEmpty else { return emptiness }
        guard !filled.isEmpty else { return "Only the calibration page. \(emptiness)" }
        var papers: [(Paper, Int)] = []
        for s in filled { if let i = papers.firstIndex(where: { $0.0 == s.paper }) { papers[i].1 += 1 } else { papers.append((s.paper, 1)) } }
        let on = (papers.count == 1 ? "\(plural(filled.count, "sheet")) of \(papers[0].0.title)" : papers.map { "\($0.1) × \($0.0.title)" }.joined(separator: " and ")) + (filled.count < sheets.count ? " and the calibration page" : "")
        let n = count(selection)
        if style == .checklist { return "\(on), \(cardCount(n)) to tick off" }
        let small = sheets.filter { $0.scale < 1 }.reduce(0) { $0 + $1.cells.count }
        return small == 0 ? "\(on), \(cardCount(n)) at actual size" : small == n ? "\(on), an overview, not actual size" : "\(on), \(cardCount(n - small)) at actual size, \(small) in an overview"
    }

    func title(_ s: PrintSheet) -> String { s.isCalibration ? "Calibration page" : "Sheet \(s.id) of \(filled.count)" }
    /// What is on a sheet, in a few words.
    func detail(_ s: PrintSheet) -> String {
        let paper = s.paper.title + (s.lie.landscape ? ", turned" : "")
        if s.isCalibration { return "Checks that your printer is true to size · \(paper)" }
        if !s.list.isEmpty { return "\(cardCount(s.list.compactMap(\.address).count)) · \(paper)" }
        guard let p = s.page else { return "\(cardCount(s.cells.count)) from \(plural(Set(s.cells.map(\.address.page)).count, "page")) · actual size · \(paper)" }
        let name = layout.title(p) + (s.parts > 1 ? ", part \(s.part) of \(s.parts)" : "")
        return "\(name) · \(s.scale < 1 ? "\(Int((s.scale * 100).rounded(.down)))%, not actual size" : "actual size") · \(paper)"
    }
}

// MARK: Pieces

/// A sheet as it will be printed.
private struct SheetPicture: View {
    let sheet: PrintSheet
    let job: PrintJob
    var longSide: CGFloat = 1000
    @State private var image: UIImage?
    private struct Key: Hashable { let sheet: PrintSheet; let job: PrintJob; let round: Int }
    var body: some View {
        ZStack { Color.white; if let image { Image(uiImage: image).resizable() } }
            .task(id: Key(sheet: sheet, job: job, round: PictureSupply.shared.round)) {
                let i = await SheetPainter.shared.image(sheet, job, longSide: longSide)
                if !Task.isCancelled, let i { image = i }
            }
    }
}

/// Margin, gap and card size, drawn onto a sheet.
private struct SheetMeasures: View {
    let sheet: PrintSheet
    let planner: PrintPlanner
    @Environment(\.theme) private var theme
    var body: some View {
        GeometryReader { g in
            let k = g.size.width / sheet.size.width, m = planner.marginMM * k
            let cells = sheet.cells.map { c -> CGRect in let r = planner.rect(c, on: sheet); return CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k) }
            ZStack(alignment: .topLeading) {
                Path { p in p.addRect(CGRect(origin: .zero, size: g.size)); p.addRect(CGRect(origin: .zero, size: g.size).insetBy(dx: m, dy: m)) }.fill(theme.accent.opacity(0.20), style: FillStyle(eoFill: true))
                if let c = cells.first {
                    Rectangle().strokeBorder(theme.accent, lineWidth: 1.5).frame(width: c.width, height: c.height).offset(x: c.minX, y: c.minY)
                    tag(sheet.scale < 1 ? "\(Int((sheet.scale * 100).rounded(.down)))%" : "63 × 88").position(x: c.midX, y: c.midY)
                }
                tag("margin \(Int(planner.marginMM))").position(x: g.size.width / 2, y: g.size.height - max(m / 2, 7))
                if sheet.columns > 1, planner.gapMM > 0, let c = cells.first {
                    // Beside a small card there is no room for both figures, so this one goes a card further.
                    tag("gap \(Int(planner.gapMM))").position(x: c.maxX + planner.gapMM * k / 2 + (sheet.columns > 2 && c.height < 60 ? c.width + planner.gapMM * k : 0), y: c.maxY - 9)
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func tag(_ s: String) -> some View {
        Text(s).font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 1.5).background(theme.accent, in: Capsule()).fixedSize()
    }
}

/// Sheets as plain outlines with their cards, to compare ways of printing at a glance.
private struct SheetSketch: View {
    let sheets: [PrintSheet]
    let planner: PrintPlanner
    @Environment(\.theme) private var theme
    var body: some View {
        Canvas { ctx, size in
            let gaps: CGFloat = 5 * CGFloat(max(sheets.count - 1, 0))
            let wide: CGFloat = sheets.reduce(0) { $0 + $1.size.width }, tall: CGFloat = sheets.map(\.size.height).max() ?? 431.8
            let k: CGFloat = min(size.height / max(tall, 300), (size.width - gaps) / max(wide, 1))
            var x: CGFloat = (size.width - wide * k - gaps) / 2
            for s in sheets {
                let r = CGRect(x: x, y: size.height - s.size.height * k, width: s.size.width * k, height: s.size.height * k)
                ctx.fill(Path(r), with: .color(.white)); ctx.stroke(Path(r), with: .color(.secondary), lineWidth: 0.8)
                for c in s.cells {
                    let q = planner.rect(c, on: s)
                    ctx.fill(Path(roundedRect: CGRect(x: r.minX + q.minX * k, y: r.minY + q.minY * k, width: q.width * k, height: q.height * k), cornerRadius: 1), with: .color(theme.accent.opacity(s.scale < 1 ? 0.4 : 0.85)))
                }
                x += r.width + 5
            }
        }
        .accessibilityHidden(true)
    }
}

/// A binder page in miniature.
private struct MiniPage: View {
    let page: BinderPage
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            ForEach(0..<page.rows, id: \.self) { r in
                GridRow {
                    ForEach(0..<page.columns, id: \.self) { c in
                        if let card = page.slots[safe: r * page.columns + c]?.ref.flatMap({ app.catalog?.card($0.cardID) }) { CardPicture(card: card, maxPixel: 80) }
                        else { CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit) }
                    }
                }
            }
        }
        .padding(4).frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// One card in each of the looks.
private struct StyleSample: View {
    let style: PrintStyle
    let card: Card?
    var body: some View {
        ZStack {
            Color.white
            switch style {
            case .color: picture
            case .fadedMissing: picture.opacity(0.3)
            case .grayscale: picture.grayscale(1)
            case .textOnly:
                VStack(alignment: .leading, spacing: 4) { ForEach([0.9, 0.6, 0.75, 0.5], id: \.self) { w in GeometryReader { g in Capsule().fill(.black.opacity(w == 0.9 ? 0.75 : 0.35)).frame(width: g.size.width * w) }.frame(height: w == 0.9 ? 4 : 3) }; Spacer() }.padding(8)
            case .checklist:
                VStack(spacing: 6) { ForEach(0..<5, id: \.self) { i in HStack(spacing: 5) { Image(systemName: i < 2 ? "checkmark.square" : "square").font(.system(size: 8, weight: .semibold)).foregroundStyle(.black.opacity(0.75)); Capsule().fill(.black.opacity(0.4)).frame(height: 3) } } }.padding(8)
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit).clipShape(CardShape()).overlay(CardShape().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
    @ViewBuilder private var picture: some View { if let card { CardPicture(card: card, maxPixel: 200) } else { Color(white: 0.75) } }
}

/// A sheet large, to read its small print before any paper is used.
private struct SheetCloseUp: View {
    let sheet: PrintSheet
    let job: PrintJob
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { g in
            let k = min((g.size.width - 24) / sheet.size.width, (g.size.height - 24) / sheet.size.height)
            ZStack {
                Color(hex: "0B0A12").ignoresSafeArea()
                if let image { ZoomPicture(image: image, rest: CGSize(width: sheet.size.width * k, height: sheet.size.height * k), label: title, margins: UIEdgeInsets(top: 40, left: 20, bottom: 40, right: 20)).ignoresSafeArea() }
                else { ProgressView().tint(.white) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44).background(Color(white: 0.22, opacity: 0.92), in: Circle()) }.accessibilityLabel("Close").padding(16)
        }
        .environment(\.colorScheme, .dark)
        .task { image = await SheetPainter.shared.image(sheet, job, longSide: 2400) }
    }
}
