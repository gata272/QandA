import SwiftUI

/// セクションの大分類ごとのまとまり（階層が無い場合は name が nil の1グループ）
private struct SectionGroup: Identifiable {
    var name: String?
    var sections: [String]
    var id: String { name ?? "__flat__" }
}

/// 問題集内のセクション（章分け）を作成・名前変更・削除する画面。
/// 問題の振り分けは「問題一覧・編集」で各問題を開いてセクションを選ぶ。
/// 「リスト作成」モードでは、セクションを複数選んで新しい問題集を作れる。
struct SectionListView: View {
    @ObservedObject var store: SetStore
    let setID: String

    @State private var newName = ""
    @State private var newStartText = ""
    @State private var newEndText = ""
    @State private var assignSectionName = ""
    @State private var assignStartText = ""
    @State private var assignEndText = ""
    @State private var renaming: String? = nil
    @State private var renameText = ""

    // リスト作成モード
    @State private var selecting = false
    @State private var checked: Set<String> = []
    @State private var includeUnassigned = false
    @State private var showNameSheet = false
    @State private var newListName = ""
    @State private var createdMessage: String? = nil

    private var set: LoadedSet? {
        store.sets.first { $0.id == setID }
    }

    private func questionCount(for section: String, in set: LoadedSet) -> Int {
        set.questions.filter { $0.section == section }.count
    }

    private func groups(of set: LoadedSet) -> [SectionGroup] {
        if !set.sections.contains(where: { $0.contains(" / ") }) {
            return [SectionGroup(name: nil, sections: set.sections)]
        }
        var order: [String] = []
        var map: [String: [String]] = [:]
        for s in set.sections {
            let g = s.components(separatedBy: " / ").first ?? s
            if map[g] == nil {
                order.append(g)
            }
            map[g, default: []].append(s)
        }
        return order.map { SectionGroup(name: $0, sections: map[$0] ?? []) }
    }

    private var checkedQuestionCount: Int {
        guard let set else { return 0 }
        return set.questions.filter { q in
            if let s = q.section, !s.isEmpty {
                return checked.contains(s)
            }
            return includeUnassigned
        }.count
    }

