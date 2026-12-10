import SwiftUI
import UIKit

struct SetupView: View {
    @ObservedObject var store: SetStore
    let setID: String

    @State private var starOnly = false // スター付きのみに絞る
    @State private var valueFilterEnabled = false // 値で絞り込むかどうか
    @State private var valueMin = -100 // 値の範囲の下限
    @State private var valueMax = -1 // 値の範囲の上限（既定はマイナスのみ）
    @State private var valueExpanded = false // 値で絞り込むは閉じた状態が既定
    @State private var startNumber = 1
    @State private var endNumber = 40
    @AppStorage("seigoShuffle") private var shuffle = false
    @State private var sectionFilter = "" // "" = すべて, "__unassigned__" = 未分類, それ以外はセクション名
    @State private var sectionGroup = "" // 大分類（セクション名の「 / 」より前）: "" = すべて, "__unassigned__" = 未分類
    @State private var sectionExpanded = false // セクション絞り込みは閉じた状態が既定
    @State private var rangeExpanded = false // 数字の範囲指定は閉じた状態が既定
    @State private var startQuiz = false
    @State private var startResume = false
    @State private var showResumePrompt = false
    @State private var savedSession: SavedQuizSession? = nil
    @State private var didInitRange = false
    @State private var didLoadSetup = false
    @State private var screenMode = 0 // 0: 出題モード, 1: 編集モード（開いた直後は常に出題モード）

    private var set: LoadedSet? {
        store.sets.first { $0.id == setID }
    }

    private func groupName(of section: String) -> String {
        section.components(separatedBy: " / ").first ?? section
    }

    private func sectionGroups(_ set: LoadedSet) -> [String] {
        var result: [String] = []
        for s in set.sections {
            let g = groupName(of: s)
            if !result.contains(g) {
                result.append(g)
            }
        }
        return result
    }

    private func hasHierarchy(_ set: LoadedSet) -> Bool {
        set.sections.contains { $0.contains(" / ") }
    }

    private func sectionsInSelectedGroup(_ set: LoadedSet) -> [String] {
        if sectionGroup.isEmpty {
            return set.sections
        }
        return set.sections.filter { groupName(of: $0) == sectionGroup }
    }

    private func matchesSection(_ q: Question) -> Bool {
        if sectionGroup == "__unassigned__" {
            return q.section == nil || q.section == ""
        }
        if !sectionGroup.isEmpty {
            guard let s = q.section, !s.isEmpty, groupName(of: s) == sectionGroup else {
                return false
            }
        }
        switch sectionFilter {
        case "":
            return true
        case "__unassigned__":
            return q.section == nil || q.section == ""
        default:
            return q.section == sectionFilter
        }
    }

    private func sectionSummaryText() -> String {
        if sectionGroup == "__unassigned__" {
            return "未分類"
        }
        if !sectionFilter.isEmpty {
            return sectionFilter == "__unassigned__" ? "未分類" : sectionFilter
        }
        if !sectionGroup.isEmpty {
            return sectionGroup
        }
        return "すべて"
    }

    // MARK: - 続きから再開

