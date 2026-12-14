import Foundation

struct Course: Identifiable {
    let id: String
    let title: String
    let detail: String
    let url: URL
    static let all = [
        Course(id: "british-a1", title: "British Council · A1 口语", detail: "起步后学习 · 情境视频、实用表达和理解练习", url: URL(string: "https://learnenglish.britishcouncil.org/free-resources/speaking/a1")!),
        Course(id: "voa-one", title: "VOA · Let's Learn English 1", detail: "基础路线补充 · 连续生活故事与美式英语", url: URL(string: "https://learningenglish.voanews.com/p/5644.html")!)
    ]
}
