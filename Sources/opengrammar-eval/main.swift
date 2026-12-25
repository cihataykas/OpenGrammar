import Foundation
import OpenGrammarCore
import OpenGrammarEngine

// Usage: opengrammar-eval <cases.json> <model id | standard> [task ...]
// Runs the cases through the app's own prompts and engine and prints every answer.

struct Case: Decodable {
    var id: String
    var task: String
    var input: String
    var accept: [String]?
    var clean: Bool?
    var to: String?
    var `in`: String?
    var context: String?
    var question: String?
}

func milliseconds(_ duration: Duration) -> Int {
    Int(duration / .milliseconds(1))
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: opengrammar-eval <cases.json> <model id | standard> [task ...]")
    exit(2)
}
var cases = try JSONDecoder().decode(
    [Case].self, from: Data(contentsOf: URL(filePath: arguments[1])))
let tasks = Set(arguments.dropFirst(3))
if !tasks.isEmpty { cases = cases.filter { tasks.contains($0.task) || tasks.contains($0.id) } }

let model = arguments[2] == "standard" || arguments[2] == ModelChoice.standard.id
    ? ModelChoice.standard
    : ModelChoice(id: arguments[2], revision: "main", name: arguments[2], downloadSize: 0)

/// `PLAIN=1` takes one step per token, to compare with the faster way.
let isPlain = ProcessInfo.processInfo.environment["PLAIN"] != nil

let engine = WritingEngine()
let directory: URL = if let local = model.localDirectory { local } else {
    try await engine.download(model) { _ in }
}
let clock = ContinuousClock()
let loadTime = try await clock.measure { try await engine.load(from: directory) }
print("MODEL \(model.id) loaded in \(milliseconds(loadTime)) ms")

var correct = 0
var graded = 0
var falseAlarms = 0
var clean = 0
var firstTokens: [Int] = []
var totals: [Int] = []
var speeds: [Double] = []

for item in cases {
    let language = TextShape.language(of: item.input, expected: [.turkish, .english])
    let action: WritingAction = switch item.task {
    case "correct": .correct
    case "translate": .translate(to: Language(rawValue: item.to ?? "en")!)
    case "explain": .explain(in: Language(rawValue: item.in ?? "tr")!)
    case "ask": .ask(item.question ?? "", answerIn: Language(rawValue: item.in ?? "tr")!)
    default: .rewrite(Tone(rawValue: item.task)!)
    }
    var prompt = PromptBuilder.prompt(
        for: action, text: item.input, language: language, context: item.context)
    if isPlain { prompt.expected = nil }
    try await engine.warmUp(prompt)
    let (raw, stats) = try await engine.complete(prompt)
    // As the app does it.
    let output = action.producesReplacement
        ? OutputCleaner.replacement(raw, for: item.input)
        : OutputCleaner.clean(raw, original: item.input)

    firstTokens.append(milliseconds(stats.firstToken))
    totals.append(milliseconds(stats.total))
    let writing = (stats.total - stats.firstToken) / .seconds(1)
    if stats.outputTokens > 5, writing > 0 {
        speeds.append(Double(stats.outputTokens - 1) / writing)
    }

    var mark = "    "
    if let accept = item.accept {
        graded += 1
        let passed = accept.contains(output)
        if passed { correct += 1 }
        mark = passed ? "PASS" : "FAIL"
        if item.clean == true {
            clean += 1
            if !passed { falseAlarms += 1 }
        }
    }
    print("\(mark) \(item.id) [\(language?.rawValue ?? "?")] \(milliseconds(stats.firstToken))/\(milliseconds(stats.total)) ms")
    if mark != "PASS" {
        print("     in:  \(item.input)\(item.question.map { " ? \($0)" } ?? "")")
        print("     out: \(output.replacingOccurrences(of: "\n", with: "\n          "))")
    }
}

func median<T: Comparable>(_ values: [T]) -> T? { values.sorted()[safe: values.count / 2] }
extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
print(
    "SUMMARY \(model.name): \(correct)/\(graded) corrections right, \(falseAlarms)/\(clean) clean texts changed, "
        + "median first token \(median(firstTokens) ?? 0) ms, median total \(median(totals) ?? 0) ms, "
        + "\(Int(median(speeds) ?? 0)) tokens/s")
