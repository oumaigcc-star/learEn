"""Verify production vocabulary scheduling and course-word integrity."""
from pathlib import Path
import subprocess
import tempfile
from toolkit_support import link_flags
root = Path(__file__).parents[1] / 'enapp/Models'
models = (root / 'LearningModels.swift').read_text().split('@MainActor extension ModelContext')[0]
source = models + '\n' + (root / 'LessonCatalog.swift').read_text() + '\n' + (root / 'VocabularyModels.swift').read_text() + '\n' + (root / 'WordCatalog.swift').read_text()
source = source.replace('import SwiftData', '').replace('@Model ', '').replace('@Attribute(.unique) ', '')
source += '''
let now = Date(timeIntervalSince1970: 1700000000)
let seeds = WordSeed.all
assert(seeds.count == 298)
assert(Set(seeds.map { VocabularyWord.normalized($0.word) }).count == seeds.count)
for seed in seeds {
    assert((1...100).contains(seed.lessonID))
    assert(seed.example.lowercased().contains(seed.word.lowercased()))
    assert(!seed.meaning.isEmpty)
}
let words = seeds.map { VocabularyWord(word: $0.word, meaning: $0.meaning, example: $0.example, lessonID: $0.lessonID) }
let initial = WordPlan.queue(words: words, reviews: [], mode: .meaning, completed: [], now: now)
assert(initial.count == 3 && initial.allSatisfy { $0.lessonID == 1 })
let next = WordPlan.queue(words: words, reviews: [], mode: .meaning, completed: [1], now: now)
assert(next.count == 5 && next.allSatisfy { $0.lessonID <= 2 })
let review = WordReview(wordKey: next[0].key, mode: WordMode.meaning.rawValue)
next[0].firstStudiedAt = now
review.record(true, now: now)
let meaningQueue = WordPlan.queue(words: words, reviews: [review], mode: .meaning, completed: [1], now: now)
assert(!meaningQueue.contains { $0.key == next[0].key })
let listeningQueue = WordPlan.queue(words: words, reviews: [review], mode: .listening, completed: [1], now: now)
assert(listeningQueue.contains { $0.key == next[0].key })
for word in next { word.firstStudiedAt = now }
assert(WordPlan.queue(words: words, reviews: [], mode: .meaning, completed: [1], now: now).allSatisfy { $0.firstStudiedAt != nil })
let tomorrow = now.addingTimeInterval(86400)
assert(WordPlan.queue(words: words, reviews: [], mode: .meaning, completed: [1], now: tomorrow).contains { $0.firstStudiedAt == nil })
review.record(false, now: now)
assert(review.streak == 0 && review.due == now.addingTimeInterval(600))
for days in [1, 2, 4, 7, 14, 30, 30] {
    review.record(true, now: now)
    assert(review.due == now.addingTimeInterval(Double(days) * 86400))
}
let custom = VocabularyWord(word: "  Green   Tea  ", meaning: "绿茶", example: "")
assert(custom.key == "green tea" && WordPlan.available(custom, completed: []))
print("PASS: 298 words, examples, sequential availability, daily quota, day rollover, independent modes and review intervals")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'Words.swift'
    path.write_text(source)
    subprocess.run(['swift', '-module-cache-path', '/tmp/enapp-swift-cache', *link_flags(), str(path)], check=True)