    private func resumeQuestions(_ saved: SavedQuizSession) -> [Question] {
        guard let set else { return [] }
        let byNumber = Dictionary(set.questions.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        return saved.numbers.compactMap { byNumber[$0] }
    }

    private func resumeIndex(_ saved: SavedQuizSession) -> Int {
        let count = resumeQuestions(saved).count
        guard count > 0 else { return 0 }
        return min(max(saved.index, 0), count - 1)
    }

    private func resumeResults(_ saved: SavedQuizSession) -> [Int: Bool] {
        Dictionary(saved.results.compactMap { key, value in
            Int(key).map { ($0, value) }
        }, uniquingKeysWith: { _, last in last })
    }

    private var hasResumableSession: Bool {
        guard let saved = savedSession, saved.setID == setID else { return false }
        // 「やめる」で保存しただけ（まだ0問）の場合も、同じ並びの1問目から再開できるよう対象にする
        return !resumeQuestions(saved).isEmpty
    }

    // MARK: - 出題条件の保存

    private struct SavedSetup: Codable {
        var starOnly: Bool
        var valueFilterEnabled: Bool
        var valueMin: Int
        var valueMax: Int
        var sectionFilter: String
        var sectionGroup: String
        var startNumber: Int
        var endNumber: Int
    }

    private var setupKey: String { "seigoSetup." + setID }

    private func saveSetup() {
        let saved = SavedSetup(
            starOnly: starOnly,
            valueFilterEnabled: valueFilterEnabled,
            valueMin: valueMin,
            valueMax: valueMax,
            sectionFilter: sectionFilter,
            sectionGroup: sectionGroup,
            startNumber: startNumber,
            endNumber: endNumber
        )
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: setupKey)
        }
    }

    private func loadSetupIfNeeded(_ set: LoadedSet) {
        guard !didLoadSetup else { return }
        didLoadSetup = true
        savedSession = QuizSessionStore.load()
        guard let data = UserDefaults.standard.data(forKey: setupKey),
              let saved = try? JSONDecoder().decode(SavedSetup.self, from: data) else {
            return
        }
        starOnly = saved.starOnly
        valueFilterEnabled = saved.valueFilterEnabled
        valueMin = saved.valueMin
        valueMax = saved.valueMax
        // 今は存在しないセクション名が残っていたら「すべて」に戻す
        sectionGroup = (saved.sectionGroup == "__unassigned__" || sectionGroups(set).contains(saved.sectionGroup)) ? saved.sectionGroup : ""
        sectionFilter = (saved.sectionFilter == "__unassigned__" || set.sections.contains(saved.sectionFilter)) ? saved.sectionFilter : ""
        startNumber = min(max(saved.startNumber, set.minNumber), set.maxNumber)
        endNumber = min(max(saved.endNumber, set.minNumber), set.maxNumber)
        if startNumber > endNumber {
            endNumber = startNumber
        }
        didInitRange = true
    }

    private var selectedQuestions: [Question] {
        guard let set else { return [] }
        // 絞り込みは全部を重ねて適用する（セクション・範囲・スター・間違い）
        var qs = set.questions.filter { matchesSection($0) }
        qs = qs.filter { $0.number >= startNumber && $0.number <= endNumber }
        if starOnly {
            qs = qs.filter { $0.starred }
        }
        if valueFilterEnabled {
            qs = qs.filter {
                let sc = set.stats[$0.number]?.score ?? 0
                return sc >= valueMin && sc <= valueMax
            }
        }
        qs.sort { $0.number < $1.number }
        if shuffle {
            qs.shuffle()
        }
        return qs
    }

    var body: some View {
        Group {
            if let set {
                Form {
                    Section {
                        Picker("モード", selection: $screenMode) {
                            Text("出題モード").tag(0)
                            Text("編集モード").tag(1)
                        }
                        .pickerStyle(.segmented)
                    }

                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(set.name).font(.headline)
                            Text("全\(set.questions.count)問（No.\(set.minNumber)〜\(set.maxNumber)）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if set.wrongRemaining > 0 {
                                Text("間違い残り \(set.wrongRemaining)問")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            if set.starredCount > 0 {
                                Text("スター \(set.starredCount)問")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }

                    if screenMode == 0 && hasResumableSession, let saved = savedSession {
                        Section {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("前回の続きがあります", systemImage: "play.circle")
                                    .font(.headline)
                                Text("\(saved.numbers.count)問中 \(saved.results.count)問回答済み ・ \(resumeIndex(saved) + 1)問目から再開できます")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 10) {
                                    Button("続きから再開") {
                                        startResume = true
                                    }
                                    .buttonStyle(.borderedProminent)
                                    Button("破棄する", role: .destructive) {
                                        QuizSessionStore.clear()
                                        savedSession = nil
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    if screenMode == 0 {
                    Section("絞り込み") {
                        Toggle("スター付きのみ", isOn: $starOnly)
                        if starOnly && !set.questions.contains(where: { $0.starred && matchesSection($0) }) {
                            Text("スター付きの問題はまだありません")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        DisclosureGroup(isExpanded: $valueExpanded) {
                            Toggle("値で絞り込む", isOn: $valueFilterEnabled)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("最小値")
                                    Spacer()
                                    TextField("最小値", value: $valueMin, format: .number)
                                        .keyboardType(.numbersAndPunctuation)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 64)
                                    Stepper("", value: $valueMin, in: -999...999)
                                        .labelsHidden()
                                }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("最大値")
                                    Spacer()
                                    TextField("最大値", value: $valueMax, format: .number)
                                        .keyboardType(.numbersAndPunctuation)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 64)
                                    Stepper("", value: $valueMax, in: -999...999)
                                        .labelsHidden()
                                }
                            }
                            if valueFilterEnabled && !set.questions.contains(where: { matchesSection($0) && (set.stats[$0.number]?.score ?? 0) >= valueMin && (set.stats[$0.number]?.score ?? 0) <= valueMax }) {
                                Text("その範囲の値の問題はまだありません")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } label: {
                            HStack {
                                Text("値で絞り込む")
                                Spacer()
                                Text(valueFilterEnabled ? "\(valueMin)〜\(valueMax)" : "オフ")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onChange(of: valueMin) { _, v in
                        if v > valueMax { valueMax = v }
                    }
                    .onChange(of: valueMax) { _, v in
                        if v < valueMin { valueMin = v }
                    }

                    if !set.sections.isEmpty {
                        Section {
                            DisclosureGroup(isExpanded: $sectionExpanded) {
                                if hasHierarchy(set) {
                                    Picker("大分類", selection: $sectionGroup) {
                                        Text("すべて").tag("")
                                        ForEach(sectionGroups(set), id: \.self) { g in
                                            Text(g).tag(g)
                                        }
                                        if set.questions.contains(where: { $0.section == nil || $0.section == "" }) {
                                            Text("未分類").tag("__unassigned__")
                                        }
                                    }
                                    .pickerStyle(.inline)
                                    .labelsHidden()
                                }
                                if sectionGroup != "__unassigned__" {
                                    Picker("セクション", selection: $sectionFilter) {
                                        Text("すべて").tag("")
                                        ForEach(sectionsInSelectedGroup(set), id: \.self) { name in
                                            Text(name).tag(name)
                                        }
                                        if sectionGroup.isEmpty && set.questions.contains(where: { $0.section == nil || $0.section == "" }) {
                                            Text("未分類").tag("__unassigned__")
                                        }
                                    }
                                    .pickerStyle(.inline)
                                    .labelsHidden()
                                }
                            } label: {
                                HStack {
                                    Text("セクションで絞り込む")
                                    Spacer()
                                    Text(sectionSummaryText())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onChange(of: sectionGroup) { _, _ in
                            sectionFilter = ""
                        }
                    }

                    Section {
                        DisclosureGroup(isExpanded: $rangeExpanded) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("開始")
                                    Spacer()
                                    Text("No.")
                                        .foregroundStyle(.secondary)
                                    TextField("開始", value: $startNumber, format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 64)
                                    Stepper("", value: $startNumber, in: set.minNumber...set.maxNumber)
                                        .labelsHidden()
                                }
                                if set.minNumber < set.maxNumber {
                                    Slider(value: Binding(
                                        get: { Double(startNumber) },
                                        set: { startNumber = Int($0.rounded()) }
                                    ), in: Double(set.minNumber)...Double(set.maxNumber), step: 1)
                                }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("終了")
                                    Spacer()
                                    Text("No.")
                                        .foregroundStyle(.secondary)
                                    TextField("終了", value: $endNumber, format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 64)
                                    Stepper("", value: $endNumber, in: set.minNumber...set.maxNumber)
                                        .labelsHidden()
                                }
                                if set.minNumber < set.maxNumber {
                                    Slider(value: Binding(
                                        get: { Double(endNumber) },
                                        set: { endNumber = Int($0.rounded()) }
                                    ), in: Double(set.minNumber)...Double(set.maxNumber), step: 1)
                                }
                            }
                            } label: {
                                HStack {
                                    Text("範囲（問題番号）")
                                    Spacer()
                                    Text("No.\(startNumber)〜\(endNumber)")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onChange(of: startNumber) { _, v in
                            let clamped = min(max(v, set.minNumber), set.maxNumber)
                            if clamped != v { startNumber = clamped }
                            if startNumber > endNumber { endNumber = startNumber }
                        }
                        .onChange(of: endNumber) { _, v in
                            let clamped = min(max(v, set.minNumber), set.maxNumber)
                            if clamped != v { endNumber = clamped }
                            if endNumber < startNumber { startNumber = endNumber }
                        }

                    Section {
                        Toggle("ランダムに並べ替える", isOn: $shuffle)
                    }

                    Section {
                        NavigationLink {
                            ScopedQuestionListView(questions: selectedQuestions, stats: set.stats)
                        } label: {
                            Label("対象の問題一覧（\(selectedQuestions.count)問）", systemImage: "list.number")
                        }
                        .disabled(selectedQuestions.isEmpty)
                    }

                    }

                    if screenMode == 1 {
                        Section("編集") {
                            NavigationLink {
                                QuestionListView(store: store, setID: setID)
                            } label: {
                                Label("問題一覧・編集", systemImage: "list.bullet.rectangle")
                            }
                            NavigationLink {
                                SectionListView(store: store, setID: setID)
                            } label: {
                                Label("セクションを管理", systemImage: "folder.badge.gearshape")
                            }
                        }
                    }
                }
                .listSectionSpacing(.compact)
                .onAppear {
                    if !didInitRange {
                        didInitRange = true
                        startNumber = set.minNumber
                        endNumber = set.maxNumber
                    }
                    loadSetupIfNeeded(set)
                    savedSession = QuizSessionStore.load()
                }
                .onChange(of: starOnly) { _, _ in saveSetup() }
                .onChange(of: valueFilterEnabled) { _, _ in saveSetup() }
                .onChange(of: valueMin) { _, _ in saveSetup() }
                .onChange(of: valueMax) { _, _ in saveSetup() }
                .onChange(of: sectionFilter) { _, _ in saveSetup() }
                .onChange(of: sectionGroup) { _, _ in saveSetup() }
                .onChange(of: startNumber) { _, _ in saveSetup() }
                .onChange(of: endNumber) { _, _ in saveSetup() }
                .safeAreaInset(edge: .bottom) {
                    if screenMode == 0 {
                        Button {
                            if hasResumableSession {
                                showResumePrompt = true
                            } else {
                                startQuiz = true
                            }
                        } label: {
                            Text("スタート（\(selectedQuestions.count)問）")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedQuestions.isEmpty)
                        .padding()
                        .background(.bar)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: screenMode)
                .navigationDestination(isPresented: $startQuiz) {
                    QuizView(store: store, setID: setID, questions: selectedQuestions)
                }
                .navigationDestination(isPresented: $startResume) {
                    if let saved = savedSession {
                        QuizView(store: store, setID: setID,
                                 questions: resumeQuestions(saved),
                                 initialIndex: resumeIndex(saved),
                                 initialResults: resumeResults(saved),
                                 initialGraded: saved.currentGraded == true)
                    }
                }
                .confirmationDialog("前回の続きがあります", isPresented: $showResumePrompt, titleVisibility: .visible) {
                    Button("続きから再開") {
                        startResume = true
                    }
                    Button("最初から始める", role: .destructive) {
                        QuizSessionStore.clear()
                        savedSession = nil
                        startQuiz = true
                    }
                    Button("キャンセル", role: .cancel) {}
                } message: {
                    if let saved = savedSession {
                        Text("\(saved.numbers.count)問中\(saved.results.count)問回答済みで、\(resumeIndex(saved) + 1)問目から再開できます。「最初から始める」を選ぶと、この続きは破棄されます。")
                    }
                }
            } else {
                ContentUnavailableView("問題集が見つかりません", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .background(InteractivePopGestureEnabler())
        .toolbar(.hidden, for: .tabBar)
    }
}

/// 現在の出題条件（モード・セクション・範囲）に合う問題の一覧（確認用）
struct ScopedQuestionListView: View {
    let questions: [Question]
    let stats: [Int: QuestionStat]
    @State private var searchText = ""

    private var displayed: [Question] {
        questions.filter { $0.matchesSearch(searchText) }
    }

    var body: some View {
        Group {
            if !searchText.isEmpty && displayed.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                List {
                    Section {
                        ForEach(displayed) { q in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text("No.\(q.number)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let sc = stats[q.number]?.score {
                                        Text(sc > 0 ? "+\(sc)" : "\(sc)")
                                            .font(.caption2)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(sc > 0 ? Color.green : (sc < 0 ? Color.red : Color.secondary))
                                    }
                                    if q.starred {
                                        Image(systemName: "star.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.yellow)
                                    }
                                    if let sec = q.section, !sec.isEmpty {
                                        Text(sec)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(q.front)
                                    .lineLimit(2)
                                Text("答え：\(q.back)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    } header: {
                        if searchText.isEmpty {
                            Text("全\(questions.count)問")
                        } else {
                            Text("検索結果（\(displayed.count)件）")
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "単語・意味・解説で検索")
        .navigationTitle("対象の問題一覧")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

/// 戻るボタンを隠したままでも、画面左端からのスワイプで前の画面に戻れるようにする。
/// （SwiftUIで戻るボタンを隠すと標準のスワイプバックが効かなくなるための対策。
/// この画面が見えている間だけ有効にし、離れるときは元の状態に戻す）
private struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> EnablerViewController {
        EnablerViewController()
    }

    func updateUIViewController(_ uiViewController: EnablerViewController, context: Context) {}

    final class EnablerViewController: UIViewController {
        private weak var savedDelegate: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let recognizer = navigationController?.interactivePopGestureRecognizer else { return }
            savedDelegate = recognizer.delegate
            recognizer.delegate = nil
            recognizer.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let recognizer = navigationController?.interactivePopGestureRecognizer else { return }
            recognizer.delegate = savedDelegate
        }
    }
}
