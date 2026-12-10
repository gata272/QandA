import SwiftUI

/// 問題集の中身を一覧し、1問ずつの編集（表面・裏面・解説）と削除ができる画面。
/// 問題番号は成績データのキーになっているため、ここでは変更しない。
struct QuestionListView: View {
    @ObservedObject var store: SetStore
    let setID: String

    @State private var editing: Question? = nil
    @State private var searchText = ""

    private var set: LoadedSet? {
        store.sets.first { $0.id == setID }
    }

    var body: some View {
        Group {
            if let set {
                let displayed = displayedQuestions(set)
                if !searchText.isEmpty && displayed.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List {
                        Section {
                            ForEach(displayed) { q in
                                QuestionRowView(question: q, score: set.stats[q.number]?.score ?? 0) {
                                    editing = q
                                } onToggleStar: {
                                    store.toggleStar(setID: setID, questionNumber: q.number)
                                }
                            }
                            .onDelete { offsets in
                                delete(at: offsets, displayed: displayed, in: set)
                            }
                        } header: {
                            if searchText.isEmpty {
                                Text("タップで編集、右スワイプでスター、左スワイプで削除（全\(set.questions.count)問）")
                            } else {
                                Text("検索結果（\(displayed.count)件）")
                            }
                        }
                    }
                }
            } else {
                ContentUnavailableView("問題集が見つかりません", systemImage: "questionmark.folder")
            }
        }
        .searchable(text: $searchText, prompt: "単語・意味・解説で検索")
        .navigationTitle("問題一覧・編集")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(item: $editing) { q in
            QuestionEditView(question: q, sections: set?.sections ?? [], score: set?.stats[q.number]?.score ?? 0) { updated in
                save(updated)
            }
        }
    }

    private func sortedQuestions(_ set: LoadedSet) -> [Question] {
        set.questions.sorted { $0.number < $1.number }
    }

    /// 検索で絞り込んだ表示中の問題（番号順）
    private func displayedQuestions(_ set: LoadedSet) -> [Question] {
        sortedQuestions(set).filter { $0.matchesSearch(searchText) }
    }

    private func delete(at offsets: IndexSet, displayed: [Question], in set: LoadedSet) {
        let removing = Set(offsets.map { displayed[$0].number })
        let remaining = set.questions.filter { !removing.contains($0.number) }
        store.updateQuestions(id: setID, questions: remaining)
    }

    private func save(_ updated: Question) {
        guard let set else { return }
        var questions = set.questions
        if let idx = questions.firstIndex(where: { $0.number == updated.number }) {
            questions[idx] = updated
            store.updateQuestions(id: setID, questions: questions)
        }
    }
}

private struct QuestionEditView: View {
    let question: Question
    let sections: [String]
    let score: Int
    var onSave: (Question) -> Void

    @State private var front: String
    @State private var back: String
    @State private var explanation: String
    @State private var sectionName: String
    @State private var starred: Bool
    @Environment(\.dismiss) private var dismiss

    init(question: Question, sections: [String], score: Int, onSave: @escaping (Question) -> Void) {
        self.question = question
        self.sections = sections
        self.score = score
        self.onSave = onSave
        _front = State(initialValue: question.front)
        _back = State(initialValue: question.back)
        _explanation = State(initialValue: question.explanation)
        _sectionName = State(initialValue: question.section ?? "")
        _starred = State(initialValue: question.starred)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("問題番号") {
                    Text("No.\(question.number)")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("スターを付ける", isOn: $starred)
                }
                Section("状態") {
                    HStack {
                        Text("値（正解で+1、不正解で-1）")
                            .font(.callout)
                        Spacer()
                        Text(score > 0 ? "+\(score)" : "\(score)")
                            .font(.headline)
                            .foregroundStyle(score > 0 ? Color.green : (score < 0 ? Color.red : Color.secondary))
                    }
                    if score < 0 {
                        Text("値がマイナスのため「間違えた問題」として扱われます")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if !sections.isEmpty {
                    Section("セクション") {
                        Picker("セクション", selection: $sectionName) {
                            Text("未分類").tag("")
                            ForEach(sections, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                    }
                }
                Section("表面（問題）") {
                    TextField("表面", text: $front, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section("裏面（答え）") {
                    TextField("裏面", text: $back, axis: .vertical)
                        .lineLimit(1...4)
                }
                Section("解説") {
                    TextField("解説", text: $explanation, axis: .vertical)
                        .lineLimit(3...10)
                }
            }
            .navigationTitle("問題を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(Question(number: question.number, front: front, back: back, explanation: explanation, section: sectionName.isEmpty ? nil : sectionName, starred: starred))
                        dismiss()
                    }
                    .disabled(front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

}

/// 問題一覧の1行分。コンパイラの型チェックを軽くするため、行は独立したビューに分けている。
private struct QuestionRowView: View {
    let question: Question
    let score: Int
    var onTap: () -> Void
    var onToggleStar: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text("No.\(question.number)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if question.starred {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    }
                    Text(score > 0 ? "+\(score)" : "\(score)")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(score > 0 ? Color.green : (score < 0 ? Color.red : Color.secondary))
                }
                Text(question.front)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                Text("答え：\(question.back)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let sec = question.section, !sec.isEmpty {
                    Text("セクション：\(sec)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .swipeActions(edge: .leading) {
            Button(action: onToggleStar) {
                Label(question.starred ? "スターを外す" : "スター", systemImage: "star")
            }
            .tint(.yellow)
        }
    }
}
