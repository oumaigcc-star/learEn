"""Run the actual model scheduling code without SwiftData macros."""
from pathlib import Path
import subprocess
import tempfile

source = (Path(__file__).parents[1] / 'enapp/Models/LearningModels.swift').read_text()
source = source.split('@MainActor extension ModelContext')[0]
source = source.replace('import SwiftData', '').replace('@Model ', '')
source += (Path(__file__).parents[1] / 'enapp/Models/LessonCatalog.swift').read_text()
source += '''
let progress = SkillProgress(english: "Hello", skill: "听懂")
for day in [1, 2, 4, 7, 14, 30, 30] {
    let before = Date.now
    progress.record(success: true)
    assert(abs(progress.due.timeIntervalSince(before) - Double(day) * 86400) < 2)
}
progress.record(success: false)
assert(progress.successes == 0 && progress.attempts == 8)
assert(abs(progress.due.timeIntervalSinceNow - 600) < 2)
progress.record(success: true)
assert(abs(progress.due.timeIntervalSinceNow - 86400) < 2)
assert(Lesson.all.count == 100)
assert(Lesson.all.map(\\.id) == Array(1...100))
assert(Lesson.all.allSatisfy { $0.phrases.count == 3 && !$0.note.isEmpty && !$0.goal.isEmpty })
assert(Lesson.all[0].isUnlocked(completed: []))
assert(!Lesson.all[1].isUnlocked(completed: []))
assert(Lesson.all[1].isUnlocked(completed: [1]))
assert(!Lesson.all[2].isUnlocked(completed: [2]))
assert(Lesson.all[5].isUnlocked(completed: [6])) // Keep old completed lessons readable.
assert(!Lesson.all[6].isUnlocked(completed: [6]))
assert(Lesson.all[99].isUnlocked(completed: Set(1...99)))
assert(!Lesson.all[99].isUnlocked(completed: Set(1...98)))
assert(Set(Lesson.all.map(\\.id)).count == Lesson.all.count)
assert(Lesson.all.allSatisfy { !$0.phrases.isEmpty })
print("PASS: review intervals, failure reset, retry, 100 lessons, sequential unlock and legacy progress")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'Models.swift'
    path.write_text(source)
    subprocess.run(['swift', '-module-cache-path', '/tmp/enapp-swift-cache', str(path)], check=True)
