// Run on macOS. A serial render queue stands in for a UI executor.
import Foundation

final class Screen: @unchecked Sendable {
    // Access only inside the serial render queue.
    var generation = 1
    var events: [String] = []
}

func replay(joinImage: Bool, switchQuery: Bool) -> [String] {
    let work = OperationQueue()
    let images = OperationQueue()
    let render = OperationQueue()
    render.maxConcurrentOperationCount = 1
    let screen = Screen()
    let layout = BlockOperation {}
    let image = BlockOperation {}
    let text = BlockOperation {
        if screen.generation == 1 { screen.events.append("text") }
    }
    let cover = BlockOperation {
        if screen.generation == 1 { screen.events.append("cover") }
        else { screen.events.append("discard") }
    }
    text.addDependency(layout)
    if joinImage { text.addDependency(image) }
    cover.addDependency(text)
    cover.addDependency(image)

    // Freeze only the image lane. This is a deterministic fixture, not a timer.
    images.isSuspended = true
    images.addOperation(image)
    work.addOperations([layout], waitUntilFinished: true)
    render.addOperations([text, cover], waitUntilFinished: false)
    if joinImage {
        precondition(!text.isReady && !text.isFinished)
    } else {
        text.waitUntilFinished()
    }
    let boundary = BlockOperation {
        precondition(screen.events == (joinImage ? [] : ["text"]))
        screen.events.append("imagePending")
        if switchQuery { screen.generation += 1 }
    }
    render.addOperations([boundary], waitUntilFinished: true)
    images.isSuspended = false
    cover.waitUntilFinished()
    return screen.events
}

let joined = replay(joinImage: true, switchQuery: false)
let staged = replay(joinImage: false, switchQuery: false)
let superseded = replay(joinImage: false, switchQuery: true)
precondition(joined == ["imagePending", "text", "cover"])
precondition(staged == ["text", "imagePending", "cover"])
precondition(superseded == ["text", "imagePending", "discard"])
for trace in [joined, staged, superseded] { print(trace.joined(separator: " -> ")) }