    var body: some View {
        Group {
            if let set {
                List {
                    if !selecting {
                        Section("新しいセクション") {
                            TextField("セクション名（例: 第1章）", text: $newName)
                            HStack {
                                Text("番号で割り当て（任意）")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                TextField("開始", text: $newStartText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 52)
                                Text("〜")
                                TextField("終了", text: $newEndText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 52)
                            }
                            Button("追加") {
                                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                                store.addSection(setID: setID, name: name)
                                if let f = Int(newStartText), let t = Int(newEndText) {
                                    store.assignSectionRange(setID: setID, section: name, from: f, to: t)
                                }
                                newName = ""
                                newStartText = ""
                                newEndText = ""
                            }
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                      || set.sections.contains(newName.trimmingCharacters(in: .whitespacesAndNewlines)))
                        }

                        Section("番号で割り当てる") {
                            if set.sections.isEmpty {
                                Text("先にセクションを作ってください")
                                    .foregroundStyle(.secondary)
                            } else {
                                Picker("セクション", selection: $assignSectionName) {
                                    ForEach(set.sections, id: \.self) { name in
                                        Text(name).tag(name)
                                    }
                                }
                                HStack {
                                    Text("範囲")
                                    Spacer()
                                    TextField("開始", text: $assignStartText)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 52)
                                    Text("〜")
                                    TextField("終了", text: $assignEndText)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 52)
                                }
                                Button("この範囲を割り当てる") {
                                    if let f = Int(assignStartText), let t = Int(assignEndText), !assignSectionName.isEmpty {
                                        store.assignSectionRange(setID: setID, section: assignSectionName, from: f, to: t)
                                    }
                                }
                                .disabled(Int(assignStartText) == nil || Int(assignEndText) == nil || assignSectionName.isEmpty)
                                Text("この問題集は No.\(set.minNumber)〜\(set.maxNumber) です")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Section("セクション一覧") {
                        ForEach(groups(of: set)) { group in
                            if selecting, let groupName = group.name {
                                HStack {
                                    Text(groupName)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                    Spacer()
                                    let allChecked = group.sections.allSatisfy { checked.contains($0) }
                                    Button(allChecked ? "解除" : "全て選択") {
                                        if allChecked {
                                            for s in group.sections { checked.remove(s) }
                                        } else {
                                            for s in group.sections { checked.insert(s) }
                                        }
                                    }
                                    .font(.caption)
                                }
                            }
                            ForEach(group.sections, id: \.self) { name in
                                if selecting {
                                    Button {
                                        if checked.contains(name) {
                                            checked.remove(name)
                                        } else {
                                            checked.insert(name)
                                        }
                                    } label: {
                                        HStack {
                                            Image(systemName: checked.contains(name) ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(checked.contains(name) ? Color.accentColor : Color.secondary)
                                            Text(name)
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            Text("\(questionCount(for: name, in: set))問")
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                } else {
                                    HStack {
                                        Text(name)
                                        Spacer()
                                        Text("\(questionCount(for: name, in: set))問")
                                            .foregroundStyle(.secondary)
                                    }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            store.deleteSection(setID: setID, name: name)
                                        } label: {
                                            Label("削除", systemImage: "trash")
                                        }
                                        Button {
                                            renaming = name
                                            renameText = name
                                        } label: {
                                            Label("名前変更", systemImage: "pencil")
                                        }
                                        .tint(.blue)
                                    }
                                }
                            }
                        }
                        let unassigned = set.questions.filter { $0.section == nil || $0.section == "" }.count
                        if unassigned > 0 {
                            if selecting {
                                Button {
                                    includeUnassigned.toggle()
                                } label: {
                                    HStack {
                                        Image(systemName: includeUnassigned ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(includeUnassigned ? Color.accentColor : Color.secondary)
                                        Text("未分類")
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Text("\(unassigned)問")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } else {
                                HStack {
                                    Text("未分類")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(unassigned)問")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if !selecting {
                        Section {
                            Text("問題をセクションへ振り分けるには、「問題一覧・編集」で問題を開き、セクションを選んでください。セクションを削除しても問題は消えず、未分類に戻ります。右上の「リスト作成」から、セクションを選んで新しい問題集を作ることもできます。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ContentUnavailableView("問題集が見つかりません", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle("セクションを管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if set != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "キャンセル" : "リスト作成") {
                        selecting.toggle()
                        if !selecting {
                            checked = []
                            includeUnassigned = false
                        }
                    }
                }
            }
            if selecting {
                ToolbarItem(placement: .bottomBar) {
                    HStack {
                        Text("\(checked.count + (includeUnassigned ? 1 : 0))件選択中・\(checkedQuestionCount)問")
                            .font(.subheadline)
                        Spacer()
                        Button("新しいリストを作成") {
                            newListName = "\(set?.name ?? "問題集") 抜粋"
                            showNameSheet = true
                        }
                        .disabled(checkedQuestionCount == 0)
                        .fontWeight(.semibold)
                    }
                }
            }
        }
        .onAppear {
            if assignSectionName.isEmpty {
                assignSectionName = set?.sections.first ?? ""
            }
        }
        .sheet(isPresented: $showNameSheet) {
            NavigationStack {
                Form {
                    Section("新しい問題集の名前") {
                        TextField("名前", text: $newListName)
                    }
                    Section {
                        Text("選んだセクションの問題（\(checkedQuestionCount)問）だけを抜き出した、新しい問題集を作ります。問題番号は先頭から振り直し、成績は引き継ぎません。元の問題集はそのまま残ります。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("新しいリストを作成")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { showNameSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("作成") {
                            let name = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let count = store.createSetFromSections(
                                setID: setID,
                                sectionNames: checked,
                                includeUnassigned: includeUnassigned,
                                name: name.isEmpty ? "\(set?.name ?? "問題集") 抜粋" : name
                            )
                            showNameSheet = false
                            if count > 0 {
                                createdMessage = "新しいリスト「\(name.isEmpty ? "\(set?.name ?? "問題集") 抜粋" : name)」（\(count)問）を作成しました。「リスト」のタブにあります。"
                                selecting = false
                                checked = []
                                includeUnassigned = false
                            }
                        }
                        .disabled(checkedQuestionCount == 0)
                    }
                }
            }
        }
        .alert("作成しました", isPresented: Binding(
            get: { createdMessage != nil },
            set: { if !$0 { createdMessage = nil } }
        )) {
            Button("OK") { createdMessage = nil }
        } message: {
            Text(createdMessage ?? "")
        }
        .alert("名前を変更", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("セクション名", text: $renameText)
            Button("キャンセル", role: .cancel) { renaming = nil }
            Button("保存") {
                if let old = renaming {
                    store.renameSection(setID: setID, old: old, new: renameText)
                }
                renaming = nil
            }
        }
    }
}
