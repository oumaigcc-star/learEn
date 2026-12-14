import Foundation

struct PackJob: Identifiable, Equatable {
    let id = UUID()
    let kind: WordPackKind?
    var file: URL? = nil
}

enum PackPhase: Int, CaseIterable, Identifiable {
    case download, parse, importing
    var id: Int { rawValue }
    var title: String { switch self { case .download: "下载"; case .parse: "解析"; case .importing: "导入" } }
}

