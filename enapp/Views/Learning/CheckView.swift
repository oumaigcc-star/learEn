import SwiftUI
import SwiftData

struct CheckView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CheckRecord.date, order: .reverse) private var records: [CheckRecord]
    @State private var viewModel = CheckViewModel()
    var body: some View {
        List {
            Section("新情境 · 任务 \(viewModel.index + 1)") {
                Text(viewModel.tasks[viewModel.index].0).font(.title3)
                Text("先开口作答，再把自己的回答或表现记录下来。这里不自动判断语法与发音。").font(.footnote).foregroundStyle(.secondary)
                TextField("记录你说的英文，或描述遇到的困难", text: $viewModel.response, axis: .vertical).lineLimit(3...6)
                if viewModel.showHint { Text(viewModel.tasks[viewModel.index].1).foregroundStyle(.teal) }
                Button("需要一点提示") { viewModel.showHint = true }.disabled(viewModel.saved)
            }
            Section("记录本次表现 · 自评") {
                Button("我独立完成了") { viewModel.save(true, context: context) }.disabled(viewModel.saved || viewModel.response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("还需要继续练习") { viewModel.save(false, context: context) }.disabled(viewModel.saved || viewModel.response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if viewModel.saved { Label("已保存在本机", systemImage: "checkmark.circle").foregroundStyle(.teal) }
                Button("换一个任务") { viewModel.next() }
            }
            Section("最近的能力记录") {
                if records.isEmpty { Text("完成任务后，你可以看到自己在哪些情境能独立表达。") }
                ForEach(Array(records.prefix(10))) { record in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(record.question).font(.subheadline)
                        Text(record.response)
                        Text("\(record.independent ? "独立完成 · 自评" : "需要继续练习") · \(record.date.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.modifier(PaperListStyle()).modifier(SaveErrorAlert(message: $viewModel.failure)).navigationTitle("阶段交流检查")
    }
}
