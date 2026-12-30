// An original toy model. Only synthetic data is compiled and executed.
import Foundation
import CreateML
import CoreML
import TabularData

let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }
let rows = (0..<100).map { Double($0 % 10) / 10 }
let seen = (0..<100).map { Double($0 / 10) }
let target = zip(rows, seen).map { 2 * $0.0 - 0.1 * $0.1 }
var training = DataFrame()
training.append(column: Column(name: "interest", contents: rows))
training.append(column: Column(name: "repeats", contents: seen))
training.append(column: Column(name: "score", contents: target))
let fit = try MLLinearRegressor(trainingData: training, targetColumn: "score")
let url = directory.appendingPathComponent("Demo.mlmodel")
try fit.write(to: url)
let compiled = try MLModel.compileModel(at: url)
defer { try? FileManager.default.removeItem(at: compiled) }
let config = MLModelConfiguration()
config.computeUnits = .cpuOnly
let model = try MLModel(contentsOf: compiled, configuration: config)
let inputs = model.modelDescription.inputDescriptionsByName
precondition(Set(inputs.keys) == ["interest", "repeats"])
precondition(inputs.values.allSatisfy { $0.type == .double })
precondition(model.modelDescription.outputDescriptionsByName["score"]?.type == .double)

func score(_ values: [String: Double], schema: Int = 1) -> Double? {
    guard schema == 1, Set(values.keys) == Set(inputs.keys),
          let interest = values["interest"], (0...1).contains(interest),
          let count = values["repeats"], count.isFinite, count >= 0,
          count.rounded() == count else { return nil }
    do {
        let provider = try MLDictionaryFeatureProvider(dictionary: values)
        let out = try model.prediction(from: provider)
        guard let n = out.featureValue(for: "score")?.doubleValue, n.isFinite else { return nil }
        return n
    } catch {
        return nil
    }
}

let a = ["interest": 0.8, "repeats": 8.0]
let b = ["interest": 0.6, "repeats": 1.0]
let va = score(a)!
let vb = score(b)!
precondition(vb > va && abs(va - 0.8) < 0.02 && abs(vb - 1.1) < 0.02)
precondition(score(["interest": 0.3]) == nil && score(a, schema: 2) == nil)
precondition(score(["interest": Double.nan, "repeats": 1]) == nil)
precondition(score(["interest": 0.3, "repeats": 0.5]) == nil)
precondition(score(["interest": 0, "repeats": 0]) != nil)
print("PASS: A", va, "B", vb, "missing, schema, NaN, fractional count and zero checked")
