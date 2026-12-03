import Foundation
import ZIPFoundation

enum ZipImportError: Error, LocalizedError {
    case cannotOpen
    case noCSVInside

    var errorDescription: String? {
        switch self {
        case .cannotOpen:
            return "ZIPファイルを展開できませんでした"
        case .noCSVInside:
            return "ZIPの中にCSVファイルが見つかりませんでした"
        }
    }
}

/// ZIPの読み込み結果（1つの問題集）
struct ImportedSet {
    var name: String
    var questions: [Question]
    var sections: [String]
}

/// ZIPの中にある CSV / TSV / TXT を読む。
///
/// - CSVが複数ある、またはフォルダに分かれている場合は、全部を **1つの問題集** にまとめ、
///   セクションを自動で割り当てる（問題集の名前はZIPのファイル名になる）。
///   - フォルダに入っているCSV → フォルダ名がセクション名（階層は「 / 」でつなぐ）
///   - 直下のCSV → ファイル名（拡張子なし）がセクション名
///   - 全部が1つのフォルダに包まれている場合は、そのフォルダ名がZIP名と同じか、
///     その下にさらに階層が残るときだけ、入れ物として取り除く
///   - 並び順はパス順（数字を考慮した順）、問題番号は先頭から 1,2,3… と振り直す
///   - CSVの5列目にセクションが書かれている問題は、そちらを優先する
/// - CSVが直下に1つだけの場合は、従来どおりそのCSV名の問題集にする。
/// 読めなかったファイルは failures に（名前, 理由）で返す。
enum ZipImporter {
    static func extractQuestionSets(data: Data, zipName: String) throws -> (sets: [ImportedSet],
                                                                             failures: [(name: String, message: String)]) {
        guard let archive = try? Archive(data: data, accessMode: .read) else {
            throw ZipImportError.cannotOpen
        }
        var csvPaths: [String] = []
        for entry in archive where entry.type == .file {
            let path = entry.path
            if path.hasPrefix("__MACOSX/") || path.hasSuffix(".DS_Store") { continue }
            let ext = (path as NSString).pathExtension.lowercased()
            guard ["csv", "tsv", "txt"].contains(ext) else { continue }
            csvPaths.append(path)
        }
        if csvPaths.isEmpty {
            throw ZipImportError.noCSVInside
        }
        csvPaths.sort { $0.localizedStandardCompare($1) == .orderedAscending }

        struct ParsedCSV {
            var baseName: String
            var dir: [String]
            var questions: [Question]
        }
        var parsed: [ParsedCSV] = []
        var failures: [(name: String, message: String)] = []
        for path in csvPaths {
            let baseName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            let dir = (path as NSString).pathComponents.dropLast().filter { $0 != "/" }
            guard let entry = archive.first(where: { $0.path == path }) else { continue }
            do {
                var d = Data()
                _ = try archive.extract(entry) { chunk in d.append(chunk) }
                let questions = try CSVParser.parse(data: d)
                parsed.append(ParsedCSV(baseName: baseName, dir: Array(dir), questions: questions))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                failures.append((name: baseName, message: message))
            }
        }
        if parsed.isEmpty {
            return ([], failures)
        }

        // 全部が1つのフォルダに包まれているだけなら、そのフォルダは入れ物として取り除く。
        // ただし、そのフォルダ自体が唯一のセクション名かもしれないので、
        // 「フォルダ名がZIP名と同じ（フォルダをZIP化した形）」か
        // 「その下にさらにフォルダ階層が残る」ときだけ取り除く。
        var dirs = parsed.map { $0.dir }
        if dirs.allSatisfy({ !$0.isEmpty }),
           let first = dirs.first?.first,
           dirs.allSatisfy({ $0.first == first }),
           first == zipName || dirs.allSatisfy({ $0.count >= 2 }) {
            dirs = dirs.map { Array($0.dropFirst()) }
        }

        let combined = parsed.count >= 2 || dirs.contains { !$0.isEmpty }
        if !combined {
            let only = parsed[0]
            return ([ImportedSet(name: only.baseName,
                                 questions: only.questions,
                                 sections: CSVParser.sectionNames(of: only.questions))], failures)
        }

        var all: [Question] = []
        for (index, item) in parsed.enumerated() {
            let sectionName = dirs[index].isEmpty ? item.baseName : dirs[index].joined(separator: " / ")
            for q in item.questions {
                var q = q
                if q.section == nil || q.section == "" {
                    q.section = sectionName
                }
                all.append(q)
            }
        }
        let renumbered = all.enumerated().map { idx, q in
            Question(number: idx + 1, front: q.front, back: q.back, explanation: q.explanation,
                     section: q.section, starred: q.starred)
        }
        return ([ImportedSet(name: zipName,
                             questions: renumbered,
                             sections: CSVParser.sectionNames(of: renumbered))], failures)
    }
}
