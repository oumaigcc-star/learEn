"""Exercise the production Vision recognizer using a rendered English fixture on macOS."""
from pathlib import Path
import subprocess
import tempfile
source = (Path(__file__).parents[1] / 'enapp/Services/PhotoTextRecognizer.swift').read_text()
recognizer = source[source.index('enum PhotoTextRecognizer'):]
script = '''import AppKit
import Vision
import ImageIO
''' + recognizer + '''
func fixture(_ text: String) -> Data {
    let image = NSImage(size: NSSize(width: 1200, height: 240))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 1200, height: 240).fill()
    (text as NSString).draw(at: NSPoint(x: 40, y: 90), withAttributes: [
        .font: NSFont.systemFont(ofSize: 54), .foregroundColor: NSColor.black
    ])
    image.unlockFocus()
    return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
}
let text = try PhotoTextRecognizer.recognize(fixture("Hello English. I would like a coffee."))
assert(text.contains("Hello English") && text.contains("coffee"), "Unexpected OCR result: \\(text)")
assert(try PhotoTextRecognizer.recognize(fixture("")).isEmpty)
do {
    _ = try PhotoTextRecognizer.recognize(Data([0, 1, 2]))
    fatalError("Invalid data should fail")
} catch { }
print("PASS: English OCR, blank image and invalid data")
'''
# A throwing expression cannot be evaluated inside assert's nonthrowing autoclosure.
script = script.replace('assert(try PhotoTextRecognizer.recognize(fixture("")).isEmpty)', 'let blank = try PhotoTextRecognizer.recognize(fixture(""))\nassert(blank.isEmpty)')
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'OCR.swift'
    path.write_text(script)
    subprocess.run(['swift', '-module-cache-path', '/tmp/enapp-swift-cache', str(path)], check=True)
